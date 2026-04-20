defmodule RpdReader.Catalog do
  @moduledoc """
  Context for series, volumes, and chapter data.

  Chapter content is stored in SQLite. Cover images remain on the filesystem.

  Directory structure used for covers:
      chapters/
        {series-slug}/
          cover.jpg          (optional, written by the scrapper)
  """

  import Ecto.Query, warn: false

  require Logger

  alias RpdReader.Catalog.{Chapter, Series, SeriesSource, Volume}
  alias RpdReader.Repo

  @chapters_dir Application.compile_env(:rpd_reader, :chapters_dir)

  # ── Types ────────────────────────────────────────────────────────────────

  @type series_info :: %{
          id: pos_integer(),
          slug: String.t(),
          title: String.t(),
          format: String.t(),
          chapter_count: non_neg_integer(),
          synopsis: String.t() | nil,
          title_override: String.t() | nil,
          synopsis_override: String.t() | nil,
          cover_filename: String.t() | nil,
          cover_hue: non_neg_integer(),
          last_scraped_at: String.t() | nil,
          last_chapter: non_neg_integer() | nil,
          source_urls: [%{url: String.t(), last_used_at: DateTime.t() | nil}],
          missing_raw_count: non_neg_integer(),
          missing_chapter_count: non_neg_integer(),
          reparse_count: non_neg_integer(),
          genres: [%{id: pos_integer(), name: String.t(), slug: String.t()}]
        }

  @type chapter_summary :: %{
          id: pos_integer(),
          number: pos_integer(),
          title: String.t(),
          volume_number: pos_integer() | nil
        }

  @type chapter :: %{
          id: pos_integer(),
          number: pos_integer(),
          title: String.t(),
          html: String.t(),
          volume_number: pos_integer() | nil
        }

  # ── Public API ───────────────────────────────────────────────────────────

  @doc """
  List all available series from the database.

  Returns a list of series sorted alphabetically by slug, each enriched with
  cover filename, cover hue and scrapper metadata from meta.json (if present).
  """
  @spec list_series() :: [series_info()]
  def list_series do
    chapter_counts =
      Repo.all(from(c in Chapter, group_by: c.series_id, select: {c.series_id, count(c.id)}))
      |> Map.new()

    source_urls_by_series =
      Repo.all(
        from(ss in SeriesSource,
          order_by: [desc_nulls_last: ss.last_used_at],
          select: %{series_id: ss.series_id, url: ss.url, last_used_at: ss.last_used_at}
        )
      )
      |> Enum.group_by(& &1.series_id, &Map.take(&1, [:url, :last_used_at]))

    missing_raw_by_series = count_missing_raw_by_series()
    missing_chapters_by_series = count_missing_chapters_by_series()
    reparse_by_series = count_reparse_by_series()
    genres_by_series = load_genres_by_series()

    Repo.all(from(s in Series, order_by: s.slug))
    |> Enum.map(fn series ->
      build_series_info(
        series,
        Map.get(chapter_counts, series.id, 0),
        Map.get(source_urls_by_series, series.id, []),
        Map.get(missing_raw_by_series, series.id, 0),
        Map.get(genres_by_series, series.id, []),
        Map.get(reparse_by_series, series.id, 0),
        Map.get(missing_chapters_by_series, series.id, 0)
      )
    end)
  end

  @doc """
  Fetch a series by primary key, raising if not found.
  """
  @spec get_series!(integer()) :: Series.t()
  def get_series!(id), do: Repo.get!(Series, id)

  @doc """
  Fetch a volume by series_id and number, raising if not found.
  """
  @spec get_volume_by!(integer(), integer()) :: Volume.t()
  def get_volume_by!(series_id, vol_number),
    do: Repo.get_by!(Volume, series_id: series_id, number: vol_number)

  @doc """
  Return enriched metadata for a single series.

  Returns a `series_info` map for the given slug, or `nil` if not found.
  """
  @spec get_series_meta(String.t()) :: series_info() | nil
  def get_series_meta(slug) do
    case Repo.get_by(Series, slug: slug) do
      nil ->
        nil

      series ->
        count = Repo.aggregate(from(c in Chapter, where: c.series_id == ^series.id), :count)

        reparse_count =
          Repo.one(
            from(r in "scrape_raw_results",
              left_join: c in "chapters",
              on: c.series_id == r.series_id and c.global_number == r.chapter_number,
              where:
                r.artifact_type == "chapter_content" and not is_nil(r.chapter_number) and
                  is_nil(c.id) and r.series_id == ^series.id,
              select: count(r.id)
            )
          ) || 0

        missing_chapter_count = compute_missing_chapter_count(series)
        source_urls = list_source_urls(slug)

        build_series_info(series, count, source_urls, 0, [], reparse_count, missing_chapter_count)
    end
  end

  @doc """
  List all chapters for a series.

  For flat series, chapters are sorted by global_number ascending and each map
  contains `%{id, number: global_number, title, volume_number: nil}`.

  For volumed series, chapters are sorted by (volume.number, chapter.volume_number)
  ascending and each map contains `%{id, number: chapter_within_volume, title,
  volume_number: volume_number}`.

  Returns an empty list if the series does not exist.
  """
  @spec list_chapters(String.t()) :: [chapter_summary()]
  def list_chapters(series_slug) do
    case Repo.get_by(Series, slug: series_slug) do
      nil ->
        []

      %Series{format: "flat"} = series ->
        Repo.all(
          from(c in Chapter,
            where: c.series_id == ^series.id,
            order_by: [asc: c.global_number],
            select: %{id: c.id, number: c.global_number, title: c.title, volume_number: nil}
          )
        )

      series ->
        Repo.all(
          from(c in Chapter,
            join: v in assoc(c, :volume),
            where: c.series_id == ^series.id,
            order_by: [asc: v.number, asc: c.volume_number],
            select: %{id: c.id, number: c.volume_number, title: c.title, volume_number: v.number}
          )
        )
    end
  end

  @doc """
  List chapters for a series, interleaving gap placeholders for missing numbers.

  For flat series: returns real chapter maps and `%{missing: true, number: N}` placeholders
  for every integer in `[min_global_number, max_global_number]` with no stored chapter,
  sorted by number ascending.

  For volumed series or unknown series: delegates to `list_chapters/1` (no placeholders).
  """
  @spec list_chapters_with_gaps(String.t()) :: [
          chapter_summary() | %{missing: true, number: pos_integer()}
        ]
  def list_chapters_with_gaps(series_slug) do
    case Repo.get_by(Series, slug: series_slug) do
      nil ->
        []

      %Series{format: "flat"} = series ->
        interleave_gap_placeholders(series)

      series ->
        list_chapters(series.slug)
    end
  end

  @doc """
  Get the content of a single chapter by series slug and global number (flat series).

  Returns `nil` if the series or chapter does not exist.
  """
  @spec get_chapter(String.t(), pos_integer()) :: chapter() | nil
  def get_chapter(series_slug, number) when is_integer(number) and number > 0 do
    Repo.one(
      from(c in Chapter,
        join: s in Series,
        on: c.series_id == s.id,
        where: s.slug == ^series_slug and c.global_number == ^number,
        select: %{
          id: c.id,
          number: c.global_number,
          title: c.title,
          html: c.content_html,
          volume_number: nil
        }
      )
    )
  end

  def get_chapter(_series_slug, _number), do: nil

  @doc """
  Get the content of a single chapter by series slug, volume number, and
  chapter-within-volume number (volumed series).

  Returns `nil` if the series, volume, or chapter does not exist.
  """
  @spec get_chapter(String.t(), pos_integer(), pos_integer()) :: chapter() | nil
  def get_chapter(series_slug, vol_number, chapter_number)
      when is_integer(vol_number) and vol_number > 0 and
             is_integer(chapter_number) and chapter_number > 0 do
    Repo.one(
      from(c in Chapter,
        join: s in Series,
        on: c.series_id == s.id,
        join: v in Volume,
        on: c.volume_id == v.id and v.series_id == s.id,
        where:
          s.slug == ^series_slug and
            v.number == ^vol_number and
            c.volume_number == ^chapter_number,
        select: %{
          id: c.id,
          number: c.volume_number,
          title: c.title,
          html: c.content_html,
          volume_number: v.number
        }
      )
    )
  end

  def get_chapter(_series_slug, _vol_number, _chapter_number), do: nil

  @doc """
  Returns the chapter immediately before the given chapter in DB ordering.

  For flat series, ordering is by global_number ASC.
  For volumed series, ordering is by (volume.number ASC, chapter.volume_number ASC).

  Returns `nil` if the given chapter is the first in the series, or if the
  series or chapter does not exist.
  """
  @spec get_prev_chapter(String.t(), pos_integer()) :: chapter() | nil
  def get_prev_chapter(series_slug, chapter_id) do
    adjacent_chapter(series_slug, chapter_id, :prev)
  end

  @doc """
  Returns the chapter immediately after the given chapter in DB ordering.

  For flat series, ordering is by global_number ASC.
  For volumed series, ordering is by (volume.number ASC, chapter.volume_number ASC).

  Returns `nil` if the given chapter is the last in the series, or if the
  series or chapter does not exist.
  """
  @spec get_next_chapter(String.t(), pos_integer()) :: chapter() | nil
  def get_next_chapter(series_slug, chapter_id) do
    adjacent_chapter(series_slug, chapter_id, :next)
  end

  @doc """
  List all volumes for a series, ordered by number ascending.
  """
  @spec list_volumes(integer()) :: [Volume.t()]
  def list_volumes(series_id) do
    Repo.all(from(v in Volume, where: v.series_id == ^series_id, order_by: [asc: v.number]))
  end

  @doc """
  Delete a volume by ID.

  Returns `{:ok, volume}` on success, `{:error, :not_found}` if the ID does not exist.
  """
  @spec delete_volume(integer()) :: {:ok, Volume.t()} | {:error, :not_found}
  def delete_volume(volume_id) do
    case Repo.get(Volume, volume_id) do
      nil -> {:error, :not_found}
      volume -> Repo.delete(volume)
    end
  end

  @doc """
  Create a new series.

  Returns `{:ok, series}` on success or `{:error, changeset}` on failure.
  """
  @spec create_series(map()) :: {:ok, Series.t()} | {:error, Ecto.Changeset.t()}
  def create_series(attrs) do
    %Series{}
    |> Series.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Return the highest global_number among chapters for the given series slug.

  Returns `0` if the series does not exist or has no chapters.
  Used by `ScrapperLive` to build the `--last N` argument before scraping.
  """
  @spec last_chapter_number(String.t()) :: non_neg_integer()
  def last_chapter_number(series_slug) do
    case Repo.get_by(Series, slug: series_slug) do
      nil ->
        0

      series ->
        Repo.aggregate(from(c in Chapter, where: c.series_id == ^series.id), :max, :global_number) ||
          0
    end
  end

  @doc """
  Persist a source URL for the series identified by `slug`.

  Upserts on `(series_id, url)`: inserts a new row if the URL is new for this
  series, or updates `last_used_at` if it already exists.

  Returns `{:ok, source}` on success, `{:error, :not_found}` if the series
  slug does not exist, or `{:error, changeset}` on other failures.
  """
  @spec add_source_url(String.t(), String.t()) ::
          {:ok, SeriesSource.t()} | {:error, :not_found | Ecto.Changeset.t()}
  def add_source_url(slug, url) do
    case Repo.get_by(Series, slug: slug) do
      nil ->
        {:error, :not_found}

      series ->
        now = DateTime.utc_now() |> DateTime.truncate(:second)

        Repo.insert(
          %SeriesSource{series_id: series.id, url: url, last_used_at: now},
          on_conflict: [set: [last_used_at: now]],
          conflict_target: [:series_id, :url],
          returning: true
        )
    end
  end

  @doc """
  Return all source URLs for the series identified by `slug`, sorted by
  `last_used_at` descending (most recently used first).

  Returns `[]` if the series has no source URLs or does not exist.
  """
  @spec list_source_urls(String.t()) :: [%{url: String.t(), last_used_at: DateTime.t() | nil}]
  def list_source_urls(slug) do
    case Repo.get_by(Series, slug: slug) do
      nil ->
        []

      series ->
        Repo.all(
          from(ss in SeriesSource,
            where: ss.series_id == ^series.id,
            order_by: [desc_nulls_last: ss.last_used_at],
            select: %{url: ss.url, last_used_at: ss.last_used_at}
          )
        )
    end
  end

  @doc """
  Insert or update a series by slug, setting only scrapper-owned fields on conflict.

  On insert: creates the series with `format = "flat"` and `source = "scraped"`.
  On conflict: updates `title`, `synopsis`, and `updated_at` only. Fields like
  `format` and `pdf_processor` are preserved.

  Returns `{:ok, series}` or `{:error, changeset}`.
  """
  @spec upsert_series(map()) :: {:ok, Series.t()} | {:error, Ecto.Changeset.t()}
  def upsert_series(attrs) do
    slug = to_string(attrs[:slug] || attrs["slug"])
    title = attrs[:title] || attrs["title"]
    synopsis = Map.get(attrs, :synopsis, Map.get(attrs, "synopsis"))
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    changeset =
      Series.changeset(%Series{}, %{
        slug: slug,
        title: title,
        synopsis: synopsis,
        format: "flat",
        source: "scraped"
      })

    case Repo.insert(changeset,
           on_conflict: [set: [title: title, synopsis: synopsis, updated_at: now]],
           conflict_target: :slug
         ) do
      {:ok, _} -> {:ok, Repo.get_by!(Series, slug: slug)}
      {:error, _} = err -> err
    end
  end

  @doc """
  Insert or update a scraped chapter by `(series_id, global_number)`.

  Renders `content_html` from `content` via Earmark. Sets `source = "scraped"`
  and `volume_id = nil`. On conflict, updates title, content, content_html,
  word_count, and updated_at.

  `attrs` must include: `number` (global_number), `title`, `content`, `word_count`.

  Returns `{:ok, chapter}` or `{:error, changeset}`.
  """
  @spec upsert_scraped_chapter(Series.t(), map()) ::
          {:ok, Chapter.t()} | {:error, Ecto.Changeset.t()}
  def upsert_scraped_chapter(%Series{} = series, attrs) do
    number = attrs[:number] || attrs["number"]
    title = attrs[:title] || attrs["title"]
    content = attrs[:content] || attrs["content"]
    word_count = attrs[:word_count] || attrs["word_count"] || 0
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    content_html =
      case Earmark.as_html(content) do
        {:ok, html, _} ->
          html

        {:error, html, errors} ->
          Logger.warning("Earmark errors in scraped chapter: #{inspect(errors)}")
          html
      end

    insert_attrs = %{
      "series_id" => series.id,
      "global_number" => number,
      "title" => title,
      "content" => content,
      "content_html" => content_html,
      "word_count" => word_count,
      "source" => "scraped",
      "volume_id" => nil
    }

    changeset = Chapter.changeset(%Chapter{}, insert_attrs)

    Repo.insert(changeset,
      on_conflict: [
        set: [
          title: title,
          content: content,
          content_html: content_html,
          word_count: word_count,
          updated_at: now
        ]
      ],
      conflict_target: [:series_id, :global_number]
    )
  end

  @doc """
  Create a volume for a volumed series.

  Returns `{:error, :flat_series}` if the series is not volumed.
  Returns `{:ok, volume}` on success or `{:error, changeset}` on failure.
  """
  @spec create_volume(Series.t(), map()) ::
          {:ok, Volume.t()} | {:error, Ecto.Changeset.t()} | {:error, :flat_series}
  def create_volume(%Series{format: "flat"}, _attrs), do: {:error, :flat_series}

  def create_volume(%Series{} = series, attrs) do
    string_attrs = stringify_keys(attrs)

    %Volume{}
    |> Volume.changeset(Map.put(string_attrs, "series_id", series.id))
    |> Repo.insert()
  end

  @doc """
  Create a chapter for a series, optionally in a volume.

  For flat series (volume is `nil`), `global_number` is required.
  For volumed series (volume provided), `global_number` is optional.

  Returns `{:ok, chapter}` on success or `{:error, changeset}` on failure.
  """
  @spec create_chapter(Series.t(), Volume.t() | nil, map()) ::
          {:ok, Chapter.t()} | {:error, Ecto.Changeset.t()}
  def create_chapter(%Series{} = series, volume, attrs) do
    volume_id = if volume, do: volume.id, else: nil
    string_attrs = stringify_keys(attrs)

    string_attrs
    |> Map.put("series_id", series.id)
    |> Map.put("volume_id", volume_id)
    |> then(&Chapter.changeset(%Chapter{}, &1))
    |> maybe_require_global_number(volume)
    |> Repo.insert()
  end

  @doc """
  Update an existing chapter's content fields.

  Updates title, content, content_html, word_count, and source while preserving
  the chapter ID and all other fields (series_id, volume_id, global_number, etc.).

  Returns `{:ok, chapter}` on success or `{:error, changeset}` on failure.
  """
  @spec update_chapter(Chapter.t(), map()) :: {:ok, Chapter.t()} | {:error, Ecto.Changeset.t()}
  def update_chapter(%Chapter{} = chapter, attrs) do
    chapter
    |> Chapter.changeset(stringify_keys(attrs))
    |> Repo.update()
  end

  @doc """
  Delete a single chapter by ID.

  Returns `{:ok, chapter}` on success. Raises `Ecto.NoResultsError` if the ID
  does not exist. Reading progress rows are removed automatically via the
  existing `ON DELETE CASCADE` constraint on `read_chapters.chapter_id`.
  """
  @spec delete_chapter(pos_integer()) :: {:ok, Chapter.t()}
  def delete_chapter(id) do
    chapter = Repo.get!(Chapter, id)
    Repo.delete(chapter)
  end

  @doc """
  Delete a series directory and all its contents from the filesystem.
  Also deletes the series record from the database (cascades to volumes and chapters).

  Returns `:ok` on success, `{:error, reason}` on failure.
  """
  @spec delete_series(String.t()) :: :ok | {:error, term()}
  def delete_series(slug) do
    case Repo.get_by(Series, slug: slug) do
      nil -> :ok
      series -> Repo.delete!(series)
    end

    dir = Path.join(@chapters_dir, slug)

    case File.rm_rf(dir) do
      {:ok, _} -> :ok
      {:error, reason, _path} -> {:error, reason}
    end
  end

  @doc """
  Write title/synopsis overrides to meta.json for the given series.

  - An empty or blank string clears the override key (scraped value takes effect again).
  - `nil` leaves the existing key untouched.
  - If meta.json does not yet exist, a new file is written containing only the given overrides.
  """
  @spec update_series_overrides(String.t(), String.t() | nil, String.t() | nil) ::
          :ok | {:error, term()}
  def update_series_overrides(slug, title_override, synopsis_override) do
    path = Path.join([@chapters_dir, slug, "meta.json"])
    current = read_meta(slug)

    updated =
      current
      |> maybe_put("title_override", title_override)
      |> maybe_put("synopsis_override", synopsis_override)

    with {:ok, json} <- Jason.encode(updated, pretty: true),
         :ok <- File.mkdir_p(Path.dirname(path)) do
      File.write(path, json)
    end
  end

  @doc """
  Read the raw meta.json map for a series.

  Returns `%{}` if the file does not exist or cannot be parsed.
  Useful for distinguishing scraped values from overrides when pre-filling forms.
  """
  @spec read_meta(String.t()) :: map()
  def read_meta(slug) do
    path = Path.join([@chapters_dir, slug, "meta.json"])

    with {:ok, content} <- File.read(path),
         {:ok, map} <- Jason.decode(content) do
      map
    else
      _ -> %{}
    end
  end

  # ── Private helpers ───────────────────────────────────────────────────────

  @spec build_series_info(
          Series.t(),
          non_neg_integer(),
          [%{url: String.t(), last_used_at: DateTime.t() | nil}],
          non_neg_integer(),
          [%{id: pos_integer(), name: String.t(), slug: String.t()}],
          non_neg_integer(),
          non_neg_integer()
        ) :: series_info()
  defp build_series_info(
         %Series{} = series,
         chapter_count,
         source_urls,
         missing_raw_count,
         genres,
         reparse_count,
         missing_chapter_count
       ) do
    meta = read_meta(series.slug)
    cover = find_cover_filename(series.slug)
    last_chapter = meta["last_chapter"] || max_global_number(series.id)

    %{
      id: series.id,
      slug: series.slug,
      title: series.title,
      format: series.format,
      chapter_count: chapter_count,
      synopsis: series.synopsis,
      title_override: meta["title_override"],
      synopsis_override: meta["synopsis_override"],
      cover_filename: cover,
      cover_hue: slug_hue(series.slug),
      last_scraped_at: meta["last_scraped_at"],
      last_chapter: last_chapter,
      source_urls: source_urls,
      missing_raw_count: missing_raw_count,
      missing_chapter_count: missing_chapter_count,
      reparse_count: reparse_count,
      genres: genres
    }
  end

  @spec load_genres_by_series() :: %{
          integer() => [%{id: integer(), name: String.t(), slug: String.t()}]
        }
  defp load_genres_by_series do
    Repo.all(
      from(sg in "series_genres",
        join: g in "genres",
        on: sg.genre_id == g.id,
        select: %{series_id: sg.series_id, id: g.id, name: g.name, slug: g.slug}
      )
    )
    |> Enum.group_by(& &1.series_id, &Map.take(&1, [:id, :name, :slug]))
  end

  @spec count_reparse_by_series() :: %{integer() => non_neg_integer()}
  defp count_reparse_by_series do
    Repo.all(
      from(r in "scrape_raw_results",
        left_join: c in "chapters",
        on: c.series_id == r.series_id and c.global_number == r.chapter_number,
        where:
          r.artifact_type == "chapter_content" and not is_nil(r.chapter_number) and is_nil(c.id),
        group_by: r.series_id,
        select: {r.series_id, count(r.id)}
      )
    )
    |> Map.new()
  end

  @spec compute_missing_chapter_count(Series.t()) :: non_neg_integer()
  defp compute_missing_chapter_count(%Series{format: "flat", id: series_id}) do
    case Repo.one(
           from(c in Chapter,
             where: c.series_id == ^series_id,
             select: {min(c.global_number), max(c.global_number), count(c.id)}
           )
         ) do
      {min_n, max_n, cnt} when not is_nil(min_n) -> max(0, max_n - min_n + 1 - cnt)
      _ -> 0
    end
  end

  defp compute_missing_chapter_count(_series), do: 0

  @spec interleave_gap_placeholders(Series.t()) :: [
          chapter_summary() | %{missing: true, number: pos_integer()}
        ]
  defp interleave_gap_placeholders(%Series{id: series_id}) do
    real_chapters =
      Repo.all(
        from(c in Chapter,
          where: c.series_id == ^series_id,
          order_by: [asc: c.global_number],
          select: %{id: c.id, number: c.global_number, title: c.title, volume_number: nil}
        )
      )

    case real_chapters do
      [] ->
        []

      chapters ->
        present = MapSet.new(chapters, & &1.number)
        min_n = List.first(chapters).number
        max_n = List.last(chapters).number

        placeholders =
          for n <- min_n..max_n, not MapSet.member?(present, n), do: %{missing: true, number: n}

        (chapters ++ placeholders) |> Enum.sort_by(& &1.number)
    end
  end

  @spec count_missing_chapters_by_series() :: %{integer() => non_neg_integer()}
  defp count_missing_chapters_by_series do
    Repo.all(
      from(c in Chapter,
        join: s in Series,
        on: c.series_id == s.id,
        where: s.format == "flat",
        group_by: c.series_id,
        select: {c.series_id, min(c.global_number), max(c.global_number), count(c.id)}
      )
    )
    |> Map.new(fn {series_id, min_n, max_n, cnt} ->
      {series_id, max(0, max_n - min_n + 1 - cnt)}
    end)
  end

  @spec count_missing_raw_by_series() :: %{integer() => non_neg_integer()}
  defp count_missing_raw_by_series do
    total_by_series =
      Repo.all(from(c in Chapter, group_by: c.series_id, select: {c.series_id, count(c.id)}))
      |> Map.new()

    with_raw_by_series =
      Repo.all(
        from(r in "scrape_raw_results",
          where: r.artifact_type == "chapter_content" and not is_nil(r.chapter_number),
          group_by: r.series_id,
          select: {r.series_id, count(r.id)}
        )
      )
      |> Map.new()

    Map.new(total_by_series, fn {series_id, total} ->
      with_raw = Map.get(with_raw_by_series, series_id, 0)
      {series_id, max(0, total - with_raw)}
    end)
  end

  @spec max_global_number(integer()) :: non_neg_integer() | nil
  defp max_global_number(series_id) do
    Repo.aggregate(from(c in Chapter, where: c.series_id == ^series_id), :max, :global_number)
  end

  @spec maybe_put(map(), String.t(), String.t() | nil) :: map()
  defp maybe_put(map, _key, nil), do: map

  defp maybe_put(map, key, value) when is_binary(value) do
    if String.trim(value) == "",
      do: Map.delete(map, key),
      else: Map.put(map, key, String.trim(value))
  end

  @spec find_cover_filename(String.t()) :: String.t() | nil
  defp find_cover_filename(slug) do
    Enum.find_value(["cover.jpg", "cover.png", "cover.webp"], fn filename ->
      if File.exists?(Path.join([@chapters_dir, slug, filename])), do: filename
    end)
  end

  @spec slug_hue(String.t()) :: non_neg_integer()
  defp slug_hue(slug), do: :erlang.phash2(slug, 360)

  @spec maybe_require_global_number(Ecto.Changeset.t(), Volume.t() | nil) :: Ecto.Changeset.t()
  defp maybe_require_global_number(changeset, nil) do
    import Ecto.Changeset, only: [validate_required: 2]
    validate_required(changeset, [:global_number])
  end

  defp maybe_require_global_number(changeset, _volume), do: changeset

  @spec stringify_keys(map()) :: map()
  defp stringify_keys(attrs), do: Map.new(attrs, fn {k, v} -> {to_string(k), v} end)

  @spec adjacent_chapter(String.t(), pos_integer(), :prev | :next) :: chapter() | nil
  defp adjacent_chapter(series_slug, chapter_id, direction) do
    with %Series{} = series <- Repo.get_by(Series, slug: series_slug),
         %Chapter{} = current <- Repo.get(Chapter, chapter_id) do
      case series.format do
        "flat" -> adjacent_flat(series, current, direction)
        _ -> adjacent_volumed(series, current, direction)
      end
    else
      _ -> nil
    end
  end

  @spec adjacent_flat(Series.t(), Chapter.t(), :prev | :next) :: chapter() | nil
  defp adjacent_flat(series, current, :prev) do
    Repo.one(
      from(c in Chapter,
        where: c.series_id == ^series.id and c.global_number < ^current.global_number,
        order_by: [desc: c.global_number],
        select: %{
          id: c.id,
          number: c.global_number,
          title: c.title,
          html: c.content_html,
          volume_number: nil
        },
        limit: 1
      )
    )
  end

  defp adjacent_flat(series, current, :next) do
    Repo.one(
      from(c in Chapter,
        where: c.series_id == ^series.id and c.global_number > ^current.global_number,
        order_by: [asc: c.global_number],
        select: %{
          id: c.id,
          number: c.global_number,
          title: c.title,
          html: c.content_html,
          volume_number: nil
        },
        limit: 1
      )
    )
  end

  @spec adjacent_volumed(Series.t(), Chapter.t(), :prev | :next) :: chapter() | nil
  defp adjacent_volumed(series, current, direction) do
    # Load the current chapter's volume to get the volume number for ordering
    current_vol = Repo.get(Volume, current.volume_id)

    if is_nil(current_vol),
      do: nil,
      else: do_adjacent_volumed(series, current, current_vol, direction)
  end

  @spec do_adjacent_volumed(Series.t(), Chapter.t(), Volume.t(), :prev | :next) ::
          chapter() | nil
  defp do_adjacent_volumed(series, current, _current_vol, direction) do
    # Find all chapters in the series with their volumes, then find the adjacent one
    ordered =
      Repo.all(
        from(c in Chapter,
          join: v in Volume,
          on: c.volume_id == v.id,
          where: c.series_id == ^series.id,
          order_by: [asc: v.number, asc: c.volume_number],
          select: %{
            id: c.id,
            number: c.volume_number,
            title: c.title,
            html: c.content_html,
            volume_number: v.number
          }
        )
      )

    current_index = Enum.find_index(ordered, &(&1.id == current.id))

    if is_nil(current_index) do
      nil
    else
      target_index =
        case direction do
          :prev -> current_index - 1
          :next -> current_index + 1
        end

      if target_index >= 0 and target_index < length(ordered),
        do: Enum.at(ordered, target_index),
        else: nil
    end
  end
end
