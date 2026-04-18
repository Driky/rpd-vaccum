defmodule RpdReader.Scrapper.Workers.StoreChapterContent do
  @moduledoc """
  Oban worker that persists parsed chapter content into the catalog.

  Reads the `scrape_parsed_results` row for `parsed_result_id`, then calls
  `Catalog.upsert_scraped_chapter/2` to insert or update the chapter record.
  """

  use Oban.Worker, queue: :store, max_attempts: 1

  alias RpdReader.Catalog
  alias RpdReader.Catalog.Series
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.ScrapeParsedResult
  alias RpdReader.Scrapper.WorkerHelper

  @impl Oban.Worker
  def perform(%Oban.Job{id: job_id, args: args}) do
    series_id = args["series_id"]
    chapter_number = args["chapter_number"]
    parsed_result_id = args["parsed_result_id"]
    chapter_title = args["chapter_title"] || "Chapter #{chapter_number}"
    coordinator_job_id = args["coordinator_job_id"]

    parsed = Repo.get!(ScrapeParsedResult, parsed_result_id)
    content = parsed.parsed_data["content"]

    series = Repo.get!(Series, series_id)
    word_count = content |> String.split() |> length()

    {:ok, _} =
      Catalog.upsert_scraped_chapter(series, %{
        number: chapter_number,
        title: chapter_title,
        content: content,
        word_count: word_count
      })

    WorkerHelper.log(
      job_id,
      "success",
      "[Chapter #{chapter_number}] Saved to catalog",
      coordinator_job_id
    )

    WorkerHelper.broadcast_state(job_id, :completed, coordinator_job_id)

    :ok
  end
end
