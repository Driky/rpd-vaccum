defmodule RpdReader.Scrapper.Workers.SpawnChapterFetch do
  @moduledoc """
  Oban worker that spawns fetch/parse jobs from a parsed chapter list.

  For each chapter entry in the parsed result, applies three-way routing:
  1. Chapter already has a row in the `chapters` catalog table → skip
  2. Chapter has a `scrape_raw_results` row but no `chapters` row → enqueue `ParseChapterContent`
  3. Chapter has neither → enqueue `FetchChapterContent` (or store inline if content is present)

  Records parent–child relationships in `scrape_job_lineage`.
  """

  use Oban.Worker, queue: :parse, max_attempts: 1

  import Ecto.Query

  alias RpdReader.Catalog.Chapter
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeParsedResult, ScrapeRawResult}
  alias RpdReader.Scrapper.WorkerHelper
  alias RpdReader.Scrapper.Workers.{FetchChapterContent, ParseChapterContent, StoreChapterContent}

  @impl Oban.Worker
  def perform(%Oban.Job{id: job_id, args: args}) do
    series_id = args["series_id"]
    parsed_result_id = args["parsed_result_id"]
    adapter_module = args["adapter_module"]
    coordinator_job_id = args["coordinator_job_id"]

    parsed = Repo.get!(ScrapeParsedResult, parsed_result_id)
    chapters = parsed.parsed_data["chapters"] || []

    all_numbers = Enum.map(chapters, & &1["chapter_number"])

    catalog_numbers =
      Repo.all(
        from(c in Chapter,
          where: c.series_id == ^series_id and c.global_number in ^all_numbers,
          select: c.global_number
        )
      )

    raw_by_number =
      Repo.all(
        from(r in ScrapeRawResult,
          where:
            r.series_id == ^series_id and
              r.artifact_type == "chapter_content" and
              r.chapter_number in ^all_numbers,
          group_by: r.chapter_number,
          select: %{chapter_number: r.chapter_number, raw_result_id: max(r.id)}
        )
      )
      |> Map.new(fn %{chapter_number: n, raw_result_id: id} -> {n, id} end)

    reparse_numbers =
      raw_by_number |> Map.keys() |> Enum.reject(&(&1 in catalog_numbers))

    fetch_numbers = (all_numbers -- catalog_numbers) -- reparse_numbers

    WorkerHelper.log(
      job_id,
      "info",
      "[Chapters] #{length(fetch_numbers)} fetch, #{length(reparse_numbers)} reparse, #{length(catalog_numbers)} skip",
      coordinator_job_id
    )

    Enum.each(chapters, fn chapter ->
      number = chapter["chapter_number"]

      cond do
        number in catalog_numbers ->
          WorkerHelper.log(
            job_id,
            "info",
            "[Chapter #{number}] Skip — already in catalog",
            coordinator_job_id
          )

        raw_result_id = Map.get(raw_by_number, number) ->
          WorkerHelper.log(
            job_id,
            "info",
            "[Chapter #{number}] Reparse from existing raw result",
            coordinator_job_id
          )

          {:ok, oban_job} =
            ParseChapterContent.new(%{
              "series_id" => series_id,
              "chapter_number" => number,
              "chapter_title" => chapter["title"],
              "raw_result_id" => raw_result_id,
              "coordinator_job_id" => coordinator_job_id
            })
            |> Oban.insert()

          record_lineage(job_id, oban_job.id)

        Map.has_key?(chapter, "content") ->
          {:ok, oban_job} =
            store_chapter_inline(
              job_id,
              series_id,
              chapter,
              adapter_module,
              coordinator_job_id
            )

          record_lineage(job_id, oban_job.id)

        true ->
          WorkerHelper.log(
            job_id,
            "info",
            "[Chapter #{number}] Fetch from source",
            coordinator_job_id
          )

          {:ok, oban_job} =
            FetchChapterContent.new(%{
              "series_id" => series_id,
              "chapter_number" => number,
              "chapter_url" => chapter["url"],
              "chapter_title" => chapter["title"],
              "adapter_module" => adapter_module,
              "coordinator_job_id" => coordinator_job_id
            })
            |> Oban.insert()

          record_lineage(job_id, oban_job.id)
      end
    end)

    WorkerHelper.broadcast_state(job_id, :completed, coordinator_job_id)

    :ok
  end

  @spec store_chapter_inline(
          integer(),
          integer(),
          map(),
          String.t(),
          integer() | nil
        ) :: {:ok, Oban.Job.t()}
  defp store_chapter_inline(
         parent_job_id,
         series_id,
         chapter,
         adapter_module,
         coordinator_job_id
       ) do
    now = DateTime.utc_now()
    chapter_number = chapter["chapter_number"]
    content = chapter["content"]
    word_count = content |> String.split() |> length()

    {:ok, raw} =
      %ScrapeRawResult{}
      |> ScrapeRawResult.changeset(%{
        artifact_type: "chapter_content",
        series_id: series_id,
        chapter_number: chapter_number,
        adapter_module: adapter_module,
        url: chapter["url"],
        raw_data: content,
        fetched_at: now
      })
      |> Repo.insert()

    {:ok, parsed} =
      %ScrapeParsedResult{}
      |> ScrapeParsedResult.changeset(%{
        raw_result_id: raw.id,
        parsed_data: %{"content" => content},
        parsed_at: now
      })
      |> Repo.insert()

    WorkerHelper.log(
      parent_job_id,
      "success",
      "[Chapter #{chapter_number}] Stored inline (#{word_count} words)",
      coordinator_job_id
    )

    StoreChapterContent.new(%{
      "series_id" => series_id,
      "chapter_number" => chapter_number,
      "chapter_title" => chapter["title"],
      "parsed_result_id" => parsed.id,
      "coordinator_job_id" => coordinator_job_id
    })
    |> Oban.insert()
  end

  defp record_lineage(parent_job_id, child_job_id) do
    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

    Repo.insert_all(
      "scrape_job_lineage",
      [%{parent_job_id: parent_job_id, child_job_id: child_job_id, inserted_at: now}],
      on_conflict: :nothing
    )
  end
end
