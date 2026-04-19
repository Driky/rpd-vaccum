defmodule RpdReader.Scrapper.Adapters.Rapid do
  @moduledoc """
  Site adapter for the RAPID webnovel platform.

  RAPID runs on Supabase with a PostgREST API. `fetch_series_meta/1` and
  `fetch_chapter_list/1` route through FlareSolverr to bypass Cloudflare
  protection and include the `apikey` header in the FlareSolverr payload.
  `fetch_cover/1` uses `:direct` HTTP since cover assets are not
  Cloudflare-protected.

  ## Fetch format

  `fetch_series_meta/1` and `fetch_chapter_list/1` return a JSON binary that
  wraps the PostgREST response alongside `base_url` and `series_url`. This
  allows the corresponding parse functions to construct absolute URLs without
  requiring additional pipeline state.

  ## Chapter availability

  Chapters are included when `free_at <= utc_now()`. The static `access_type`
  field is NOT used for filtering — it only covers permanently-free chapters
  and does not reflect time-based unlocks.
  """

  @behaviour RpdReader.Scrapper.SiteAdapter

  alias RpdReader.Scrapper.HttpClient

  # Public anon key required by the RAPID PostgREST proxy.
  @anon_key "anon_placeholder"
  @rapid_headers [{"apikey", @anon_key}]

  @impl true
  @doc "Returns `:rapid_fetch` — the Oban queue for RAPID fetch jobs."
  @spec fetch_queue() :: atom()
  def fetch_queue, do: :rapid_fetch

  # ── Fetch callbacks ────────────────────────────────────────────────────────

  @impl true
  @doc """
  Fetch series metadata from RAPID's Supabase PostgREST API.

  Calls `GET {base_url}/api/db/rest/v1/series?slug=eq.{slug}&select=*` where
  slug is the last path segment of `series_url`. Returns a wrapped JSON binary
  that includes `base_url`, `series_url`, and the raw API `data` array so that
  `parse_series_meta/1` can construct absolute cover URLs.

  Accepts an optional keyword list forwarded to `HttpClient.get/3` (e.g.
  `req_options: [plug: my_plug]` for tests).
  """
  @spec fetch_series_meta(String.t(), keyword()) :: {:ok, binary()} | {:error, term()}
  def fetch_series_meta(series_url, opts \\ []) do
    %URI{scheme: scheme, host: host, path: path} = URI.parse(series_url)
    base_url = "#{scheme}://#{host}"
    slug = path |> String.split("/") |> Enum.reject(&(&1 == "")) |> List.last()
    api_url = "#{base_url}/api/db/rest/v1/series?slug=eq.#{slug}&select=*"

    case HttpClient.get(:flaresolverr, api_url, api_opts(opts)) do
      {:ok, body} ->
        case Jason.decode(body) do
          {:ok, data} ->
            wrapped =
              Jason.encode!(%{"base_url" => base_url, "series_url" => series_url, "data" => data})

            {:ok, wrapped}

          {:error, reason} ->
            {:error, {:json_decode_error, reason}}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  @impl true
  @doc """
  Fetch chapter list from RAPID's Supabase PostgREST API.

  Makes two calls:
  1. `GET {base_url}/api/db/rest/v1/series?slug=eq.{slug}&select=id` — resolves UUID
  2. `GET {base_url}/api/db/rest/v1/chapters?series_id=eq.{uuid}&order=chapter_number.asc&select=*`

  Returns a wrapped JSON binary with `base_url`, `series_url`, and `chapters` array.

  Accepts an optional keyword list forwarded to `HttpClient.get/3`.
  """
  @spec fetch_chapter_list(String.t(), keyword()) :: {:ok, binary()} | {:error, term()}
  def fetch_chapter_list(series_url, opts \\ []) do
    %URI{scheme: scheme, host: host, path: path} = URI.parse(series_url)
    base_url = "#{scheme}://#{host}"
    slug = path |> String.split("/") |> Enum.reject(&(&1 == "")) |> List.last()
    series_api_url = "#{base_url}/api/db/rest/v1/series?slug=eq.#{slug}&select=id"

    with {:ok, series_body} <- HttpClient.get(:flaresolverr, series_api_url, api_opts(opts)),
         {:ok, [%{"id" => uuid} | _]} <- Jason.decode(series_body),
         chapters_url =
           "#{base_url}/api/db/rest/v1/chapters?series_id=eq.#{uuid}&order=chapter_number.asc&select=title,slug,chapter_number,free_at",
         {:ok, chapters_body} <- HttpClient.get(:flaresolverr, chapters_url, api_opts(opts)),
         {:ok, chapters} <- Jason.decode(chapters_body) do
      wrapped =
        Jason.encode!(%{
          "base_url" => base_url,
          "series_url" => series_url,
          "chapters" => chapters
        })

      {:ok, wrapped}
    else
      {:ok, []} -> {:error, :series_not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  @impl true
  @doc """
  Fetch chapter content from RAPID's Supabase PostgREST API.

  Extracts the chapter slug from the last path segment of `chapter_url` and calls
  `GET {base_url}/api/db/rest/v1/chapters?slug=eq.{slug}&select=content`
  using the `:auto` backend (direct first, FlareSolverr fallback on 403/503).

  Returns the raw PostgREST JSON binary (`[{"content":"..."}]`) for later parsing
  by `parse_chapter_content/1`.

  Accepts an optional keyword list forwarded to `HttpClient.get/3`.
  """
  @spec fetch_chapter_content(String.t(), keyword()) :: {:ok, binary()} | {:error, term()}
  def fetch_chapter_content(chapter_url, opts \\ []) do
    %URI{scheme: scheme, host: host, path: path} = URI.parse(chapter_url)
    base_url = "#{scheme}://#{host}"
    chapter_slug = path |> String.split("/") |> Enum.reject(&(&1 == "")) |> List.last()
    api_url = "#{base_url}/api/db/rest/v1/chapters?slug=eq.#{chapter_slug}&select=content"

    HttpClient.get(:auto, api_url, api_opts(opts))
  end

  @impl true
  @doc """
  Fetch a cover image using direct HTTP (the cover assets endpoint is not Cloudflare-protected).

  Accepts an optional keyword list forwarded to `HttpClient.get/3`.
  """
  @spec fetch_cover(String.t(), keyword()) :: {:ok, binary(), String.t()} | {:error, term()}
  def fetch_cover(cover_url, opts \\ []) do
    case HttpClient.get(:direct, cover_url, api_opts(opts)) do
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
  Parse series metadata from the wrapped PostgREST JSON returned by `fetch_series_meta/1`.

  Returns `{:ok, %{title, synopsis, cover_url, series_uuid}}` where:
  - `title` — from the `name` field
  - `synopsis` — from the `synopsis` field
  - `cover_url` — absolute URL constructed from `base_url + cover_url` path
  - `series_uuid` — the `id` field (Supabase UUID)

  Returns `{:error, :series_not_found}` when the data array is empty.
  """
  @spec parse_series_meta(binary()) ::
          {:ok,
           %{
             title: String.t() | nil,
             synopsis: String.t() | nil,
             cover_url: String.t() | nil,
             series_uuid: String.t()
           }}
          | {:error, term()}
  def parse_series_meta(input) do
    case Jason.decode(input) do
      {:ok, %{"base_url" => _base_url, "data" => []}} ->
        {:error, :series_not_found}

      {:ok, %{"base_url" => base_url, "data" => [series | _]}} ->
        cover_url =
          case series["cover_url"] do
            path when is_binary(path) and path != "" -> "#{base_url}#{path}"
            _ -> nil
          end

        {:ok,
         %{
           title: series["name"],
           synopsis: series["synopsis"],
           cover_url: cover_url,
           series_uuid: series["id"]
         }}

      _ ->
        {:error, :invalid_input}
    end
  end

  @impl true
  @doc """
  Parse chapter list from the wrapped PostgREST JSON returned by `fetch_chapter_list/1`.

  Filters chapters where `free_at <= utc_now()`. The `access_type` field is ignored —
  time-based availability is signalled by `free_at` only.

  Each returned chapter map includes:
  - `chapter_number` — integer
  - `title` — string
  - `url` — absolute URL constructed as `{base_url}/series/{series_slug}/{chapter_slug}`

  The `content` field is NOT included — chapter content is fetched separately per-chapter
  via `fetch_chapter_content/1`.

  Result is sorted ascending by `chapter_number`.
  """
  @spec parse_chapter_list(binary()) ::
          {:ok,
           [
             %{
               chapter_number: integer(),
               title: String.t(),
               url: String.t()
             }
           ]}
          | {:error, term()}
  def parse_chapter_list(input) do
    case Jason.decode(input) do
      {:ok, %{"base_url" => base_url, "series_url" => series_url, "chapters" => chapters}}
      when is_list(chapters) ->
        now = DateTime.utc_now()
        series_path = URI.parse(series_url).path

        result =
          chapters
          |> Enum.filter(&chapter_available?(&1, now))
          |> Enum.map(fn ch ->
            url = "#{base_url}#{series_path}/#{ch["slug"]}"

            %{
              chapter_number: ch["chapter_number"],
              title: ch["title"],
              url: url
            }
          end)
          |> Enum.sort_by(& &1.chapter_number)

        {:ok, result}

      _ ->
        {:error, :invalid_input}
    end
  end

  @impl true
  @doc """
  Parse chapter content with versioned format detection.

  Detects the raw format and dispatches to the appropriate parser:
  - **v2 (PostgREST JSON)**: if the raw string (after trimming leading whitespace) starts
    with `[`, parses a PostgREST JSON array `[{"content":"..."}]` and returns
    `{:ok, content_string}`. Returns `{:error, :chapter_not_found}` for an empty array.
    Returns `{:error, :invalid_input}` if the JSON is not a list with a `content` key.
  - **v1 (legacy HTML)**: otherwise, parses `.chapter-content p` elements from the HTML,
    converts `<em>` to `*italic*` and `<strong>` to `**bold**`, joins paragraphs with
    `\\n\\n`, and returns `{:ok, markdown_string}`.

  Legacy v1 rows stored in the DB (HTML page responses) remain parseable via the HTML path.
  New rows fetched via `fetch_chapter_content/1` produce v2 JSON.
  """
  @spec parse_chapter_content(binary()) :: {:ok, String.t()} | {:error, term()}
  def parse_chapter_content(raw) do
    case detect_raw_format(raw) do
      :json -> parse_json_content(raw)
      :html -> parse_html_content(raw)
    end
  end

  # ── Private helpers ────────────────────────────────────────────────────────

  # Merges the RAPID API key header into the caller's req_options.
  @spec api_opts(keyword()) :: keyword()
  defp api_opts(opts) do
    req_opts = Keyword.get(opts, :req_options, [])
    existing_headers = Keyword.get(req_opts, :headers, [])
    new_req_opts = Keyword.put(req_opts, :headers, @rapid_headers ++ existing_headers)
    Keyword.put(opts, :req_options, new_req_opts)
  end

  # Returns true when free_at <= now (or is nil → not available).
  @spec chapter_available?(map(), DateTime.t()) :: boolean()
  defp chapter_available?(chapter, now) do
    case chapter["free_at"] do
      nil ->
        false

      free_at_str ->
        case DateTime.from_iso8601(free_at_str) do
          {:ok, free_at, _offset} -> DateTime.compare(free_at, now) != :gt
          _ -> false
        end
    end
  end

  # Returns :json if the raw string (trimmed) starts with "[", :html otherwise.
  @spec detect_raw_format(binary()) :: :json | :html
  defp detect_raw_format(raw) do
    if String.starts_with?(String.trim_leading(raw), "["), do: :json, else: :html
  end

  # v2 parser: PostgREST JSON array [{"content":"..."}]
  @spec parse_json_content(binary()) :: {:ok, String.t()} | {:error, term()}
  defp parse_json_content(raw) do
    case Jason.decode(raw) do
      {:ok, [%{"content" => content} | _]} when is_binary(content) ->
        {:ok, content}

      {:ok, []} ->
        {:error, :chapter_not_found}

      {:ok, _} ->
        {:error, :invalid_input}

      {:error, _} ->
        {:error, :invalid_input}
    end
  end

  # v1 parser (legacy): HTML page with .chapter-content p elements
  @spec parse_html_content(binary()) :: {:ok, String.t()} | {:error, term()}
  defp parse_html_content(html) do
    with {:ok, document} <- Floki.parse_document(html) do
      paragraphs =
        document
        |> Floki.find(".chapter-content p")
        |> Enum.map(&paragraph_to_markdown/1)
        |> Enum.reject(fn p -> String.trim(p) == "" end)

      {:ok, Enum.join(paragraphs, "\n\n")}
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
