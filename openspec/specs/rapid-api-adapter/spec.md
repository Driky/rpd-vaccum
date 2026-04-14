# Spec: RAPID API Adapter

## Purpose

Defines the concrete `RpdReader.Scrapper.Adapters.Rapid` implementation of the `SiteAdapter` behaviour, covering how series metadata and chapter lists are fetched from the RAPID Supabase PostgREST API via FlareSolverr, how cover images are downloaded directly, and how the parsed data structures are shaped.

## Requirements

### Requirement: RAPID adapter fetches series metadata via FlareSolverr
`Adapters.Rapid.fetch_series_meta/1` SHALL accept a series URL (e.g.
`https://t87p34ahr7i09lm.live/series/some-slug`), derive the base URL and slug, and call
`GET {base_url}/api/db/rest/v1/series?slug=eq.{slug}&select=*` using
`HttpClient.get(:flaresolverr, url, req_options: [headers: [{"apikey", "anon_placeholder"}]])`.
It SHALL return `{:ok, json_binary}` on success or `{:error, reason}` on failure.

#### Scenario: fetch_series_meta calls PostgREST series endpoint via FlareSolverr
- **WHEN** `Rapid.fetch_series_meta("https://example.com/series/my-series")` is called
- **THEN** a FlareSolverr-proxied GET to `https://example.com/api/db/rest/v1/series?slug=eq.my-series&select=*` is made with `apikey: anon_placeholder` header

#### Scenario: fetch_series_meta returns raw JSON binary
- **WHEN** the PostgREST API responds with a 200 and a JSON array
- **THEN** `fetch_series_meta/1` returns `{:ok, json_binary}` containing the response body

### Requirement: RAPID adapter parses series metadata from PostgREST JSON
`Adapters.Rapid.parse_series_meta/1` SHALL accept the JSON binary from the series API,
decode it, and return `{:ok, %{title, synopsis, cover_url, series_uuid}}` where `title`
maps from `name`, `synopsis` from `synopsis`, `cover_url` is constructed as
`{base_url}{cover_url_path}` (the API returns a relative path), and `series_uuid` is the
`id` field. If the JSON array is empty or decoding fails it SHALL return `{:error, reason}`.

#### Scenario: parse_series_meta extracts all fields from API JSON
- **WHEN** `Rapid.parse_series_meta/1` is called with a valid PostgREST JSON array response
- **THEN** it returns `{:ok, %{title: "Series Name", synopsis: "...", cover_url: "https://...", series_uuid: "efd370ed-..."}}`

#### Scenario: parse_series_meta constructs absolute cover URL
- **WHEN** the API returns `cover_url: "/assets/public/series_covers/series/uuid/cover.png"`
- **THEN** the returned `cover_url` is `"https://base.com/assets/public/series_covers/series/uuid/cover.png"`

#### Scenario: parse_series_meta returns error on empty array
- **WHEN** the API returns `[]` (series not found)
- **THEN** `parse_series_meta/1` returns `{:error, :series_not_found}`

### Requirement: RAPID adapter fetches chapter list via FlareSolverr
`Adapters.Rapid.fetch_chapter_list/1` SHALL accept a series URL, derive the slug, call
`GET {base_url}/api/db/rest/v1/series?slug=eq.{slug}&select=id` to resolve the series UUID,
then call `GET {base_url}/api/db/rest/v1/chapters?series_id=eq.{uuid}&order=chapter_number.asc&select=*`.
Both calls SHALL use the `:flaresolverr` backend with the `apikey: anon_placeholder` header.
The raw JSON of the chapters array SHALL be returned as `{:ok, json_binary}`.

#### Scenario: fetch_chapter_list calls chapters endpoint via FlareSolverr with series UUID
- **WHEN** `Rapid.fetch_chapter_list("https://example.com/series/my-series")` is called
- **THEN** it resolves the UUID via a FlareSolverr-proxied series endpoint, then fetches
  `https://example.com/api/db/rest/v1/chapters?series_id=eq.{uuid}&order=chapter_number.asc&select=*`
  also via FlareSolverr, with `apikey: anon_placeholder` header on both calls

#### Scenario: fetch_chapter_list returns all chapters in one response
- **WHEN** the chapters API returns 197 chapters with `Content-Range: 0-196/197`
- **THEN** `fetch_chapter_list/1` returns `{:ok, json_binary}` containing all 197 chapters

### Requirement: RAPID adapter parses chapter list using free_at availability
`Adapters.Rapid.parse_chapter_list/1` SHALL decode the JSON chapters array and filter to
chapters where `free_at` (UTC datetime) is less than or equal to `DateTime.utc_now/0`.
For each included chapter it SHALL return a map with: `chapter_number`, `title`, `content`
(the `content` field from the API — already plain text), and `url` constructed as
`{base_url}/series/{series_slug}/{chapter_slug}`. The result SHALL be sorted ascending by
`chapter_number`. The `access_type` field SHALL NOT be used for filtering.

#### Scenario: parse_chapter_list filters by free_at <= now
- **WHEN** chapter 145 has `free_at: "2026-04-12T18:00:00Z"` and now is `2026-04-13T02:00:00Z`
- **THEN** chapter 145 is included in the result

#### Scenario: parse_chapter_list excludes chapters with future free_at
- **WHEN** chapter 146 has `free_at: "2026-04-14T00:00:00Z"` and now is `2026-04-13T02:00:00Z`
- **THEN** chapter 146 is NOT included in the result

#### Scenario: parse_chapter_list constructs chapter URL from slug
- **WHEN** a chapter has `slug: "givs1y5"` and the base URL is `https://example.com/series/my-series`
- **THEN** the returned chapter map has `url: "https://example.com/series/my-series/givs1y5"`

#### Scenario: parse_chapter_list includes content field
- **WHEN** the API returns chapters with a `content` field containing plain text
- **THEN** each chapter map in the result includes `content: "Chapter text..."`

#### Scenario: parse_chapter_list ignores access_type
- **WHEN** a chapter has `access_type: "PREMIUM"` but `free_at <= now`
- **THEN** the chapter IS included in the result

### Requirement: RAPID adapter fetches cover via direct HTTP using absolute URL
`Adapters.Rapid.fetch_cover/1` SHALL accept an absolute cover URL (provided by `StoreSeriesMeta`
after meta parsing) and download it using `HttpClient.get(:direct, url)`. On success it SHALL
return `{:ok, binary, ext}` where `ext` is derived from the URL path extension. No FlareSolverr
is needed — the cover assets endpoint is not Cloudflare-protected.

#### Scenario: fetch_cover downloads cover with direct HTTP
- **WHEN** `Rapid.fetch_cover("https://example.com/assets/public/series_covers/.../cover.png")` is called
- **THEN** a direct GET request is made and `{:ok, binary, "png"}` is returned on success

#### Scenario: fetch_cover returns error on 403
- **WHEN** the cover URL returns HTTP 403
- **THEN** `fetch_cover/1` returns `{:error, {:http_error, 403}}`
