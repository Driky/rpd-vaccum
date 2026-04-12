defmodule RpdReader.Scrapper.Workers.LogRetention do
  @moduledoc """
  Periodic Oban worker that prunes old `scrape_job_logs` rows.

  Deletes rows older than 7 days where the associated `oban_jobs` row has
  `state = 'completed'`. Rows for `discarded` jobs are retained indefinitely.

  Schedule: nightly at 03:00 UTC (configured in Oban cron plugins).
  """

  use Oban.Worker, queue: :store, max_attempts: 1

  import Ecto.Query

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.ScrapeJobLog

  @retention_days 7

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    cutoff = DateTime.utc_now() |> DateTime.add(-@retention_days * 86_400, :second)

    {deleted, _} =
      Repo.delete_all(
        from(l in ScrapeJobLog,
          join: j in "oban_jobs",
          on: j.id == l.oban_job_id,
          where: l.logged_at < ^cutoff and j.state == "completed"
        )
      )

    {:ok, %{deleted: deleted}}
  end
end
