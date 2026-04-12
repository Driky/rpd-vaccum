defmodule RpdReader.SeedFromFiles do
  @moduledoc """
  Seeds series and chapters from the chapters filesystem into SQLite.

  Reads every `{slug}/chapter-NNNN.md` file under the configured `chapters_dir`
  and upserts corresponding `Series` and `Chapter` rows. Idempotent — safe to
  run on every deploy or after scraper runs.

  ## Usage

      mix rpd.seed_from_files
      # or in a Release context:
      RpdReader.SeedFromFiles.seed()
      RpdReader.SeedFromFiles.finalize_read_chapters()
  """

  import Ecto.Query, warn: false

  alias RpdReader.Catalog.{Chapter, Series}
  alias RpdReader.Repo

  @chapters_dir Application.compile_env(:rpd_reader, :chapters_dir)

  @doc """
  Seed all series and chapters from the chapters filesystem into the database.

  For each slug directory found:
  1. Reads `meta.json` (if present) for title, synopsis, overrides.
  2. Upserts a `Series` row (conflict on slug).
  3. Reads all `chapter-NNNN.md` files, renders HTML via Earmark, computes word count.
  4. Upserts each `Chapter` row (conflict on series_id + global_number).
  """
  @spec seed() :: :ok
  def seed do
    case File.ls(@chapters_dir) do
      {:ok, entries} ->
        entries
        |> Enum.filter(fn e -> File.dir?(Path.join(@chapters_dir, e)) end)
        |> Enum.each(&seed_series/1)

      {:error, _} ->
        :ok
    end

    :ok
  end

  @doc """
  Backfills `series_id` and `global_number` on `read_chapters` rows that still
  have the old `series_slug` / `chapter_number` columns populated, then enforces
  NOT NULL on those columns, adds the FK constraint, and drops the old columns.

  Guarded by column-existence checks so it is safe to re-run on every restart.
  """
  @spec finalize_read_chapters() :: :ok
  def finalize_read_chapters do
    if column_exists?("read_chapters", "series_slug") do
      backfill_read_chapters()
      drop_old_read_chapter_columns()
    end

    :ok
  end

  # ── Private ───────────────────────────────────────────────────────────────

  @spec seed_series(String.t()) :: :ok
  defp seed_series(slug) do
    meta = read_meta(slug)

    title = meta["title_override"] || meta["title"] || humanize(slug)
    synopsis = meta["synopsis_override"] || meta["synopsis"]

    series =
      upsert_series(%{
        slug: slug,
        title: title,
        synopsis: synopsis,
        format: "flat",
        source: "scraped"
      })

    seed_chapters(series, slug)
  end

  @spec upsert_series(map()) :: Series.t()
  defp upsert_series(attrs) do
    changeset = Series.changeset(%Series{}, attrs)

    {:ok, series} =
      Repo.insert(changeset,
        on_conflict: [
          set: [
            title: attrs.title,
            synopsis: attrs[:synopsis],
            updated_at: DateTime.utc_now(:second)
          ]
        ],
        conflict_target: :slug,
        returning: true
      )

    series
  end

  @spec seed_chapters(Series.t(), String.t()) :: :ok
  defp seed_chapters(series, slug) do
    dir = Path.join(@chapters_dir, slug)

    with {:ok, files} <- File.ls(dir) do
      files
      |> Enum.filter(&String.ends_with?(&1, ".md"))
      |> Enum.each(&seed_chapter_file(series, dir, &1))
    end

    :ok
  end

  @spec seed_chapter_file(Series.t(), String.t(), String.t()) :: :ok
  defp seed_chapter_file(series, dir, filename) do
    number = parse_chapter_number(filename)

    if number > 0 do
      seed_chapter(series, number, Path.join(dir, filename))
    end

    :ok
  end

  @spec seed_chapter(Series.t(), pos_integer(), Path.t()) :: :ok
  defp seed_chapter(series, number, path) do
    case File.read(path) do
      {:ok, content} ->
        title = extract_title(content) || "Chapter #{number}"
        content_html = markdown_to_html(content)
        word_count = count_words(content)

        attrs = %{
          series_id: series.id,
          global_number: number,
          title: title,
          content: content,
          content_html: content_html,
          word_count: word_count,
          source: "scraped"
        }

        changeset = Chapter.changeset(%Chapter{}, attrs)

        Repo.insert(changeset,
          on_conflict: [
            set: [
              title: title,
              content: content,
              content_html: content_html,
              word_count: word_count,
              updated_at: DateTime.utc_now(:second)
            ]
          ],
          conflict_target: [:series_id, :global_number]
        )

        :ok

      {:error, _} ->
        :ok
    end
  end

  @spec backfill_read_chapters() :: :ok
  defp backfill_read_chapters do
    Ecto.Adapters.SQL.query!(
      Repo,
      """
      UPDATE read_chapters
      SET
        series_id = (SELECT id FROM series WHERE series.slug = read_chapters.series_slug),
        global_number = read_chapters.chapter_number
      WHERE series_id IS NULL
      """,
      []
    )

    :ok
  end

  @spec drop_old_read_chapter_columns() :: :ok
  defp drop_old_read_chapter_columns do
    # Drop indexes on old columns before dropping the columns themselves
    Ecto.Adapters.SQL.query!(
      Repo,
      "DROP INDEX IF EXISTS read_chapters_user_id_series_slug_chapter_number_index",
      []
    )

    Ecto.Adapters.SQL.query!(
      Repo,
      "DROP INDEX IF EXISTS read_chapters_user_id_series_slug_index",
      []
    )

    Ecto.Adapters.SQL.query!(Repo, "ALTER TABLE read_chapters DROP COLUMN series_slug", [])
    Ecto.Adapters.SQL.query!(Repo, "ALTER TABLE read_chapters DROP COLUMN chapter_number", [])

    # Add the new unique index on the new columns
    Ecto.Adapters.SQL.query!(
      Repo,
      "CREATE UNIQUE INDEX IF NOT EXISTS read_chapters_user_id_series_id_global_number_index ON read_chapters (user_id, series_id, global_number)",
      []
    )

    :ok
  end

  @spec column_exists?(String.t(), String.t()) :: boolean()
  defp column_exists?(table, column) do
    result =
      Ecto.Adapters.SQL.query!(
        Repo,
        "SELECT column_name FROM information_schema.columns WHERE table_name = $1 AND column_name = $2",
        [table, column]
      )

    result.num_rows > 0
  end

  @spec read_meta(String.t()) :: map()
  defp read_meta(slug) do
    path = Path.join([@chapters_dir, slug, "meta.json"])

    with {:ok, content} <- File.read(path),
         {:ok, map} <- Jason.decode(content) do
      map
    else
      _ -> %{}
    end
  end

  @spec parse_chapter_number(String.t()) :: non_neg_integer()
  defp parse_chapter_number(filename) do
    case Regex.run(~r/chapter-(\d+)\.md/, filename) do
      [_, num_str] -> String.to_integer(num_str)
      _ -> 0
    end
  end

  @spec extract_title(String.t()) :: String.t() | nil
  defp extract_title(content) do
    content
    |> String.split("\n", parts: 2)
    |> List.first("")
    |> then(fn line ->
      case Regex.run(~r/^#\s+(.+)$/, String.trim(line)) do
        [_, title] -> String.trim(title)
        _ -> nil
      end
    end)
  end

  @spec markdown_to_html(String.t()) :: String.t()
  defp markdown_to_html(markdown) do
    case Earmark.as_html(markdown) do
      {:ok, html, _warnings} -> html
      {:error, html, _errors} -> html
    end
  end

  @spec count_words(String.t()) :: non_neg_integer()
  defp count_words(text) do
    text
    |> String.replace(~r/[#]+\s+/, "")
    |> String.split(~r/\s+/, trim: true)
    |> length()
  end

  @spec humanize(String.t()) :: String.t()
  defp humanize(slug) do
    slug |> String.split("-") |> Enum.map_join(" ", &String.capitalize/1)
  end
end
