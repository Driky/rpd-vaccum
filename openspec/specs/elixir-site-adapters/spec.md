# Spec: Elixir Site Adapters

## Purpose

Defines the Elixir-native scraping adapter layer that replaces the Python scrapper CLI. Covers the `SiteAdapter` behaviour contract, the `HttpClient` abstraction (direct and FlareSolverr backends), the `AdapterRegistry` for URL-to-adapter resolution, the `PipelineConfig` override system, and the concrete `RapidAdapter` and `MadaraAdapter` implementations.

## Requirements

### Requirement: SiteAdapter behaviour defines fetch and parse callbacks
The system SHALL define a `RpdReader.Scrapper.SiteAdapter` behaviour module with the
following callbacks: `fetch_queue/0`, `fetch_series_meta/1`, `fetch_chapter_list/1`,
`fetch_chapter_content/1`, `fetch_cover/1`, `parse_series_meta/1`, `parse_chapter_list/1`,
`parse_chapter_content/1`. The `list_site_series/1` callback SHALL be declared as optional
via `@optional_callbacks`. All fetch callbacks SHALL return `{:ok, binary()} | {:error, term()}`.
All parse callbacks SHALL return `{:ok, result} | {:error, term()}`.

#### Scenario: Adapter module satisfies behaviour
- **WHEN** a module declares `@behaviour RpdReader.Scrapper.SiteAdapter` and implements all
  required callbacks
- **THEN** the compiler emits no missing-callback warnings

#### Scenario: Optional list_site_series not required
- **WHEN** an adapter module does not implement `list_site_series/1`
- **THEN** the compiler emits no missing-callback warning for that callback

#### Scenario: fetch_cover returns binary and extension
- **WHEN** `fetch_cover/1` is called with a valid cover URL
- **THEN** it returns `{:ok, binary_data, "jpg"}` (or the correct extension for the image)

### Requirement: HttpClient abstracts direct, FlareSolverr, and auto HTTP backends
The system SHALL provide `RpdReader.Scrapper.HttpClient` with a `get/3` function accepting
a backend atom (`:direct`, `:flaresolverr`, or `:auto`) and a URL. The `:direct` backend
SHALL use `Req.get/2` with a Chrome User-Agent header. The `:flaresolverr` backend SHALL
POST to the URL configured in `FLARESOLVERR_URL` env var using the FlareSolverr v1 API
format and extract the `solution.response` field from the JSON response. The `:auto` backend
SHALL try `:direct` first and fall back to `:flaresolverr` when the direct attempt returns
HTTP 403 or 503, or fails with a connection-level error; it SHALL NOT fall back on 404, 500,
or other definitive HTTP errors. All backends SHALL return
`{:ok, body :: binary()} | {:error, reason}`.

#### Scenario: Direct backend issues Req GET
- **WHEN** `HttpClient.get(:direct, "https://example.com/page")` is called
- **THEN** a GET request is made to the URL with a Chrome-like User-Agent header

#### Scenario: FlareSolverr backend POSTs to solver
- **WHEN** `HttpClient.get(:flaresolverr, "https://cloudflare-site.com/page")` is called
- **THEN** a POST request is made to `FLARESOLVERR_URL <> "/v1"` with body
  `{"cmd":"request.get","url":"https://cloudflare-site.com/page","maxTimeout":60000}`

#### Scenario: FlareSolverr returns page body
- **WHEN** FlareSolverr responds with `{"solution": {"response": "<html>...</html>"}}`
- **THEN** `HttpClient.get/3` returns `{:ok, "<html>...</html>"}`

#### Scenario: FlareSolverr error returned as error tuple
- **WHEN** the FlareSolverr service responds with a non-200 status or missing `solution`
- **THEN** `HttpClient.get/3` returns `{:error, reason}`

#### Scenario: Missing FLARESOLVERR_URL raises at config time
- **WHEN** `FLARESOLVERR_URL` env var is not set and a FlareSolverr request is attempted
- **THEN** the application raises a clear configuration error (not a cryptic nil error)

#### Scenario: Auto backend returns direct result when direct succeeds
- **WHEN** `HttpClient.get(:auto, url)` is called and the direct GET returns HTTP 200
- **THEN** `{:ok, body}` from the direct call is returned without contacting FlareSolverr

#### Scenario: Auto backend falls back to FlareSolverr on 403
- **WHEN** `HttpClient.get(:auto, url)` is called and the direct GET returns HTTP 403
- **THEN** the request is retried via the `:flaresolverr` backend and its result is returned

#### Scenario: Auto backend falls back to FlareSolverr on 503
- **WHEN** `HttpClient.get(:auto, url)` is called and the direct GET returns HTTP 503
- **THEN** the request is retried via the `:flaresolverr` backend and its result is returned

#### Scenario: Auto backend does not fall back on 404
- **WHEN** `HttpClient.get(:auto, url)` is called and the direct GET returns HTTP 404
- **THEN** `{:error, {:http_error, 404}}` is returned immediately without contacting FlareSolverr

#### Scenario: Auto backend does not fall back on 500
- **WHEN** `HttpClient.get(:auto, url)` is called and the direct GET returns HTTP 500
- **THEN** `{:error, {:http_error, 500}}` is returned immediately without contacting FlareSolverr

### Requirement: Adapter resolution selects adapter module from URL domain
The system SHALL provide `RpdReader.Scrapper.AdapterRegistry.for_url/1` that accepts a
URL string and returns the adapter module atom. `webnoveltranslations.com` SHALL resolve to
`RpdReader.Scrapper.Adapters.Madara`. All other domains SHALL resolve to
`RpdReader.Scrapper.Adapters.Rapid`. The registry SHALL be extensible via application config.

#### Scenario: RAPID URL resolves to Rapid adapter
- **WHEN** `AdapterRegistry.for_url("https://rapd.io/series/some-slug")` is called
- **THEN** it returns `RpdReader.Scrapper.Adapters.Rapid`

#### Scenario: Madara URL resolves to Madara adapter
- **WHEN** `AdapterRegistry.for_url("https://webnoveltranslations.com/novel/some-slug/")` is called
- **THEN** it returns `RpdReader.Scrapper.Adapters.Madara`

#### Scenario: Unknown domain falls back to Rapid adapter
- **WHEN** a URL with an unrecognised domain is passed to `for_url/1`
- **THEN** it returns `RpdReader.Scrapper.Adapters.Rapid`

### Requirement: Pipeline override resolution selects fetch backend and parse module
The system SHALL provide `RpdReader.Scrapper.PipelineConfig.resolve/2` accepting a series_id
(or `nil`) and an adapter module. It SHALL query `series_pipeline_overrides` and return a
map `%{fetch_backend: :direct | :flaresolverr, parse_module: module()}` using the most
specific matching row. Resolution priority: (series_id, adapter_module) > (nil, adapter_module)
> adapter module defaults. Each field (fetch_backend, parse_module) is resolved independently:
a nil value at one level falls through to the next.

#### Scenario: Series+site override wins over site default
- **WHEN** both a `(series_id=1, adapter_module=Rapid)` row and a `(nil, Rapid)` row exist
- **THEN** `resolve/2` returns values from the series+site row for non-null fields

#### Scenario: Site default used when no series override
- **WHEN** only a `(nil, adapter_module=Madara)` row exists for a series
- **THEN** `resolve/2` returns values from the site-default row

#### Scenario: Adapter defaults used when no overrides exist
- **WHEN** no `series_pipeline_overrides` rows exist for the given (series, adapter) pair
- **THEN** `resolve/2` returns the adapter module's own default fetch_backend and parse_module

#### Scenario: parse_module falls through independently
- **WHEN** a series+site row exists with `parse_module = nil` and `fetch_backend = :flaresolverr`,
  and a site-default row exists with `parse_module = CustomParser`
- **THEN** the resolved config is `%{fetch_backend: :flaresolverr, parse_module: CustomParser}`

### Requirement: RapidAdapter implements SiteAdapter for the RAPID site
`RpdReader.Scrapper.Adapters.Rapid` SHALL implement `SiteAdapter`. Its `fetch_queue/0` SHALL
return `:rapid_fetch`. `fetch_series_meta/1` and `fetch_chapter_list/1` SHALL use the
`:flaresolverr` backend and SHALL include the `apikey: anon_placeholder` header in the
FlareSolverr request payload. `fetch_cover/1` SHALL use `:direct` HTTP with an absolute URL
(cover assets are not Cloudflare-protected). `fetch_series_meta/1` and `fetch_chapter_list/1`
SHALL call the RAPID Supabase PostgREST API at `/api/db/rest/v1/series` and
`/api/db/rest/v1/chapters` respectively. `parse_series_meta/1` SHALL parse the PostgREST
JSON response (not HTML). `parse_chapter_list/1` SHALL filter chapters by `free_at <= now`
(not `access_type == "FREE"`), include the `content` field (plain text, no HTML parsing
needed), and construct chapter URLs from base URL + series slug + chapter slug.
`fetch_cover/1` SHALL use `:direct` HTTP with an absolute URL. The `parse_chapter_content/1`
callback SHALL remain implemented (for re-use if needed) but is not invoked by the normal
RAPID pipeline (content arrives inline with the chapter list).

#### Scenario: fetch_queue returns :rapid_fetch
- **WHEN** `Rapid.fetch_queue()` is called
- **THEN** it returns `:rapid_fetch`

#### Scenario: parse_series_meta parses PostgREST JSON response
- **WHEN** `Rapid.parse_series_meta/1` is called with a PostgREST series JSON array
- **THEN** it returns `{:ok, %{title: "...", synopsis: "...", cover_url: "https://...", series_uuid: "..."}}`

#### Scenario: parse_chapter_list filters by free_at not access_type
- **WHEN** a chapter has `access_type: "PREMIUM"` but `free_at <= now`
- **THEN** the chapter IS included in the result

#### Scenario: parse_chapter_list returns content inline
- **WHEN** `Rapid.parse_chapter_list/1` is called with a valid chapters JSON array
- **THEN** each chapter map includes a `content` key with the plain-text chapter body

#### Scenario: parse_chapter_content returns markdown string
- **WHEN** `Rapid.parse_chapter_content/1` is called with RAPID chapter HTML
- **THEN** it returns `{:ok, markdown_string}` with paragraphs joined by `\n\n`

### Requirement: MadaraAdapter implements SiteAdapter for Madara-theme sites
`RpdReader.Scrapper.Adapters.Madara` SHALL implement `SiteAdapter`. Its `fetch_queue/0`
SHALL return `:madara_fetch`. Its `fetch_*` callbacks SHALL use the `:direct` backend by
default. Chapter list SHALL be fetched via POST to `{series_url}ajax/chapters/?t=1` with
pagination. Chapter numbers SHALL be extracted from the leading integer of the chapter URL
path segment (handles bare `/chapter-N/`, slug-style `/chapter-N-title/`, and
version-suffix `/chapter-Nv2/` formats). Angle-bracket characters in chapter content
(`<`, `>`) SHALL be escaped to `&lt;` and `&gt;` before returning the markdown string.

#### Scenario: fetch_queue returns :madara_fetch
- **WHEN** `Madara.fetch_queue()` is called
- **THEN** it returns `:madara_fetch`

#### Scenario: parse_chapter_list handles slug-style chapter URL
- **WHEN** the chapter URL path is `/novel/series/chapter-55-a-weird-shop/`
- **THEN** `chapter_number` is `55`

#### Scenario: parse_chapter_list handles version-suffix URL
- **WHEN** the chapter URL path is `/novel/series/chapter-820v2/`
- **THEN** `chapter_number` is `820`

#### Scenario: parse_chapter_content escapes angle brackets
- **WHEN** a paragraph in the chapter HTML contains `<Gluttony>`
- **THEN** the returned markdown contains `&lt;Gluttony&gt;`

#### Scenario: parse_chapter_list fetches all pages when paginated
- **WHEN** the first AJAX response contains a `.pagination` element
- **THEN** the adapter POSTs to `?t=2`, `?t=3`, … until an empty response, and returns the combined chapter list
