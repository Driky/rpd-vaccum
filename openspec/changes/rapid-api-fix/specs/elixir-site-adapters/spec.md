## MODIFIED Requirements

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
