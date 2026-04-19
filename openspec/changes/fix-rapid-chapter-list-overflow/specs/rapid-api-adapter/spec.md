## MODIFIED Requirements

### Requirement: RAPID adapter fetches chapter list via FlareSolverr
`Adapters.Rapid.fetch_chapter_list/1` SHALL accept a series URL, derive the slug, call
`GET {base_url}/api/db/rest/v1/series?slug=eq.{slug}&select=id` to resolve the series UUID,
then call
`GET {base_url}/api/db/rest/v1/chapters?series_id=eq.{uuid}&order=chapter_number.asc&select=title,slug,chapter_number,free_at`.
Both calls SHALL use the `:flaresolverr` backend with the `apikey: anon_placeholder` header.
The `content` field SHALL NOT be included in the chapters query — chapter content is fetched
separately per-chapter. The raw JSON of the chapters array SHALL be returned as
`{:ok, json_binary}`.

#### Scenario: fetch_chapter_list calls chapters endpoint via FlareSolverr with series UUID
- **WHEN** `Rapid.fetch_chapter_list("https://example.com/series/my-series")` is called
- **THEN** it resolves the UUID via a FlareSolverr-proxied series endpoint, then fetches
  `https://example.com/api/db/rest/v1/chapters?series_id=eq.{uuid}&order=chapter_number.asc&select=title,slug,chapter_number,free_at`
  also via FlareSolverr, with `apikey: anon_placeholder` header on both calls

#### Scenario: fetch_chapter_list chapters query excludes content field
- **WHEN** `Rapid.fetch_chapter_list/1` makes its second API call
- **THEN** the `select` parameter contains `title,slug,chapter_number,free_at` and does NOT
  contain `content`

### Requirement: RAPID adapter parses chapter list using free_at availability
`Adapters.Rapid.parse_chapter_list/1` SHALL decode the JSON chapters array and filter to
chapters where `free_at` (UTC datetime) is less than or equal to `DateTime.utc_now/0`.
For each included chapter it SHALL return a map with: `chapter_number`, `title`, and `url`
constructed as `{base_url}/series/{series_slug}/{chapter_slug}`. The result SHALL be sorted
ascending by `chapter_number`. The `access_type` and `content` fields SHALL NOT be included
in the output map. The `access_type` field SHALL NOT be used for filtering.

#### Scenario: parse_chapter_list filters by free_at <= now
- **WHEN** chapter 145 has `free_at: "2026-04-12T18:00:00Z"` and now is `2026-04-13T02:00:00Z`
- **THEN** chapter 145 is included in the result

#### Scenario: parse_chapter_list excludes chapters with future free_at
- **WHEN** chapter 146 has `free_at: "2026-04-14T00:00:00Z"` and now is `2026-04-13T02:00:00Z`
- **THEN** chapter 146 is NOT included in the result

#### Scenario: parse_chapter_list constructs chapter URL from slug
- **WHEN** a chapter has `slug: "givs1y5"` and the base URL is `https://example.com/series/my-series`
- **THEN** the returned chapter map has `url: "https://example.com/series/my-series/givs1y5"`

#### Scenario: parse_chapter_list does not include content in output
- **WHEN** the API returns chapters with a `content` field
- **THEN** the returned chapter maps do NOT contain a `content` key

#### Scenario: parse_chapter_list ignores access_type
- **WHEN** a chapter has `access_type: "PREMIUM"` but `free_at <= now`
- **THEN** the chapter IS included in the result

## ADDED Requirements

### Requirement: RAPID adapter fetches chapter content via PostgREST API per-chapter
`Adapters.Rapid.fetch_chapter_content/1` SHALL accept a chapter URL
(e.g. `https://host/series/series-slug/chapter-slug`), extract the chapter slug as the last
path segment, and call
`GET {base_url}/api/db/rest/v1/chapters?slug=eq.{chapter_slug}&select=content`
using `HttpClient.get(:auto, url, apikey_opts)`. The raw JSON response SHALL be returned as
`{:ok, json_binary}`.

#### Scenario: fetch_chapter_content calls PostgREST with slug from URL
- **WHEN** `Rapid.fetch_chapter_content("https://example.com/series/my-series/ptdsek5")` is called
- **THEN** a request is made to
  `https://example.com/api/db/rest/v1/chapters?slug=eq.ptdsek5&select=content`
  with `apikey: anon_placeholder` header

#### Scenario: fetch_chapter_content uses :auto backend
- **WHEN** direct access returns 403
- **THEN** the request falls back to FlareSolverr automatically via the `:auto` backend

#### Scenario: fetch_chapter_content returns raw JSON binary
- **WHEN** the PostgREST API responds with `[{"content":"chapter text"}]`
- **THEN** `fetch_chapter_content/1` returns `{:ok, "[{\"content\":\"chapter text\"}]"}`

### Requirement: RAPID adapter parses chapter content with versioned format detection
`Adapters.Rapid.parse_chapter_content/1` SHALL detect the format of the raw input and
dispatch to the appropriate parser:
- **v2 (PostgREST JSON)**: if the raw string (after trimming leading whitespace) starts with
  `[`, parse as a PostgREST JSON array `[{"content":"..."}]` and return `{:ok, content}`.
  Return `{:error, :chapter_not_found}` for an empty array. Return `{:error, :invalid_input}`
  if the JSON is not a list with a `content` key.
- **v1 (legacy HTML)**: otherwise, parse `.chapter-content p` elements from the HTML,
  convert `<em>` to `*italic*` and `<strong>` to `**bold**`, join paragraphs with `\n\n`,
  and return `{:ok, markdown_string}`.

#### Scenario: parse_chapter_content parses PostgREST JSON array (v2)
- **WHEN** `raw_data` is `"[{\"content\":\"Once upon a time...\"}]"`
- **THEN** `parse_chapter_content/1` returns `{:ok, "Once upon a time..."}`

#### Scenario: parse_chapter_content returns error for empty PostgREST array (v2)
- **WHEN** `raw_data` is `"[]"`
- **THEN** `parse_chapter_content/1` returns `{:error, :chapter_not_found}`

#### Scenario: parse_chapter_content parses legacy HTML page (v1)
- **WHEN** `raw_data` is an HTML page with `.chapter-content p` elements
- **THEN** `parse_chapter_content/1` returns `{:ok, markdown_string}` with paragraphs joined
  by `\n\n` and inline HTML converted to markdown

#### Scenario: parse_chapter_content detects format by leading character
- **WHEN** `raw_data` starts with `[` (after trimming)
- **THEN** the JSON parser (v2) is used, not the HTML parser (v1)

#### Scenario: parse_chapter_content handles both formats for same adapter
- **WHEN** an old raw result row contains HTML and a new row contains PostgREST JSON
- **THEN** both are parsed correctly by the same `parse_chapter_content/1` function
