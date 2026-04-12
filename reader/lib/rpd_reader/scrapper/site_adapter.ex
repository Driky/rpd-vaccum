defmodule RpdReader.Scrapper.SiteAdapter do
  @moduledoc """
  Behaviour defining the contract for site-specific scraping adapters.

  Each adapter implements HTTP fetch callbacks and HTML/JSON parse callbacks
  separately, enabling the three-phase pipeline (fetch → parse → store) to
  re-run individual phases without repeating earlier ones.

  ## Fetch callbacks

  Return raw HTTP response bytes or an error. They are called inside Oban
  workers and should not perform any parsing.

  ## Parse callbacks

  Accept raw bytes (from a prior fetch) and return structured data. They are
  pure functions with no network I/O — testable with HTML/JSON fixtures.

  ## Optional callbacks

  `list_site_series/1` enables whole-site discovery (listing all series on
  a site). Adapters that do not support this omit the implementation.
  """

  @doc "Return the Oban queue atom for fetch jobs on this adapter."
  @callback fetch_queue() :: atom()

  @doc "HTTP fetch: return raw bytes/string or error."
  @callback fetch_series_meta(url :: String.t()) :: {:ok, binary()} | {:error, term()}
  @callback fetch_chapter_list(series_url :: String.t()) :: {:ok, binary()} | {:error, term()}
  @callback fetch_chapter_content(chapter_url :: String.t()) :: {:ok, binary()} | {:error, term()}

  @doc """
  Fetch and return cover image bytes together with the file extension.

  Returns `{:ok, binary_data, extension}` where `extension` is e.g. `"jpg"` or `"png"`.
  """
  @callback fetch_cover(cover_url :: String.t()) ::
              {:ok, binary(), ext :: String.t()} | {:error, term()}

  @doc "Parse: transform raw bytes into structured data."
  @callback parse_series_meta(raw :: binary()) ::
              {:ok, %{title: String.t(), synopsis: String.t(), cover_url: String.t() | nil}}
              | {:error, term()}

  @callback parse_chapter_list(raw :: binary()) ::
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

  @callback parse_chapter_content(raw :: binary()) :: {:ok, String.t()} | {:error, term()}

  @doc "Optional: list all series on a site (whole-site discovery)."
  @callback list_site_series(site_url :: String.t()) ::
              {:ok, [{url :: String.t(), slug :: String.t()}]} | {:error, term()}

  @optional_callbacks [list_site_series: 1]
end
