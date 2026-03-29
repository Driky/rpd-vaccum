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
          ...
  """

  @chapters_dir Application.compile_env(:rpd_reader, :chapters_dir)

  # ── Types ────────────────────────────────────────────────────────────────

  @type series_info :: %{
          slug: String.t(),
          title: String.t(),
          chapter_count: non_neg_integer()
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

  Returns a list of series sorted alphabetically by slug.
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
        |> Enum.map(fn slug ->
          dir = Path.join(@chapters_dir, slug)
          count = dir |> File.ls!() |> Enum.count(&String.ends_with?(&1, ".md"))

          %{
            slug: slug,
            title: humanize(slug),
            chapter_count: count
          }
        end)

      {:error, _} ->
        []
    end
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
