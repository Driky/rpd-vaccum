defmodule RpdReader.Scrapper.Adapters.Rapid do
  @moduledoc """
  Site adapter for the RAPID webnovel platform.

  RAPID serves series metadata in OG meta tags, chapter lists via a JSON REST API,
  and chapter content as HTML. All fetches use FlareSolverr because the site is
  protected by Cloudflare with JS challenges.
  """

  @behaviour RpdReader.Scrapper.SiteAdapter

  alias RpdReader.Scrapper.HttpClient

  @impl true
  @doc "Returns `:rapid_fetch` — the Oban queue for rate-limited FlareSolverr requests."
  @spec fetch_queue() :: atom()
  def fetch_queue, do: :rapid_fetch

  # ── Fetch callbacks ────────────────────────────────────────────────────────

  @impl true
  @spec fetch_series_meta(String.t()) :: {:ok, binary()} | {:error, term()}
  def fetch_series_meta(url), do: HttpClient.get(:flaresolverr, url)

  @impl true
  @spec fetch_chapter_list(String.t()) :: {:ok, binary()} | {:error, term()}
  def fetch_chapter_list(series_url), do: HttpClient.get(:flaresolverr, series_url)

  @impl true
  @spec fetch_chapter_content(String.t()) :: {:ok, binary()} | {:error, term()}
  def fetch_chapter_content(chapter_url), do: HttpClient.get(:flaresolverr, chapter_url)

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
  Parse series metadata from RAPID series page HTML.

  Extracts title, synopsis, and cover URL from Open Graph meta tags.
  """
  @spec parse_series_meta(binary()) ::
          {:ok, %{title: String.t(), synopsis: String.t(), cover_url: String.t() | nil}}
          | {:error, term()}
  def parse_series_meta(html) do
    with {:ok, document} <- Floki.parse_document(html) do
      title =
        document
        |> Floki.find("meta[property='og:title']")
        |> Floki.attribute("content")
        |> List.first()

      synopsis =
        document
        |> Floki.find("meta[property='og:description']")
        |> Floki.attribute("content")
        |> List.first()

      cover_url =
        document
        |> Floki.find("meta[property='og:image']")
        |> Floki.attribute("content")
        |> List.first()

      {:ok, %{title: title, synopsis: synopsis, cover_url: cover_url}}
    end
  end

  @impl true
  @doc """
  Parse chapter list from RAPID JSON API response or embedded HTML island.

  Accepts either:
  - A raw JSON array (the typical API response)
  - An HTML page containing `<script type="application/json" id="chapters-list-data">`
    with an `allChaptersJson` field (a JSON-encoded string of the chapter array). This
    happens when FlareSolverr returns the series page instead of the API endpoint.

  Returns chapters sorted ascending by chapter_number, with PREMIUM chapters filtered out.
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
  def parse_chapter_list(input) do
    chapters_result =
      case Jason.decode(input) do
        {:ok, chapters} when is_list(chapters) ->
          {:ok, chapters}

        _ ->
          # Input may be HTML — try extracting the JSON island
          extract_chapters_from_html(input)
      end

    with {:ok, chapters} <- chapters_result do
      result =
        chapters
        |> Enum.filter(fn ch -> ch["accessType"] == "FREE" end)
        |> Enum.map(fn ch ->
          %{
            chapter_number: ch["chapterNumber"],
            title: ch["title"],
            url: ch["url"],
            access_type: ch["accessType"]
          }
        end)
        |> Enum.sort_by(& &1.chapter_number)

      {:ok, result}
    end
  end

  @impl true
  @doc """
  Parse chapter content from RAPID chapter HTML.

  Converts HTML paragraphs to markdown:
  - `<em>text</em>` → `*text*`
  - `<strong>text</strong>` → `**text**`
  - Paragraphs are joined with `\\n\\n`
  - Empty/whitespace-only paragraphs are omitted
  """
  @spec parse_chapter_content(binary()) :: {:ok, String.t()} | {:error, term()}
  def parse_chapter_content(html) do
    with {:ok, document} <- Floki.parse_document(html) do
      paragraphs =
        document
        |> Floki.find(".chapter-content p")
        |> Enum.map(&paragraph_to_markdown/1)
        |> Enum.reject(fn p -> String.trim(p) == "" end)

      {:ok, Enum.join(paragraphs, "\n\n")}
    end
  end

  # ── Private helpers ────────────────────────────────────────────────────────

  # Extracts the chapter array from the `<script id="chapters-list-data">` JSON
  # island embedded in RAPID series pages. The island has the shape:
  #   {"allChaptersJson": "<JSON-encoded chapter array>", ...}
  #
  # Note: Floki.text/1 skips <script> content; we destructure the parse tree
  # directly to get the raw text node.
  @spec extract_chapters_from_html(binary()) :: {:ok, list()} | {:error, term()}
  defp extract_chapters_from_html(html) do
    with {:ok, document} <- Floki.parse_document(html),
         [{"script", _attrs, [raw_text | _]} | _] <-
           Floki.find(document, ~s(script[type="application/json"]#chapters-list-data)),
         {:ok, island} <- Jason.decode(raw_text),
         chapters_json when is_binary(chapters_json) <- Map.get(island, "allChaptersJson", "[]"),
         {:ok, chapters} when is_list(chapters) <- Jason.decode(chapters_json) do
      {:ok, chapters}
    else
      [] -> {:error, :no_chapter_list_script}
      other -> {:error, {:unexpected_html_island, other}}
    end
  end

  @spec paragraph_to_markdown(Floki.html_tree()) :: String.t()
  defp paragraph_to_markdown({"p", _attrs, children}) do
    Enum.map_join(children, &node_to_markdown/1)
  end

  defp paragraph_to_markdown(other), do: Floki.text(other)

  @spec node_to_markdown(Floki.html_tree() | binary()) :: String.t()
  defp node_to_markdown(text) when is_binary(text), do: text
  defp node_to_markdown({"em", _attrs, children}), do: "*#{children_text(children)}*"
  defp node_to_markdown({"strong", _attrs, children}), do: "**#{children_text(children)}**"
  defp node_to_markdown(other), do: Floki.text(other)

  @spec children_text([Floki.html_tree()]) :: String.t()
  defp children_text(children) do
    Enum.map_join(children, &node_to_markdown/1)
  end
end
