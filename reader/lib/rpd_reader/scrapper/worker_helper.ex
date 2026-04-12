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
      Phoenix.PubSub.broadcast(RpdReader.PubSub, "scrape:job:#{coordinator_job_id}", payload)
    end

    :ok
  end

  @doc "Broadcast a job state change on the job's PubSub topic."
  @spec broadcast_state(integer(), atom()) :: :ok
  def broadcast_state(job_id, state) do
    Phoenix.PubSub.broadcast(
      RpdReader.PubSub,
      "scrape:job:#{job_id}",
      {:job_state, job_id, state}
    )

    :ok
  end
end
