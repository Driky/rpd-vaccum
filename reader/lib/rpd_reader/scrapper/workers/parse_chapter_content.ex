defmodule RpdReader.Scrapper.Workers.ParseChapterContent do
  @moduledoc """
  Oban worker that parses raw chapter HTML into markdown content.

  Reads the raw result row for `raw_result_id`, calls the adapter's
  `parse_chapter_content/1`, persists the result to `scrape_parsed_results`,
  and enqueues `StoreChapterContent` for the next pipeline phase.
  """

  use Oban.Worker, queue: :parse, max_attempts: 1

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeParsedResult, ScrapeRawResult}
  alias RpdReader.Scrapper.WorkerHelper

  @impl Oban.Worker
  def perform(%Oban.Job{id: job_id, args: args}) do
    series_id = args["series_id"]
    chapter_number = args["chapter_number"]
    chapter_title = args["chapter_title"]
    raw_result_id = args["raw_result_id"]
    coordinator_job_id = args["coordinator_job_id"]

    raw = Repo.get!(ScrapeRawResult, raw_result_id)
    adapter_module = raw.adapter_module |> String.to_existing_atom()

    {:ok, content} = adapter_module.parse_chapter_content(raw.raw_data)

    word_count = content |> String.split() |> length()

    {:ok, parsed} =
      %ScrapeParsedResult{}
      |> ScrapeParsedResult.changeset(%{
        oban_job_id: job_id,
        raw_result_id: raw_result_id,
        parsed_data: %{"content" => content},
        parsed_at: DateTime.utc_now()
      })
      |> Repo.insert()

    WorkerHelper.log(
      job_id,
      "success",
      "[Chapter #{chapter_number}] Parsed (#{word_count} words)",
      coordinator_job_id
    )

    {:ok, store_job} =
      RpdReader.Scrapper.Workers.StoreChapterContent.new(%{
        "series_id" => series_id,
        "chapter_number" => chapter_number,
        "chapter_title" => chapter_title,
        "parsed_result_id" => parsed.id,
        "coordinator_job_id" => coordinator_job_id
      })
      |> Oban.insert()

    WorkerHelper.record_lineage(job_id, store_job.id)

    :ok
  end
end
