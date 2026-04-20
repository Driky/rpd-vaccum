defmodule RpdReader.Scrapper.JobQueries do
  @moduledoc """
  Read-only database query helpers for Scrapper LiveViews.

  Centralises all raw SQL and Ecto queries that `ScrapperLive` and
  `JobsLive` need, keeping those LiveView modules focused on UI concerns.
  """

  import Ecto.Query, warn: false

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeJobLog, ScrapeParsedResult, ScrapeRawResult}

  @scrape_worker_prefix "RpdReader.Scrapper.Workers."

  @doc """
  Returns all log entries for a coordinator job and its full descendant tree,
  ordered by log time ascending.
  """
  @spec load_job_logs(integer()) :: [%{level: String.t(), message: String.t()}]
  def load_job_logs(job_id) do
    sql = """
    WITH RECURSIVE all_jobs AS (
      SELECT $1::bigint AS job_id
      UNION ALL
      SELECT l.child_job_id
      FROM scrape_job_lineage l
      JOIN all_jobs a ON l.parent_job_id = a.job_id
    )
    SELECT level, message
    FROM scrape_job_logs
    WHERE oban_job_id IN (SELECT job_id FROM all_jobs)
    ORDER BY logged_at ASC
    """

    {:ok, %{rows: rows}} = Repo.query(sql, [job_id])
    Enum.map(rows, fn [level, message] -> %{level: level, message: message} end)
  end

  @doc """
  Returns `true` if the coordinator job or any descendant is still in an active
  Oban state (`available`, `scheduled`, `executing`, or `retryable`).

  Uses a recursive CTE to traverse the full lineage tree, matching the same
  approach as `load_job_logs/1`.
  """
  @spec pipeline_active?(integer()) :: boolean()
  def pipeline_active?(coordinator_job_id) do
    sql = """
    WITH RECURSIVE all_jobs AS (
      SELECT $1::bigint AS job_id
      UNION ALL
      SELECT l.child_job_id
      FROM scrape_job_lineage l
      JOIN all_jobs a ON l.parent_job_id = a.job_id
    )
    SELECT EXISTS (
      SELECT 1
      FROM oban_jobs j
      WHERE j.id IN (SELECT job_id FROM all_jobs)
        AND j.state IN ('available', 'scheduled', 'executing', 'retryable')
    )
    """

    {:ok, %{rows: [[result]]}} = Repo.query(sql, [coordinator_job_id])
    result
  end

  @doc """
  Returns the final state of a completed pipeline by inspecting descendant job
  states.

  - `:ok`      — coordinator completed and all descendants in terminal
                 non-discarded states
  - `:partial` — coordinator completed but some descendants were discarded
  - `:error`   — coordinator itself was discarded
  """
  @spec pipeline_final_state(integer()) :: :ok | :partial | :error
  def pipeline_final_state(coordinator_job_id) do
    coordinator_state =
      Repo.one(
        from(j in "oban_jobs",
          where: j.id == ^coordinator_job_id,
          select: j.state
        )
      )

    if coordinator_state == "discarded" do
      :error
    else
      sql = """
      WITH RECURSIVE all_jobs AS (
        SELECT $1::bigint AS job_id
        UNION ALL
        SELECT l.child_job_id
        FROM scrape_job_lineage l
        JOIN all_jobs a ON l.parent_job_id = a.job_id
      )
      SELECT EXISTS (
        SELECT 1
        FROM oban_jobs j
        WHERE j.id IN (SELECT job_id FROM all_jobs)
          AND j.state = 'discarded'
      )
      """

      {:ok, %{rows: [[any_discarded]]}} = Repo.query(sql, [coordinator_job_id])
      if any_discarded, do: :partial, else: :ok
    end
  end

  @doc """
  Finds chapters missing raw content data for the given series.

  Returns:
  - `{:nothing_missing}` — all chapters already have raw data
  - `{:no_chapter_list, count}` — chapters are missing but no chapter list
    has been parsed yet (scrape first to enable raw fetch)
  - `{:ok, job_args}` — list of argument maps ready for `FetchChapterContent`
  """
  @spec find_missing_raw_chapters(integer()) ::
          {:nothing_missing} | {:no_chapter_list, pos_integer()} | {:ok, [map()]}
  def find_missing_raw_chapters(series_id) do
    all_chapter_numbers =
      Repo.all(
        from(c in "chapters",
          where: c.series_id == ^series_id,
          select: c.global_number
        )
      )

    existing_raw_numbers =
      Repo.all(
        from(r in "scrape_raw_results",
          where:
            r.series_id == ^series_id and r.artifact_type == "chapter_content" and
              not is_nil(r.chapter_number),
          select: r.chapter_number
        )
      )

    missing_numbers = all_chapter_numbers -- existing_raw_numbers

    if missing_numbers == [] do
      {:nothing_missing}
    else
      case chapters_from_parsed_list(series_id, missing_numbers) do
        [] -> {:no_chapter_list, length(missing_numbers)}
        job_args -> {:ok, job_args}
      end
    end
  end

  @doc """
  Builds `FetchChapterContent` job args for the given missing chapter numbers
  using the latest parsed chapter list for the series.

  Returns an empty list if no parsed chapter list exists yet.
  """
  @spec chapters_from_parsed_list(integer(), [integer()]) :: [map()]
  def chapters_from_parsed_list(series_id, missing_numbers) do
    latest =
      Repo.one(
        from(p in ScrapeParsedResult,
          join: r in ScrapeRawResult,
          on: p.raw_result_id == r.id,
          where: r.series_id == ^series_id and r.artifact_type == "chapter_list",
          order_by: [desc: p.parsed_at],
          limit: 1,
          select: %{parsed_data: p.parsed_data, adapter_module: r.adapter_module}
        )
      )

    case latest do
      nil ->
        []

      %{parsed_data: parsed_data, adapter_module: adapter_module} ->
        (parsed_data["chapters"] || [])
        |> Enum.filter(fn c -> c["chapter_number"] in missing_numbers end)
        |> Enum.map(fn c ->
          %{
            "series_id" => series_id,
            "chapter_number" => c["chapter_number"],
            "chapter_url" => c["url"],
            "chapter_title" => c["title"],
            "adapter_module" => adapter_module
          }
        end)
    end
  end

  @doc """
  Finds chapters for the given series that have raw data but no catalog entry.

  Returns a list of maps with: `raw_result_id`, `chapter_number`, `series_id`,
  `adapter_module`, and `chapter_title` (from the latest chapter-list parse, or
  `"Chapter N"` when no chapter list exists). Only `scrape_raw_results` rows
  with `artifact_type = "chapter_content"` and no matching `chapters` row
  (matched on `series_id` + `global_number = chapter_number`) are returned.
  """
  @spec find_chapters_needing_reparse(integer()) :: [map()]
  def find_chapters_needing_reparse(series_id) do
    raw_rows =
      Repo.all(
        from(r in ScrapeRawResult,
          left_join: c in "chapters",
          on: c.series_id == r.series_id and c.global_number == r.chapter_number,
          where:
            r.series_id == ^series_id and r.artifact_type == "chapter_content" and
              not is_nil(r.chapter_number) and is_nil(c.id),
          select: %{
            raw_result_id: r.id,
            chapter_number: r.chapter_number,
            series_id: r.series_id,
            adapter_module: r.adapter_module
          }
        )
      )

    titles_by_number = chapter_titles_from_parsed_list(series_id)

    Enum.map(raw_rows, fn row ->
      title = Map.get(titles_by_number, row.chapter_number, "Chapter #{row.chapter_number}")
      Map.put(row, :chapter_title, title)
    end)
  end

  @spec chapter_titles_from_parsed_list(integer()) :: %{integer() => String.t()}
  defp chapter_titles_from_parsed_list(series_id) do
    latest =
      Repo.one(
        from(p in ScrapeParsedResult,
          join: r in ScrapeRawResult,
          on: p.raw_result_id == r.id,
          where: r.series_id == ^series_id and r.artifact_type == "chapter_list",
          order_by: [desc: p.parsed_at],
          limit: 1,
          select: p.parsed_data
        )
      )

    case latest do
      nil ->
        %{}

      %{"chapters" => chapters} ->
        Map.new(chapters, fn c -> {c["chapter_number"], c["title"]} end)

      _ ->
        %{}
    end
  end

  @doc """
  Returns active Oban jobs whose `args` contain `series_id` equal to the given value.

  Active states: `available`, `executing`, `scheduled`, `retryable`.
  Results are ordered by insertion time ascending.
  """
  @spec find_jobs_for_series(integer()) :: [
          %{id: integer(), worker: String.t(), state: String.t()}
        ]
  def find_jobs_for_series(series_id) do
    Repo.all(
      from(j in "oban_jobs",
        where:
          fragment("(?->>'series_id')::integer", j.args) == ^series_id and
            j.state in ~w(available executing scheduled retryable),
        order_by: [asc: j.inserted_at],
        select: %{id: j.id, worker: j.worker, state: j.state}
      )
    )
  end

  # Maps UI panel artifact names to their corresponding DB artifact_type values.
  @artifact_to_raw_type %{
    "chapter_list" => "chapter_list",
    "series_meta" => "series_meta",
    "cover" => "cover",
    "chapters" => "chapter_content"
  }

  @doc """
  Returns the set of panel artifact names that have at least one raw result for the given series.

  Artifact names use the panel form values: "chapter_list", "series_meta", "cover", "chapters".
  """
  @spec artifacts_with_raw(integer()) :: MapSet.t(String.t())
  def artifacts_with_raw(series_id) do
    raw_types =
      Repo.all(
        from(r in ScrapeRawResult,
          where: r.series_id == ^series_id,
          select: r.artifact_type,
          distinct: true
        )
      )
      |> MapSet.new()

    @artifact_to_raw_type
    |> Enum.filter(fn {_artifact, raw_type} -> MapSet.member?(raw_types, raw_type) end)
    |> Enum.map(fn {artifact, _} -> artifact end)
    |> MapSet.new()
  end

  @doc "Lists the 200 most recent Oban scrape jobs, ordered by insertion time descending."
  @spec list_jobs() :: [map()]
  def list_jobs do
    Repo.all(
      from(j in "oban_jobs",
        where: like(j.worker, ^"#{@scrape_worker_prefix}%"),
        order_by: [desc: j.inserted_at],
        limit: 200,
        select: %{
          id: j.id,
          worker: j.worker,
          queue: j.queue,
          state: j.state,
          attempt: j.attempt,
          max_attempts: j.max_attempts,
          inserted_at: j.inserted_at,
          scheduled_at: j.scheduled_at,
          args: j.args
        }
      )
    )
  end

  @doc "Loads a single Oban scrape job by ID, or returns `nil` if not found."
  @spec load_job(integer()) :: map() | nil
  def load_job(job_id) do
    Repo.one(
      from(j in "oban_jobs",
        where: j.id == ^job_id,
        select: %{
          id: j.id,
          worker: j.worker,
          queue: j.queue,
          state: j.state,
          attempt: j.attempt,
          max_attempts: j.max_attempts,
          inserted_at: j.inserted_at,
          scheduled_at: j.scheduled_at,
          args: j.args,
          errors: j.errors
        }
      )
    )
  end

  @doc """
  Loads log entries for a single Oban job ordered by log time ascending.

  For the full recursive pipeline log, use `load_job_logs/1` instead.
  """
  @spec load_logs(integer()) :: [%{level: String.t(), message: String.t()}]
  def load_logs(job_id) do
    Repo.all(
      from(l in ScrapeJobLog,
        where: l.oban_job_id == ^job_id,
        order_by: [asc: l.logged_at],
        select: %{level: l.level, message: l.message}
      )
    )
  end

  @doc "Loads direct child jobs for an Oban job via `scrape_job_lineage`."
  @spec load_children(integer()) :: [map()]
  def load_children(job_id) do
    Repo.all(
      from(j in "oban_jobs",
        join: lin in "scrape_job_lineage",
        on: lin.child_job_id == j.id,
        where: lin.parent_job_id == ^job_id,
        select: %{
          id: j.id,
          worker: j.worker,
          state: j.state
        }
      )
    )
  end
end
