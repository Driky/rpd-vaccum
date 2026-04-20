defmodule RpdReader.Scrapper.Workers.FetchChapterContent do
  @moduledoc """
  Oban worker that fetches the raw HTML for a single chapter.

  Reads `chapter_url` and `adapter_module` from job args, calls the adapter's
  `fetch_chapter_content/1`, persists the raw result to `scrape_raw_results`,
  and enqueues `ParseChapterContent` for the next pipeline phase.
  """

  use Oban.Worker, queue: :rapid_fetch, max_attempts: 5

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.ScrapeRawResult
  alias RpdReader.Scrapper.WorkerHelper

  @impl Oban.Worker
  def perform(%Oban.Job{id: job_id, args: %{"adapter_module" => nil} = args}) do
    coordinator_job_id = args["coordinator_job_id"]
    chapter_number = args["chapter_number"]

    WorkerHelper.log(
      job_id,
      "error",
      "[Chapter #{chapter_number}] Missing adapter_module — cannot fetch",
      coordinator_job_id
    )

    WorkerHelper.broadcast_state(job_id, :discarded, coordinator_job_id)
    {:error, "missing adapter_module"}
  end

  def perform(%Oban.Job{id: job_id, args: args}) do
    series_id = args["series_id"]
    chapter_number = args["chapter_number"]
    chapter_url = args["chapter_url"]
    chapter_title = args["chapter_title"]
    adapter_module = args["adapter_module"] |> String.to_existing_atom()
    coordinator_job_id = args["coordinator_job_id"]

    WorkerHelper.log(
      job_id,
      "info",
      "[Chapter #{chapter_number}] Fetching from #{chapter_url}",
      coordinator_job_id
    )

    case adapter_module.fetch_chapter_content(chapter_url) do
      {:ok, raw_data} ->
        {:ok, raw} =
          %ScrapeRawResult{}
          |> ScrapeRawResult.changeset(%{
            oban_job_id: job_id,
            artifact_type: "chapter_content",
            series_id: series_id,
            chapter_number: chapter_number,
            adapter_module: to_string(adapter_module),
            url: chapter_url,
            raw_data: raw_data,
            fetched_at: DateTime.utc_now()
          })
          |> Repo.insert()

        WorkerHelper.log(
          job_id,
          "info",
          "[Chapter #{chapter_number}] Raw stored (id=#{raw.id})",
          coordinator_job_id
        )

        {:ok, parse_job} =
          RpdReader.Scrapper.Workers.ParseChapterContent.new(%{
            "series_id" => series_id,
            "chapter_number" => chapter_number,
            "chapter_title" => chapter_title,
            "raw_result_id" => raw.id,
            "coordinator_job_id" => coordinator_job_id
          })
          |> Oban.insert()

        WorkerHelper.record_lineage(job_id, parse_job.id)

        :ok

      {:error, reason} ->
        WorkerHelper.log(
          job_id,
          "error",
          "[Chapter #{chapter_number}] Fetch failed: #{inspect(reason)}",
          coordinator_job_id
        )

        {:error, reason}
    end
  end
end
