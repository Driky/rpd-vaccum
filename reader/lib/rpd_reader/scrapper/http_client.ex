defmodule RpdReader.Scrapper.HttpClient do
  @moduledoc """
  HTTP client abstraction for the scrapper.

  Supports three backends:
  - `:direct` — uses `Req` with a Chrome User-Agent header directly
  - `:flaresolverr` — routes through a FlareSolverr instance to bypass Cloudflare protection
  - `:auto` — tries `:direct` first; falls back to `:flaresolverr` on 403, 503, or
    connection-level errors; returns the error immediately for other HTTP errors (e.g. 404, 500)
  """

  @chrome_user_agent "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

  @doc """
  POST a URL using the specified backend.

  ## Backends

  - `:direct` — direct HTTP POST with Chrome User-Agent header

  ## Options

  - `:req_options` — passed directly to `Req.post/2` (useful for testing)

  ## Returns

  `{:ok, body}` on success, `{:error, reason}` on failure.
  """
  @spec post(atom(), String.t(), binary(), keyword()) :: {:ok, binary()} | {:error, term()}
  def post(backend, url, body, opts \\ [])

  def post(:direct, url, body, opts) do
    req_options = Keyword.get(opts, :req_options, [])
    extra_headers = Keyword.get(req_options, :headers, [])
    req_options_rest = Keyword.delete(req_options, :headers)

    base_options = [
      body: body,
      headers: [{"user-agent", @chrome_user_agent} | extra_headers],
      receive_timeout: 30_000,
      retry: false
    ]

    merged = Keyword.merge(base_options, req_options_rest)

    case Req.post(url, merged) do
      {:ok, %{status: status, body: resp_body}} when status in 200..299 -> {:ok, resp_body}
      {:ok, %{status: status}} -> {:error, {:http_error, status}}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Fetch a URL using the specified backend.

  ## Backends

  - `:direct` — direct HTTP GET with Chrome User-Agent header
  - `:flaresolverr` — POST to FlareSolverr proxy (requires `FLARESOLVERR_URL` env var)
  - `:auto` — tries `:direct` first; falls back to `:flaresolverr` on HTTP 403/503 or
    connection-level errors; returns the error immediately for any other HTTP error (e.g.
    404, 500) since FlareSolverr would not change the outcome

  ## Options

  - `:req_options` — passed directly to `Req.get/2` or `Req.post/2` (useful for testing)

  ## Returns

  `{:ok, body}` on success, `{:error, reason}` on failure.
  """
  @spec get(atom(), String.t(), keyword()) :: {:ok, binary()} | {:error, term()}
  def get(backend, url, opts \\ [])

  def get(:auto, url, opts) do
    case get(:direct, url, opts) do
      {:ok, body} ->
        {:ok, body}

      {:error, {:http_error, status}} when status in [403, 503] ->
        get(:flaresolverr, url, opts)

      {:error, {:http_error, _}} = error ->
        error

      {:error, _} ->
        get(:flaresolverr, url, opts)
    end
  end

  def get(:direct, url, opts) do
    req_options = Keyword.get(opts, :req_options, [])
    extra_headers = Keyword.get(req_options, :headers, [])
    req_options_rest = Keyword.delete(req_options, :headers)

    base_options = [
      headers: [{"user-agent", @chrome_user_agent} | extra_headers],
      receive_timeout: 30_000,
      retry: false
    ]

    merged = Keyword.merge(base_options, req_options_rest)

    case Req.get(url, merged) do
      {:ok, %{status: status, body: body}} when status in 200..299 -> {:ok, body}
      {:ok, %{status: status}} -> {:error, {:http_error, status}}
      {:error, reason} -> {:error, reason}
    end
  end

  def get(:flaresolverr, url, opts) do
    case System.get_env("FLARESOLVERR_URL") do
      nil ->
        {:error, :flaresolverr_url_not_configured}

      solver_url ->
        req_options = Keyword.get(opts, :req_options, [])
        custom_headers = Keyword.get(req_options, :headers, [])
        req_options_rest = Keyword.delete(req_options, :headers)

        payload =
          %{
            "cmd" => "request.get",
            "url" => url,
            "maxTimeout" => 60_000
          }
          |> maybe_add_headers(custom_headers)

        base_options = [
          json: payload,
          receive_timeout: 90_000,
          retry: false
        ]

        merged = Keyword.merge(base_options, req_options_rest)

        case Req.post(solver_url <> "/v1", merged) do
          {:ok, %{status: 200, body: body}} ->
            extract_solution(body)

          {:ok, %{status: status}} ->
            {:error, {:flaresolverr_http_error, status}}

          {:error, reason} ->
            {:error, reason}
        end
    end
  end

  @spec maybe_add_headers(map(), list()) :: map()
  defp maybe_add_headers(payload, []), do: payload

  defp maybe_add_headers(payload, headers) do
    headers_map = Map.new(headers, fn {k, v} -> {k, v} end)
    Map.put(payload, "headers", headers_map)
  end

  @spec extract_solution(map() | binary()) :: {:ok, binary()} | {:error, term()}
  defp extract_solution(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, decoded} -> extract_solution(decoded)
      {:error, _} -> {:error, {:flaresolverr_invalid_json, body}}
    end
  end

  defp extract_solution(%{"solution" => %{"response" => response}}) when is_binary(response) do
    {:ok, unwrap_browser_json(response)}
  end

  defp extract_solution(body) do
    {:error, {:flaresolverr_no_solution, body}}
  end

  # Chrome's built-in JSON viewer renders JSON API responses as HTML, placing the
  # raw JSON inside a <pre> tag. FlareSolverr's Chrome browser returns this HTML
  # in solution.response instead of the raw JSON body. Extract the <pre> content
  # so callers receive plain JSON rather than browser-rendered HTML.
  # Falls back to the full response when no <pre> block is present (HTML pages).
  @spec unwrap_browser_json(String.t()) :: String.t()
  defp unwrap_browser_json(response) do
    case Regex.run(~r|<pre[^>]*>(.*?)</pre>|si, response) do
      [_, inner] when is_binary(inner) and inner != "" -> inner
      _ -> response
    end
  end
end
