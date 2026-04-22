defmodule RpdReader.Scrapper.Workers.OperationDispatcher do
  @moduledoc """
  Oban worker that routes targeted scrape/parse operations to the correct pipeline workers.

  Accepts `artifact`, `operation`, `scope`, and optional `chapter_numbers` / `source_url` in args,
  and fans out child jobs accordingly. The dispatcher's own `job_id` is passed as
  `coordinator_job_id` to all child jobs.

  Supported routes:
  - `chapter_list + fetch` → `FetchChapterList`
  - `series_meta + fetch` → `FetchSeriesMeta`
  - `series_meta + parse` → `ParseSeriesMeta` (latest raw meta result)
  - `cover + fetch` → `FetchCover` (cover_url from latest parsed meta)
  - `cover + parse` → rejected (unsupported)
  - `chapters + fetch` → `FetchChapterContent` per chapter, scoped by all/missing/range
  - `chapters + parse` → `ParseChapterContent` per chapter, scoped by all/missing/range
  """

  use Oban.Worker, queue: :discovery, max_attempts: 1

  import Ecto.Query

  alias RpdReader.Catalog.Chapter
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeParsedResult, ScrapeRawResult}
  alias RpdReader.Scrapper.WorkerHelper

  alias RpdReader.Scrapper.AdapterRegistry

  alias RpdReader.Scrapper.Workers.{
    FetchChapterContent,
    FetchChapterList,
    FetchCover,
    FetchSeriesMeta,
    ParseChapterContent,
    ParseSeriesMeta
  }

  defstruct [:scope, :chapter_numbers, :source_url, :adapter_module, :coordinator_job_id]

  @impl Oban.Worker
  def perform(%Oban.Job{id: job_id, args: args}) do
    adapter_module =
      args["adapter_module"] ||
        (args["source_url"] && (args["source_url"] |> AdapterRegistry.for_url() |> to_string()))

    opts = %__MODULE__{
      scope: args["scope"],
      chapter_numbers: args["chapter_numbers"],
      source_url: args["source_url"],
      adapter_module: adapter_module,
      coordinator_job_id: args["coordinator_job_id"] || job_id
    }

    route(job_id, args["series_id"], args["artifact"], args["operation"], opts)
  rescue
    e ->
      WorkerHelper.log(job_id, "error", Exception.message(e))
      reraise e, __STACKTRACE__
  end

  # ── Route dispatch ───────────────────────────────────────────────────────────

  defp route(job_id, series_id, "chapter_list", "fetch", opts) do
    {:ok, child} =
      FetchChapterList.new(%{
        "series_id" => series_id,
        "series_url" => opts.source_url,
        "adapter_module" => opts.adapter_module,
        "coordinator_job_id" => opts.coordinator_job_id
      })
      |> Oban.insert()

    WorkerHelper.record_lineage(job_id, child.id)
    :ok
  end

  defp route(job_id, series_id, "series_meta", "fetch", opts) do
    {:ok, child} =
      FetchSeriesMeta.new(%{
        "series_id" => series_id,
        "series_url" => opts.source_url,
        "adapter_module" => opts.adapter_module,
        "coordinator_job_id" => opts.coordinator_job_id
      })
      |> Oban.insert()

    WorkerHelper.record_lineage(job_id, child.id)
    :ok
  end

  defp route(job_id, series_id, "series_meta", "parse", opts) do
    case latest_raw(series_id, "series_meta") do
      nil ->
        WorkerHelper.log(
          job_id,
          "warn",
          "[series_meta] No raw result found",
          opts.coordinator_job_id
        )

        {:error, "no raw series_meta result"}

      raw ->
        {:ok, child} =
          ParseSeriesMeta.new(%{
            "series_id" => series_id,
            "raw_result_id" => raw.id,
            "coordinator_job_id" => opts.coordinator_job_id
          })
          |> Oban.insert()

        WorkerHelper.record_lineage(job_id, child.id)
        :ok
    end
  end

  defp route(job_id, series_id, "cover", "fetch", opts) do
    case latest_parsed_meta(series_id) do
      nil ->
        WorkerHelper.log(job_id, "warn", "[cover] No parsed meta found", opts.coordinator_job_id)
        {:error, "no parsed series_meta result"}

      %{parsed_data: data} ->
        cover_url = data["cover_url"]

        {:ok, child} =
          FetchCover.new(%{
            "series_id" => series_id,
            "cover_url" => cover_url,
            "adapter_module" => opts.adapter_module,
            "coordinator_job_id" => opts.coordinator_job_id
          })
          |> Oban.insert()

        WorkerHelper.record_lineage(job_id, child.id)
        :ok
    end
  end

  defp route(_job_id, _series_id, "cover", "parse", _opts) do
    {:error, "unsupported: cover has no parse step"}
  end

  defp route(job_id, series_id, "chapters", "fetch", opts) do
    fetch_chapters(job_id, series_id, opts)
  end

  defp route(job_id, series_id, "chapters", "parse", opts) do
    parse_chapters(job_id, series_id, opts)
  end

  # ── Chapter fetch helpers ────────────────────────────────────────────────────

  defp fetch_chapters(job_id, series_id, %{scope: "all"} = opts) do
    with %{parsed_data: data, adapter_module: adapter} <- latest_chapter_list(series_id) do
      (data["chapters"] || [])
      |> Enum.each(&enqueue_fetch(job_id, series_id, &1, adapter, opts.coordinator_job_id))
    end

    :ok
  end

  defp fetch_chapters(job_id, series_id, %{scope: "missing"} = opts) do
    with %{parsed_data: data, adapter_module: adapter} <- latest_chapter_list(series_id) do
      chapters = data["chapters"] || []
      all_numbers = Enum.map(chapters, & &1["chapter_number"])

      existing =
        Repo.all(
          from(r in ScrapeRawResult,
            where:
              r.series_id == ^series_id and
                r.artifact_type == "chapter_content" and
                r.chapter_number in ^all_numbers,
            select: r.chapter_number
          )
        )

      chapters
      |> Enum.reject(fn c -> c["chapter_number"] in existing end)
      |> Enum.each(&enqueue_fetch(job_id, series_id, &1, adapter, opts.coordinator_job_id))
    end

    :ok
  end

  defp fetch_chapters(
         job_id,
         series_id,
         %{scope: "range", chapter_numbers: chapter_numbers} = opts
       ) do
    with %{parsed_data: data, adapter_module: adapter} <- latest_chapter_list(series_id) do
      (data["chapters"] || [])
      |> Enum.filter(fn c -> c["chapter_number"] in chapter_numbers end)
      |> Enum.each(&enqueue_fetch(job_id, series_id, &1, adapter, opts.coordinator_job_id))
    end

    :ok
  end

  defp enqueue_fetch(job_id, series_id, chapter, adapter, coordinator_job_id) do
    {:ok, child} =
      FetchChapterContent.new(%{
        "series_id" => series_id,
        "chapter_number" => chapter["chapter_number"],
        "chapter_url" => chapter["url"],
        "chapter_title" => chapter["title"],
        "adapter_module" => adapter,
        "coordinator_job_id" => coordinator_job_id
      })
      |> Oban.insert()

    WorkerHelper.record_lineage(job_id, child.id)
  end

  # ── Chapter parse helpers ────────────────────────────────────────────────────

  defp parse_chapters(job_id, series_id, %{scope: "all"} = opts) do
    titles = chapter_titles(series_id)

    Repo.all(
      from(r in ScrapeRawResult,
        where:
          r.series_id == ^series_id and
            r.artifact_type == "chapter_content" and
            not is_nil(r.chapter_number),
        group_by: r.chapter_number,
        select: %{chapter_number: r.chapter_number, raw_result_id: max(r.id)}
      )
    )
    |> Enum.each(fn %{chapter_number: num, raw_result_id: raw_id} ->
      enqueue_parse(
        job_id,
        series_id,
        num,
        raw_id,
        Map.get(titles, num, "Chapter #{num}"),
        opts.coordinator_job_id
      )
    end)

    :ok
  end

  defp parse_chapters(job_id, series_id, %{scope: "missing"} = opts) do
    titles = chapter_titles(series_id)

    Repo.all(
      from(r in ScrapeRawResult,
        left_join: c in Chapter,
        on: c.series_id == r.series_id and c.global_number == r.chapter_number,
        where:
          r.series_id == ^series_id and
            r.artifact_type == "chapter_content" and
            not is_nil(r.chapter_number) and
            is_nil(c.id),
        group_by: r.chapter_number,
        select: %{chapter_number: r.chapter_number, raw_result_id: max(r.id)}
      )
    )
    |> Enum.each(fn %{chapter_number: num, raw_result_id: raw_id} ->
      enqueue_parse(
        job_id,
        series_id,
        num,
        raw_id,
        Map.get(titles, num, "Chapter #{num}"),
        opts.coordinator_job_id
      )
    end)

    :ok
  end

  defp parse_chapters(
         job_id,
         series_id,
         %{scope: "range", chapter_numbers: chapter_numbers} = opts
       ) do
    titles = chapter_titles(series_id)

    raw_by_number =
      Repo.all(
        from(r in ScrapeRawResult,
          where:
            r.series_id == ^series_id and
              r.artifact_type == "chapter_content" and
              r.chapter_number in ^chapter_numbers,
          group_by: r.chapter_number,
          select: %{chapter_number: r.chapter_number, raw_result_id: max(r.id)}
        )
      )
      |> Map.new(fn %{chapter_number: n, raw_result_id: id} -> {n, id} end)

    Enum.each(chapter_numbers, fn num ->
      case Map.get(raw_by_number, num) do
        nil ->
          WorkerHelper.log(
            job_id,
            "warn",
            "[Chapter #{num}] No raw result — skipping parse",
            opts.coordinator_job_id
          )

        raw_id ->
          enqueue_parse(
            job_id,
            series_id,
            num,
            raw_id,
            Map.get(titles, num, "Chapter #{num}"),
            opts.coordinator_job_id
          )
      end
    end)

    :ok
  end

  defp enqueue_parse(job_id, series_id, chapter_number, raw_result_id, title, coordinator_job_id) do
    {:ok, child} =
      ParseChapterContent.new(%{
        "series_id" => series_id,
        "chapter_number" => chapter_number,
        "chapter_title" => title,
        "raw_result_id" => raw_result_id,
        "coordinator_job_id" => coordinator_job_id
      })
      |> Oban.insert()

    WorkerHelper.record_lineage(job_id, child.id)
  end

  # ── DB helpers ───────────────────────────────────────────────────────────────

  defp latest_raw(series_id, artifact_type) do
    Repo.one(
      from(r in ScrapeRawResult,
        where: r.series_id == ^series_id and r.artifact_type == ^artifact_type,
        order_by: [desc: r.id],
        limit: 1
      )
    )
  end

  defp latest_parsed_meta(series_id) do
    Repo.one(
      from(p in ScrapeParsedResult,
        join: r in ScrapeRawResult,
        on: p.raw_result_id == r.id,
        where: r.series_id == ^series_id and r.artifact_type == "series_meta",
        order_by: [desc: p.id],
        limit: 1,
        select: %{id: p.id, parsed_data: p.parsed_data}
      )
    )
  end

  defp latest_chapter_list(series_id) do
    Repo.one(
      from(p in ScrapeParsedResult,
        join: r in ScrapeRawResult,
        on: p.raw_result_id == r.id,
        where: r.series_id == ^series_id and r.artifact_type == "chapter_list",
        order_by: [desc: p.id],
        limit: 1,
        select: %{parsed_data: p.parsed_data, adapter_module: r.adapter_module}
      )
    )
  end

  defp chapter_titles(series_id) do
    case latest_chapter_list(series_id) do
      %{parsed_data: %{"chapters" => chapters}} ->
        Map.new(chapters, fn c -> {c["chapter_number"], c["title"]} end)

      _ ->
        %{}
    end
  end
end
