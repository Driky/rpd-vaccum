defmodule RpdReader.Catalog do
  @moduledoc """
  Reads series and chapter data from the chapters filesystem.

  All data is read on demand from disk — no caching or database.
  The chapters directory is configured via `Application.get_env(:rpd_reader, :chapters_dir)`.

  Directory structure expected:
      chapters/
        {series-slug}/
          chapter-0001.md
          chapter-0002.md
          meta.json          (optional, written by the scrapper)
          cover.jpg          (optional, written by the scrapper)
  """

  @chapters_dir Application.compile_env(:rpd_reader, :chapters_dir)

  # ── Types ────────────────────────────────────────────────────────────────

  @type series_info :: %{
          slug: String.t(),
          title: String.t(),
          chapter_count: non_neg_integer(),
          synopsis: String.t() | nil,
          cover_filename: String.t() | nil,
          cover_hue: non_neg_integer(),
          last_scraped_at: String.t() | nil,
          last_chapter: non_neg_integer() | nil
        }

  @type chapter_summary :: %{
          number: pos_integer(),
          title: String.t()
        }

  @type chapter :: %{
          number: pos_integer(),
          title: String.t(),
          html: String.t()
        }

  # ── Public API ───────────────────────────────────────────────────────────

  @doc """
  List all available series from the chapters directory.

  Returns a list of series sorted alphabetically by slug, each enriched with
  metadata from meta.json (if present): title, synopsis, cover_filename,
  last_scraped_at, last_chapter.
  """
  @spec list_series() :: [series_info()]
  def list_series do
    case File.ls(@chapters_dir) do
      {:ok, entries} ->
        entries
        |> Enum.filter(fn entry ->
          File.dir?(Path.join(@chapters_dir, entry))
        end)
        |> Enum.sort()
        |> Enum.map(&build_series_info/1)

      {:error, _} ->
        []
    end
  end

  @doc """
  Return enriched metadata for a single series.

  Returns a series_info map for the given slug, reading meta.json if present.
  Used by the series detail page.
  """
  @spec get_series_meta(String.t()) :: series_info()
  def get_series_meta(slug) do
    build_series_info(slug)
  end

  @doc """
  List all chapters for a series, sorted by chapter number.

  Returns an empty list if the series does not exist.
  """
  @spec list_chapters(String.t()) :: [chapter_summary()]
  def list_chapters(series_slug) do
    dir = Path.join(@chapters_dir, series_slug)

    case File.ls(dir) do
      {:ok, files} ->
        files
        |> Enum.filter(&String.ends_with?(&1, ".md"))
        |> Enum.sort()
        |> Enum.map(fn filename ->
          number = parse_chapter_number(filename)
          path = Path.join(dir, filename)
          title = read_title(path) || "Chapter #{number}"
          %{number: number, title: title}
        end)
        |> Enum.filter(fn %{number: n} -> n > 0 end)

      {:error, _} ->
        []
    end
  end

  @doc """
  Get the content of a single chapter, parsed to HTML.

  Returns `nil` if the series or chapter does not exist (e.g. paywalled chapters).
  """
  @spec get_chapter(String.t(), pos_integer()) :: chapter() | nil
  def get_chapter(series_slug, number) when is_integer(number) and number > 0 do
    filename = "chapter-#{String.pad_leading(Integer.to_string(number), 4, "0")}.md"
    path = Path.join([@chapters_dir, series_slug, filename])

    case File.read(path) do
      {:ok, content} ->
        title = read_title_from_content(content) || "Chapter #{number}"
        html = markdown_to_html(content)
        %{number: number, title: title, html: html}

      {:error, _} ->
        nil
    end
  end

  def get_chapter(_series_slug, _number), do: nil

  # ── Private helpers ───────────────────────────────────────────────────────

  @doc """
  Delete a series directory and all its contents from the filesystem.

  Returns `:ok` on success, `{:error, reason}` on failure.
  """
  @spec delete_series(String.t()) :: :ok | {:error, term()}
  def delete_series(slug) do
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

  @spec build_series_info(String.t()) :: series_info()
  defp build_series_info(slug) do
    dir = Path.join(@chapters_dir, slug)
    count = dir |> File.ls!() |> Enum.count(&String.ends_with?(&1, ".md"))
    meta = read_meta(slug)
    cover = find_cover_filename(slug)

    %{
      slug: slug,
      title: meta["title_override"] || meta["title"] || humanize(slug),
      chapter_count: count,
      synopsis: meta["synopsis_override"] || meta["synopsis"],
      cover_filename: cover,
      cover_hue: slug_hue(slug),
      last_scraped_at: meta["last_scraped_at"],
      last_chapter: meta["last_chapter"]
    }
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

  @spec humanize(String.t()) :: String.t()
  defp humanize(slug) do
    slug |> String.split("-") |> Enum.map_join(" ", &String.capitalize/1)
  end

  @spec parse_chapter_number(String.t()) :: non_neg_integer()
  defp parse_chapter_number(filename) do
    # Expects "chapter-0042.md" format
    case Regex.run(~r/chapter-(\d+)\.md/, filename) do
      [_, num_str] -> String.to_integer(num_str)
      _ -> 0
    end
  end

  @spec read_title(Path.t()) :: String.t() | nil
  defp read_title(path) do
    case File.open(path, [:read]) do
      {:ok, io} ->
        title = IO.read(io, :line) |> parse_h1_line()
        File.close(io)
        title

      {:error, _} ->
        nil
    end
  end

  @spec read_title_from_content(String.t()) :: String.t() | nil
  defp read_title_from_content(content) do
    content
    |> String.split("\n", parts: 2)
    |> List.first("")
    |> parse_h1_line()
  end

  @spec parse_h1_line(String.t() | :eof) :: String.t() | nil
  defp parse_h1_line(:eof), do: nil

  defp parse_h1_line(line) do
    case Regex.run(~r/^#\s+(.+)$/, String.trim(line)) do
      [_, title] -> String.trim(title)
      _ -> nil
    end
  end

  @spec markdown_to_html(String.t()) :: String.t()
  defp markdown_to_html(markdown) do
    case Earmark.as_html(markdown) do
      {:ok, html, _warnings} -> html
      {:error, html, _errors} -> html
    end
  end
end
