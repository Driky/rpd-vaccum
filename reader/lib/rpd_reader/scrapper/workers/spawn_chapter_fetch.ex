defmodule RpdReader.Scrapper.Workers.SpawnChapterFetch do
  @moduledoc """
  Oban worker that spawns `FetchChapterContent` jobs from a parsed chapter list.

  For each chapter entry in the parsed result, it checks whether a
  `scrape_raw_results` row already exists for `(series_id, chapter_number)`.
  Only missing chapters get a new `FetchChapterContent` job enqueued.
  Records parent–child relationships in `scrape_job_lineage`.
  """

  use Oban.Worker, queue: :parse, max_attempts: 1

  import Ecto.Query

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeParsedResult, ScrapeRawResult}
  alias RpdReader.Scrapper.WorkerHelper
  alias RpdReader.Scrapper.Workers.{FetchChapterContent, StoreChapterContent}

  @impl Oban.Worker
  def perform(%Oban.Job{id: job_id, args: args}) do
    series_id = args["series_id"]
    parsed_result_id = args["parsed_result_id"]
    adapter_module = args["adapter_module"]
    coordinator_job_id = args["coordinator_job_id"]

    parsed = Repo.get!(ScrapeParsedResult, parsed_result_id)
    chapters = parsed.parsed_data["chapters"] || []

    # Find chapter numbers that already have raw results
    all_numbers = Enum.map(chapters, & &1["chapter_number"])

    existing_numbers =
      Repo.all(
        from(r in ScrapeRawResult,
          where:
            r.series_id == ^series_id and
              r.artifact_type == "chapter_content" and
              r.chapter_number in ^all_numbers,
          select: r.chapter_number
        )
      )

    missing = chapters |> Enum.reject(fn c -> c["chapter_number"] in existing_numbers end)

    WorkerHelper.log(
      job_id,
      "info",
      "[Chapters] #{length(missing)} new, #{length(existing_numbers)} already exist — spawning #{length(missing)} jobs",
      coordinator_job_id
    )

    Enum.each(missing, fn chapter ->
      {:ok, oban_job} =
        if Map.has_key?(chapter, "content") do
          store_chapter_inline(
            job_id,
            series_id,
            chapter,
            adapter_module,
            coordinator_job_id
          )
        else
          FetchChapterContent.new(%{
            "series_id" => series_id,
            "chapter_number" => chapter["chapter_number"],
            "chapter_url" => chapter["url"],
            "chapter_title" => chapter["title"],
            "adapter_module" => adapter_module,
            "coordinator_job_id" => coordinator_job_id
          })
          |> Oban.insert()
        end

      record_lineage(job_id, oban_job.id)
    end)

    WorkerHelper.broadcast_state(job_id, :completed, coordinator_job_id)

    :ok
  end

  # Inline-store path: chapter content arrived in the chapter list (RAPID API).
  # Insert raw + parsed DB rows, then enqueue StoreChapterContent directly,
  # bypassing FetchChapterContent and ParseChapterContent.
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
