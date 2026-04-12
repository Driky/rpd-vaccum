defmodule RpdReader.Scrapper.Adapters.Madara do
  @moduledoc """
  Site adapter for Madara-theme webnovel sites (e.g. webnoveltranslations.com).

  Madara sites serve series metadata as HTML with CSS class-based selectors.
  Chapter lists are fetched via AJAX POST. Direct `Req` with a Chrome User-Agent
  header is sufficient (verified by spike: 2026-04-12).
  """

  @behaviour RpdReader.Scrapper.SiteAdapter

  alias RpdReader.Scrapper.HttpClient

  @impl true
  @doc "Returns `:madara_fetch` — the Oban queue for direct HTTP requests."
  @spec fetch_queue() :: atom()
  def fetch_queue, do: :madara_fetch

  # ── Fetch callbacks ────────────────────────────────────────────────────────

  @impl true
  @spec fetch_series_meta(String.t()) :: {:ok, binary()} | {:error, term()}
  def fetch_series_meta(url), do: HttpClient.get(:direct, url)

  @impl true
  @doc """
  Fetch the chapter list via AJAX POST.

  Madara sites load chapters asynchronously. The endpoint is
  `{series_url}ajax/chapters/?t=N` where N is the page number.
  Fetches pages until the response is empty.
  """
  @spec fetch_chapter_list(String.t()) :: {:ok, binary()} | {:error, term()}
  def fetch_chapter_list(series_url) do
    ajax_url = String.trim_trailing(series_url, "/") <> "/ajax/chapters/"
    fetch_all_pages(ajax_url, 1, [])
  end

  @impl true
  @spec fetch_chapter_content(String.t()) :: {:ok, binary()} | {:error, term()}
  def fetch_chapter_content(chapter_url), do: HttpClient.get(:direct, chapter_url)

  @impl true
  @spec fetch_cover(String.t()) :: {:ok, binary(), String.t()} | {:error, term()}
  def fetch_cover(cover_url) do
    case HttpClient.get(:direct, cover_url) do
      {:ok, body} ->
        ext = cover_url |> URI.parse() |> Map.get(:path, "cover.jpg") |> Path.extname()
        ext = if ext == "", do: ".jpg", else: ext
        {:ok, body, String.trim_leading(ext, ".")}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # ── Parse callbacks ────────────────────────────────────────────────────────

  @impl true
  @doc """
  Parse series metadata from a Madara series page HTML.

  Extracts:
  - Title from `.post-title h1`
  - Synopsis from `.summary__content`
  - Cover URL from `.summary_image img`
  - Genres from `.genres-content a` elements
  """
  @spec parse_series_meta(binary()) ::
          {:ok,
           %{
             title: String.t(),
             synopsis: String.t(),
             cover_url: String.t() | nil,
             genres: [String.t()]
           }}
          | {:error, term()}
  def parse_series_meta(html) do
    with {:ok, document} <- Floki.parse_document(html) do
      title =
        document
        |> Floki.find(".post-title h1")
        |> Floki.text()
        |> String.trim()

      synopsis =
        document
        |> Floki.find(".summary__content")
        |> Floki.text()
        |> String.trim()

      cover_url =
        document
        |> Floki.find(".summary_image img")
        |> Floki.attribute("src")
        |> List.first()

      genres =
        document
        |> Floki.find(".genres-content a")
        |> Enum.map(&Floki.text/1)
        |> Enum.map(&String.trim/1)
        |> Enum.reject(&(&1 == ""))

      {:ok, %{title: title, synopsis: synopsis, cover_url: cover_url, genres: genres}}
    end
  end

  @impl true
  @doc """
  Parse chapter list from Madara AJAX HTML response.

  Extracts chapter URLs and numbers. Chapter numbers are parsed from the URL
  path segment containing `chapter-N`, handling:
  - Bare `/chapter-N/` → N
  - Slug `/chapter-N-title/` → N
  - Version-suffix `/chapter-Nv2/` → N

  Returns chapters sorted ascending by chapter_number.
  """
  @spec parse_chapter_list(binary()) ::
          {:ok,
           [
             %{
               chapter_number: integer(),
               title: String.t(),
               url: String.t(),
               access_type: String.t()
             }
           ]}
          | {:error, term()}
  def parse_chapter_list(html) do
    with {:ok, document} <- Floki.parse_document(html) do
      chapters =
        document
        |> Floki.find("li.wp-manga-chapter a")
        |> Enum.flat_map(&parse_chapter_node/1)
        |> Enum.sort_by(& &1.chapter_number)

      {:ok, chapters}
    end
  end

  @spec parse_chapter_node(Floki.html_tree()) ::
          [
            %{
              chapter_number: integer(),
              title: String.t(),
              url: String.t(),
              access_type: String.t()
            }
          ]
  defp parse_chapter_node(node) do
    url = node |> Floki.attribute("href") |> List.first()
    title = node |> Floki.text() |> String.trim()

    case extract_chapter_number(url) do
      {:ok, number} -> [%{chapter_number: number, title: title, url: url, access_type: "FREE"}]
      :error -> []
    end
  end

  @impl true
  @doc """
  Parse chapter content from a Madara chapter page HTML.

  Converts HTML paragraphs to markdown:
  - `<em>text</em>` → `*text*`
  - `<strong>text</strong>` → `**text**`
  - Angle brackets (`<`, `>`) in text are escaped to `&lt;` and `&gt;`
  - Paragraphs joined with `\\n\\n`
  - Empty/whitespace-only paragraphs omitted
  """
  @spec parse_chapter_content(binary()) :: {:ok, String.t()} | {:error, term()}
  def parse_chapter_content(html) do
    with {:ok, document} <- Floki.parse_document(html) do
      paragraphs =
        document
        |> Floki.find(".reading-content p")
        |> Enum.map(&paragraph_to_markdown/1)
        |> Enum.reject(fn p -> String.trim(p) == "" end)

      {:ok, Enum.join(paragraphs, "\n\n")}
    end
  end

  # ── Private helpers ────────────────────────────────────────────────────────

  @spec fetch_all_pages(String.t(), pos_integer(), [binary()]) ::
          {:ok, binary()} | {:error, term()}
  defp fetch_all_pages(ajax_url, page, acc) do
    url = "#{ajax_url}?t=#{page}"

    case HttpClient.get(:direct, url) do
      {:ok, body} when byte_size(body) < 10 ->
        # Empty or near-empty response means no more pages
        {:ok, Enum.join(Enum.reverse(acc))}

      {:ok, body} ->
        fetch_all_pages(ajax_url, page + 1, [body | acc])

      {:error, reason} ->
        {:error, reason}
    end
  end

  @spec extract_chapter_number(String.t() | nil) :: {:ok, integer()} | :error
  defp extract_chapter_number(nil), do: :error

  defp extract_chapter_number(url) do
    # Extract the chapter-N segment from the URL path
    # Handles: /chapter-1/, /chapter-55-title/, /chapter-820v2/
    case Regex.run(~r{/chapter-(\d+)}, url) do
      [_, number_str] -> {:ok, String.to_integer(number_str)}
      _ -> :error
    end
  end

  @spec paragraph_to_markdown(Floki.html_tree()) :: String.t()
  defp paragraph_to_markdown({"p", _attrs, children}) do
    Enum.map_join(children, &node_to_markdown/1)
  end

  defp paragraph_to_markdown(other), do: Floki.text(other) |> escape_angle_brackets()

  @spec node_to_markdown(Floki.html_tree() | binary()) :: String.t()
  defp node_to_markdown(text) when is_binary(text), do: escape_angle_brackets(text)
  defp node_to_markdown({"em", _attrs, children}), do: "*#{children_text(children)}*"
  defp node_to_markdown({"strong", _attrs, children}), do: "**#{children_text(children)}**"
  defp node_to_markdown(other), do: Floki.text(other) |> escape_angle_brackets()

  @spec children_text([Floki.html_tree()]) :: String.t()
  defp children_text(children) do
    Enum.map_join(children, &node_to_markdown/1)
  end

  @spec escape_angle_brackets(String.t()) :: String.t()
  defp escape_angle_brackets(text) do
    text
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
  end
end
