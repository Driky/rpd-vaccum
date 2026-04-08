defmodule RpdReader.Catalog do
  @moduledoc """
  Context for series, volumes, and chapter data.

  Chapter content is stored in SQLite. Cover images and scrapper metadata
  (`meta.json`) remain on the filesystem.

  Directory structure used for covers and meta:
      chapters/
        {series-slug}/
          meta.json          (written by the scrapper)
          cover.jpg          (optional, written by the scrapper)
  """

  import Ecto.Query, warn: false

  alias RpdReader.Catalog.{Chapter, Series, Volume}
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
          cover_filename: String.t() | nil,
          cover_hue: non_neg_integer(),
          last_scraped_at: String.t() | nil,
          last_chapter: non_neg_integer() | nil
        }

  @type chapter_summary :: %{
          id: pos_integer(),
          number: pos_integer(),
          title: String.t(),
          volume_number: pos_integer() | nil
        }

  @type chapter :: %{
          number: pos_integer(),
          title: String.t(),
          html: String.t()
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

    Repo.all(from(s in Series, order_by: s.slug))
    |> Enum.map(&build_series_info(&1, Map.get(chapter_counts, &1.id, 0)))
  end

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
        build_series_info(series, count)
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
  Get the content of a single chapter by series slug and global number.

  Returns `nil` if the series or chapter does not exist.
  """
  @spec get_chapter(String.t(), pos_integer()) :: chapter() | nil
  def get_chapter(series_slug, number) when is_integer(number) and number > 0 do
    result =
      Repo.one(
        from(c in Chapter,
          join: s in Series,
          on: c.series_id == s.id,
          where: s.slug == ^series_slug and c.global_number == ^number,
          select: %{number: c.global_number, title: c.title, html: c.content_html}
        )
      )

    result
  end

  def get_chapter(_series_slug, _number), do: nil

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

  `volume` may be `nil` for flat series or chapters without a volume assignment.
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
    |> Repo.insert()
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

    with {:ok, json} <- Jason.encode(updated, pretty: true) do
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

  @spec build_series_info(Series.t(), non_neg_integer()) :: series_info()
  defp build_series_info(%Series{} = series, chapter_count) do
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
      cover_filename: cover,
      cover_hue: slug_hue(series.slug),
      last_scraped_at: meta["last_scraped_at"],
      last_chapter: last_chapter
    }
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

  @spec stringify_keys(map()) :: map()
  defp stringify_keys(attrs), do: Map.new(attrs, fn {k, v} -> {to_string(k), v} end)
end
