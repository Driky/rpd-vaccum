defmodule RpdReader.Backup do
  @moduledoc """
  GenServer that manages backups to Proton Drive via rclone.

  Exposes `run/0` to trigger a manual backup and `status/0` to query current state.
  Broadcasts to `RpdReader.PubSub` on topic `"backup:status"` on start, success,
  and failure.

  ## Backup steps

  1. `VACUUM INTO /tmp/rpd_reader_backup_{timestamp}.db` — atomic hot copy of the
     live SQLite file via Ecto (no downtime).
  2. `rclone sync <chapters_dir> <remote>:rpd-vaccum/chapters --checksum` — incremental
     chapter sync.
  3. `rclone copyto /tmp/rpd_reader_backup.db <remote>:rpd-vaccum/data/rpd_reader.db` —
     upload DB snapshot.
  4. Delete the temp file.

  rclone is configured via the `:backup` application env key:
  - `:rclone_remote` — remote name (default `"proton"`)
  - `:rclone_config` — path to `rclone.conf`; `nil` lets rclone use its default location
  """

  use GenServer

  require Logger

  @topic "backup:status"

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
    remote = Keyword.get(config, :rclone_remote, "proton")
    rclone_config_path = Keyword.get(config, :rclone_config)
    chapters_dir = Application.get_env(:rpd_reader, :chapters_dir)

    timestamp = DateTime.utc_now() |> DateTime.to_unix()
    tmp_db = "/tmp/rpd_reader_backup_#{timestamp}.db"

    result =
      with :ok <- vacuum_db(tmp_db),
           :ok <- sync_chapters(chapters_dir, remote, rclone_config_path) do
        upload_db(tmp_db, remote, rclone_config_path)
      end

    File.rm(tmp_db)
    result
  end

  defp vacuum_db(tmp_path) do
    case Ecto.Adapters.SQL.query(RpdReader.Repo, "VACUUM INTO '#{tmp_path}'", []) do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, "VACUUM failed: #{inspect(reason)}"}
    end
  end

  defp sync_chapters(chapters_dir, remote, rclone_config_path) do
    args =
      base_args(rclone_config_path) ++
        ["sync", chapters_dir, "#{remote}:rpd-vaccum/chapters", "--checksum"]

    run_rclone(args)
  end

  defp upload_db(tmp_path, remote, rclone_config_path) do
    args =
      base_args(rclone_config_path) ++
        ["copyto", tmp_path, "#{remote}:rpd-vaccum/data/rpd_reader.db"]

    run_rclone(args)
  end

  defp base_args(nil), do: []
  defp base_args(config_path), do: ["--config", config_path]

  defp run_rclone(args) do
    case System.cmd("rclone", args, stderr_to_stdout: true) do
      {_output, 0} -> :ok
      {output, _code} -> {:error, String.trim(output)}
    end
  end

  defp broadcast(status, last_run_at, last_result) do
    Phoenix.PubSub.broadcast(
      RpdReader.PubSub,
      @topic,
      {:backup_status, %{status: status, last_run_at: last_run_at, last_result: last_result}}
    )
  end
end
