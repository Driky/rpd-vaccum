defmodule RpdReader.Scrapper.Workers.FetchChapterList do
  @moduledoc """
  Oban worker that fetches the raw chapter list for a series.

  Reads `series_url` and `adapter_module` from job args, calls the adapter's
  `fetch_chapter_list/1`, persists the raw result to `scrape_raw_results`, and
  enqueues `ParseChapterList` for the next pipeline phase.
  """

  use Oban.Worker, queue: :rapid_fetch, max_attempts: 5

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.ScrapeRawResult
  alias RpdReader.Scrapper.WorkerHelper

  @impl Oban.Worker
  def perform(%Oban.Job{id: job_id, args: %{"adapter_module" => nil} = args}) do
    coordinator_job_id = args["coordinator_job_id"]

    WorkerHelper.log(
      job_id,
      "error",
      "[Chapter list] Missing adapter_module — cannot fetch",
      coordinator_job_id
    )

    WorkerHelper.broadcast_state(job_id, :discarded, coordinator_job_id)
    {:error, "missing adapter_module"}
  end

  def perform(%Oban.Job{id: job_id, args: args}) do
    series_id = args["series_id"]
    series_url = args["series_url"]
    adapter_module = args["adapter_module"] |> String.to_existing_atom()
    coordinator_job_id = args["coordinator_job_id"]

    WorkerHelper.log(
      job_id,
      "info",
      "[Chapter list] Fetching from #{series_url}",
      coordinator_job_id
    )

    case adapter_module.fetch_chapter_list(series_url) do
      {:ok, raw_data} ->
        {:ok, raw} =
          %ScrapeRawResult{}
          |> ScrapeRawResult.changeset(%{
            oban_job_id: job_id,
            artifact_type: "chapter_list",
            series_id: series_id,
            adapter_module: to_string(adapter_module),
            url: series_url,
            raw_data: raw_data,
            fetched_at: DateTime.utc_now()
          })
          |> Repo.insert()

        WorkerHelper.log(
          job_id,
          "info",
          "[Chapter list] Raw stored (id=#{raw.id})",
          coordinator_job_id
        )

        {:ok, parse_job} =
          RpdReader.Scrapper.Workers.ParseChapterList.new(%{
            "series_id" => series_id,
            "raw_result_id" => raw.id,
            "coordinator_job_id" => coordinator_job_id
          })
          |> Oban.insert()

        WorkerHelper.record_lineage(job_id, parse_job.id)
        WorkerHelper.broadcast_state(job_id, :completed, coordinator_job_id)

        :ok

      {:error, reason} ->
        WorkerHelper.log(
          job_id,
          "error",
          "[Chapter list] Fetch failed: #{inspect(reason)}",
          coordinator_job_id
        )

        WorkerHelper.broadcast_state(job_id, :discarded, coordinator_job_id)
        {:error, reason}
    end
  end
end
