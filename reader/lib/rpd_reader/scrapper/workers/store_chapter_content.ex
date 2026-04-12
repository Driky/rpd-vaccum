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

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}) do
    series_id = args["series_id"]
    chapter_number = args["chapter_number"]
    parsed_result_id = args["parsed_result_id"]
    chapter_title = args["chapter_title"] || "Chapter #{chapter_number}"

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

    :ok
  end
end
