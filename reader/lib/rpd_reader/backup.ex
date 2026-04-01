defmodule RpdReader.Backup do
  @moduledoc """
  GenServer that manages backups to Google Drive via the Drive REST API.

  Exposes `run/0` to trigger a manual backup and `status/0` to query current state.
  Broadcasts to `RpdReader.PubSub` on topic `"backup:status"` on start, success,
  and failure.

  ## Backup steps

  1. `VACUUM INTO /tmp/rpd_reader_backup_{timestamp}.db` — atomic hot copy of the
     live SQLite file via Ecto (no downtime).
  2. `tar -czf /tmp/rpd_vaccum_backup_{timestamp}.tar.gz` — bundle the chapters
     directory and the DB snapshot into a single compressed archive.
  3. Upload the archive to Google Drive using a resumable upload session authenticated
     via OAuth 2.0 access token (`GoogleAuth.get_access_token/0`). The timestamped
     filename guarantees uniqueness so every backup is a new object — full history,
     no overwrites.
  4. Delete both temp files regardless of outcome.

  Google Drive is configured via the `:backup` application env key:
  - `:gdrive_oauth_client_id` — OAuth 2.0 client ID
  - `:gdrive_oauth_client_secret` — OAuth 2.0 client secret
  - `:gdrive_folder_id` — Drive folder ID to upload into

  The refresh token is stored in the `app_settings` DB table via `GoogleAuth`.
  """

  use GenServer

  require Logger

  @topic "backup:status"
  @steps_topic "backup:steps"

  # ── Public API ─────────────────────────────────────────────────────────────

  @doc """
  Start a backup asynchronously.

  Returns `{:ok, :started}` if the backup was queued, or `{:error, :already_running}`
  if a backup is already in progress.
  """
  @spec run() :: {:ok, :started} | {:error, :already_running}
  def run do
    GenServer.call(__MODULE__, :run)
  end

  @doc """
  Returns the current backup state.

  The `:last_result` key is `:ok`, `{:error, message}`, or `nil` (never run).
  """
  @spec status() :: %{
          status: :idle | :running,
          last_run_at: DateTime.t() | nil,
          last_result: :ok | {:error, String.t()} | nil
        }
  def status do
    GenServer.call(__MODULE__, :status)
  end

  # ── GenServer callbacks ─────────────────────────────────────────────────────

  @doc false
  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @impl GenServer
  def init(_opts) do
    {:ok, %{status: :idle, last_run_at: nil, last_result: nil, task_ref: nil}}
  end

  @impl GenServer
  def handle_call(:run, _from, %{status: :running} = state) do
    {:reply, {:error, :already_running}, state}
  end

  def handle_call(:run, _from, state) do
    %Task{ref: ref} = Task.async(fn -> safe_backup() end)
    broadcast(:running, nil, nil)
    {:reply, {:ok, :started}, %{state | status: :running, task_ref: ref}}
  end

  def handle_call(:status, _from, state) do
    reply = %{
      status: state.status,
      last_run_at: state.last_run_at,
      last_result: state.last_result
    }

    {:reply, reply, state}
  end

  @impl GenServer
  def handle_info({ref, result}, %{task_ref: ref} = state) do
    # Task completed — demonitor to flush the pending :DOWN message.
    Process.demonitor(ref, [:flush])
    now = DateTime.utc_now()
    broadcast(:idle, now, result)
    {:noreply, %{state | status: :idle, last_run_at: now, last_result: result, task_ref: nil}}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{task_ref: ref} = state) do
    # Task crashed before it could return a result.
    now = DateTime.utc_now()
    error = {:error, "Backup task crashed: #{inspect(reason)}"}
    broadcast(:idle, now, error)
    {:noreply, %{state | status: :idle, last_run_at: now, last_result: error, task_ref: nil}}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  # ── Backup logic ────────────────────────────────────────────────────────────

  defp safe_backup do
    do_backup()
  rescue
    e -> {:error, Exception.message(e)}
  catch
    :exit, reason -> {:error, "Exit: #{inspect(reason)}"}
  end

  defp do_backup do
    config = Application.get_env(:rpd_reader, :backup, [])
    folder_id = Keyword.get(config, :gdrive_folder_id)
    chapters_dir = Application.get_env(:rpd_reader, :chapters_dir)

    timestamp = DateTime.utc_now() |> DateTime.to_unix()
    tmp_db = "/tmp/rpd_reader_backup_#{timestamp}.db"
    tmp_archive = "/tmp/rpd_vaccum_backup_#{timestamp}.tar.gz"

    result =
      case vacuum_db(tmp_db) do
        :ok ->
          broadcast_step(:vacuum_db, :ok)

          case create_archive(tmp_archive, tmp_db, chapters_dir) do
            :ok ->
              broadcast_step(:create_archive, :ok)
              upload_result = upload_archive(tmp_archive, folder_id)
              broadcast_step(:upload_archive, upload_result)
              upload_result

            error ->
              broadcast_step(:create_archive, error)
              error
          end

        error ->
          broadcast_step(:vacuum_db, error)
          error
      end

    File.rm(tmp_db)
    File.rm(tmp_archive)
    broadcast_step(:cleanup, :ok)
    result
  end

  defp vacuum_db(tmp_path) do
    case Ecto.Adapters.SQL.query(RpdReader.Repo, "VACUUM INTO '#{tmp_path}'", []) do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, "VACUUM failed: #{inspect(reason)}"}
    end
  end

  defp create_archive(archive, tmp_db, chapters_dir) do
    chapters_parent = Path.dirname(chapters_dir)
    chapters_name = Path.basename(chapters_dir)
    db_basename = Path.basename(tmp_db)
    tmp_dir = Path.dirname(tmp_db)

    args = ["-czf", archive, "-C", chapters_parent, chapters_name, "-C", tmp_dir, db_basename]

    case System.cmd("tar", args, stderr_to_stdout: true) do
      {_output, 0} -> :ok
      {output, _code} -> {:error, "tar failed: #{String.trim(output)}"}
    end
  end

  defp upload_archive(archive, folder_id) do
    filename = Path.basename(archive)
    file_size = File.stat!(archive).size

    with {:ok, token} <- RpdReader.GoogleAuth.get_access_token(),
         {:ok, session_uri} <- initiate_resumable_upload(token, filename, folder_id, file_size),
         :ok <- upload_file_content(session_uri, archive, file_size) do
      :ok
    else
      {:error, reason} -> {:error, inspect(reason)}
    end
  end

  defp initiate_resumable_upload(token, filename, folder_id, file_size) do
    metadata = Jason.encode!(%{"name" => filename, "parents" => [folder_id]})

    case Req.post(
           "https://www.googleapis.com/upload/drive/v3/files",
           params: [uploadType: "resumable"],
           headers: [
             {"authorization", "Bearer #{token}"},
             {"content-type", "application/json; charset=UTF-8"},
             {"x-upload-content-type", "application/gzip"},
             {"x-upload-content-length", Integer.to_string(file_size)}
           ],
           body: metadata
         ) do
      {:ok, %{status: 200, headers: headers}} ->
        case Map.get(headers, "location") do
          [session_uri | _] -> {:ok, session_uri}
          _ -> {:error, "No location header in resumable upload response"}
        end

      {:ok, %{status: status, body: body}} ->
        {:error, "Initiate upload failed: #{status} #{inspect(body)}"}

      {:error, reason} ->
        {:error, "HTTP error: #{inspect(reason)}"}
    end
  end

  defp upload_file_content(session_uri, archive, file_size) do
    case Req.put(
           session_uri,
           headers: [
             {"content-type", "application/octet-stream"},
             {"content-length", Integer.to_string(file_size)}
           ],
           body: File.read!(archive)
         ) do
      {:ok, %{status: s}} when s in [200, 201] ->
        :ok

      {:ok, %{status: status, body: body}} ->
        {:error, "Upload failed: #{status} #{inspect(body)}"}

      {:error, reason} ->
        {:error, "HTTP error: #{inspect(reason)}"}
    end
  end

  defp broadcast_step(step, result) do
    Phoenix.PubSub.broadcast(
      RpdReader.PubSub,
      @steps_topic,
      {:backup_step, %{step: step, result: result}}
    )
  end

  defp broadcast(status, last_run_at, last_result) do
    Phoenix.PubSub.broadcast(
      RpdReader.PubSub,
      @topic,
      {:backup_status, %{status: status, last_run_at: last_run_at, last_result: last_result}}
    )
  end
end
