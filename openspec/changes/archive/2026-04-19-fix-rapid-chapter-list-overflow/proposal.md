## Why

Scraping any long RAPID series (e.g. genius-wizard-takes-medicine) fails at the chapter
list step. `fetch_chapter_list` fetches `select=*`, pulling the full `content` field for
every chapter. The response grows too large for FlareSolverr's Chrome renderer to complete:
the `</pre>` tag is never emitted, `unwrap_browser_json` falls through, and `Jason.decode`
receives raw HTML (position-0 decode error). Short series work by accident.

## What Changes

- **New backend** `HttpClient.get(:auto, url, opts)`: tries `:direct` first; falls back to
  `:flaresolverr` on HTTP 403, 503, or connection error (not 404/500). Reduces unnecessary
  FlareSolverr calls for sites where direct access works.

- **Chapter list query** narrows from `select=*` to `select=title,slug,chapter_number,free_at`.
  Content is no longer fetched inline, eliminating the oversized response entirely.

- **`parse_chapter_list` output** drops the `content` key. `SpawnChapterFetch` already
  routes chapters without `content` through `FetchChapterContent` — no worker changes needed.

- **`fetch_chapter_content`** is rewritten to call the PostgREST chapters API
  (`slug=eq.{slug}&select=content`) via the `:auto` backend, still going through
  FlareSolverr on RAPID (Cloudflare-protected). The slug is extracted from the last path
  segment of the chapter URL. Each call fetches a single chapter's content — a tiny
  response that Chrome renders without truncation.

- **`parse_chapter_content`** gains versioned parsing with explicit format detection to
  preserve re-parseability of existing DB rows:
  - **v2 (PostgREST JSON)**: raw_data starts with `[` — parse `[{"content":"..."}]`
  - **v1 (HTML page)**: raw_data is an HTML string — parse `.chapter-content p` elements
  New fetches produce v2. Legacy rows stored by the old HTML-fetch path remain parseable
  via v1.

## Capabilities

### New Capabilities
_(none — no new spec files needed)_

### Modified Capabilities
- `elixir-site-adapters`: `HttpClient` gains a third backend `:auto` (direct-first with
  FlareSolverr fallback on 403/503/errors).
- `rapid-api-adapter`: chapter list query drops `content`; `parse_chapter_list` output
  drops `content`; `fetch_chapter_content` uses per-chapter PostgREST API call;
  `parse_chapter_content` supports both PostgREST JSON (v2) and legacy HTML (v1).

## Impact

- `reader/lib/rpd_reader/scrapper/http_client.ex` — add `get(:auto)` clause
- `reader/lib/rpd_reader/scrapper/adapters/rapid.ex` — update `fetch_chapter_list`,
  `parse_chapter_list`, `fetch_chapter_content`, `parse_chapter_content`
- `reader/test/rpd_reader/scrapper/http_client_test.exs` — new `:auto` describe block
- `reader/test/rpd_reader/scrapper/adapters/rapid_test.exs` — update chapter list tests,
  add `fetch_chapter_content` describe block, update `parse_chapter_content` tests to
  cover both v1 (HTML) and v2 (JSON) formats
- No DB migrations, no LiveView changes, no Oban worker changes
