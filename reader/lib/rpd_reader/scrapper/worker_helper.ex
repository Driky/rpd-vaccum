defmodule RpdReader.Scrapper.WorkerHelper do
  @moduledoc """
  Shared utilities for Oban workers in the scrapper pipeline.

  Provides job logging (DB insert + PubSub broadcast) and other common operations.
  """

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.ScrapeJobLog

  @doc """
  Append a log line for a scrape job.

  Inserts a row into `scrape_job_logs` and broadcasts a PubSub event on
  `"scrape:job:<job_id>"`. DB write precedes broadcast so subscribers
  loading historical logs won't miss any lines.

  When `coordinator_job_id` is provided and differs from `job_id`, the event is
  also broadcast on `"scrape:job:<coordinator_job_id>"` so the ScrapperLive page
  (subscribed to the coordinator's channel) receives logs from all pipeline stages.
  """
  @spec log(integer(), String.t(), String.t(), integer() | nil) :: :ok
  def log(job_id, level, message, coordinator_job_id \\ nil) do
    now = DateTime.utc_now()

    %ScrapeJobLog{}
    |> ScrapeJobLog.changeset(%{
      oban_job_id: job_id,
      level: level,
      message: message,
      logged_at: now
    })
    |> Repo.insert!()

    payload = {:scrape_log, job_id, %{level: level, message: message, logged_at: now}}

    Phoenix.PubSub.broadcast(RpdReader.PubSub, "scrape:job:#{job_id}", payload)

    if coordinator_job_id && coordinator_job_id != job_id do
      coordinator_payload =
        {:scrape_log, coordinator_job_id, %{level: level, message: message, logged_at: now}}

      Phoenix.PubSub.broadcast(
        RpdReader.PubSub,
        "scrape:job:#{coordinator_job_id}",
        coordinator_payload
      )
    end

    :ok
  end

  @doc """
  Broadcast a job state change on the job's PubSub topic.

  When `coordinator_job_id` is provided and differs from `job_id`, the event is
  also broadcast on `"scrape:job:<coordinator_job_id>"` so the ScrapperLive page
  (subscribed to the coordinator's channel) receives state events from all pipeline
  stages. Matches the dual-broadcast pattern of `log/4`.
  """
  @spec broadcast_state(integer(), atom(), integer() | nil) :: :ok
  def broadcast_state(job_id, state, coordinator_job_id \\ nil) do
    payload = {:job_state, job_id, state}

    Phoenix.PubSub.broadcast(RpdReader.PubSub, "scrape:job:#{job_id}", payload)

    if coordinator_job_id && coordinator_job_id != job_id do
      Phoenix.PubSub.broadcast(
        RpdReader.PubSub,
        "scrape:job:#{coordinator_job_id}",
        {:job_state, coordinator_job_id, state}
      )
    end

    :ok
  end

  @doc """
  Broadcast a series list change to all `"scrape:series_list"` subscribers.

  Called after a series record is stored so that `SeriesAdminLive` refreshes
  its list without needing to poll.
  """
  @spec broadcast_series_list() :: :ok
  def broadcast_series_list do
    Phoenix.PubSub.broadcast(RpdReader.PubSub, "scrape:series_list", {:series_list_updated})
    :ok
  end

  @doc """
  Record a parent → child edge in `scrape_job_lineage`.

  Used by pipeline workers to connect each enqueued child job back to the
  worker that spawned it, enabling the recursive CTE in `load_job_logs` and
  `pipeline_active?` to traverse the full descendant tree.
  """
  @spec record_lineage(integer(), integer()) :: :ok
  def record_lineage(parent_job_id, child_job_id) do
    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

    Repo.insert_all(
      "scrape_job_lineage",
      [%{parent_job_id: parent_job_id, child_job_id: child_job_id, inserted_at: now}],
      on_conflict: :nothing
    )

    :ok
  end
end
