## Context

RAPID's PostgREST API is Cloudflare-protected site-wide. All fetches route through
FlareSolverr, which uses a headless Chrome instance. Chrome's built-in JSON viewer renders
JSON API responses as `<html><body><pre>JSON</pre></body></html>`. `HttpClient.get(:flaresolverr)`
already handles this via `unwrap_browser_json/1`, which extracts the raw JSON from the
`<pre>` tag via regex.

The bug: `fetch_chapter_list` calls `select=*`, which includes the `content` field (full
chapter text) for every chapter. For a long series this response is hundreds of KB. Chrome
truncates the rendered HTML before closing the `</pre>` tag. The regex has no match, the
full HTML is returned, and `Jason.decode` fails at position 0.

`fetch_chapter_content` currently fetches the HTML chapter page directly (`:direct`), which
is also blocked by Cloudflare (403). That path never worked for RAPID since Cloudflare
protection was in place; the inline-content path in `SpawnChapterFetch` bypassed it.

## Goals / Non-Goals

**Goals:**
- Fix chapter list overflow by eliminating inline content from the query
- Make per-chapter content fetching work via FlareSolverr + PostgREST
- Preserve re-parseability of existing raw HTML rows in `scrape_raw_results`
- Add a generic `:auto` HTTP backend for future use by adapters on less-protected sites

**Non-Goals:**
- Cover image fetching (FlareSolverr returns browser UI HTML for image URLs, not binary
  data — needs a separate session-cookie approach)
- Changing any Oban worker logic
- Migrating existing raw DB rows to a new format

## Decisions

### Decision 1: Drop `content` from chapter list query; fetch per-chapter

**Chosen**: `select=title,slug,chapter_number,free_at` in `fetch_chapter_list`. Chapter
content is fetched individually by `FetchChapterContent` via a dedicated PostgREST call:
`/api/db/rest/v1/chapters?slug=eq.{slug}&select=content`.

**Why not paginate `select=*`?** Pagination would require multiple FlareSolverr round-trips
per series and more complex state in the pipeline. Per-chapter fetching is simpler and
already the natural shape of `FetchChapterContent`.

**Why not keep inline content for short series?** Inconsistent behaviour depending on series
length is a latent bug. Uniform per-chapter fetching is predictable regardless of series
size.

### Decision 2: Slug extracted from chapter URL (last path segment)

`fetch_chapter_content` receives a URL like `https://host/series/slug/ptdsek5`.
The chapter slug is the last path segment. This avoids passing a new argument through the
pipeline and keeps the `SiteAdapter.fetch_chapter_content/1` arity unchanged.

**Risk**: If a future RAPID URL scheme adds trailing slashes or query params, the last-
segment extraction breaks. Mitigation: the URL is constructed by `parse_chapter_list` in
the same adapter — both sides are co-located and change together.

### Decision 3: Versioned parsing in `parse_chapter_content`

**Chosen**: explicit format detection in `parse_chapter_content` with two private parsers:
- `parse_json_content/1` for PostgREST JSON (`[{"content":"..."}]`)
- `parse_html_content/1` for legacy HTML (`.chapter-content p` elements)

Detection: if `String.trim_leading(raw)` starts with `[`, use JSON parser; otherwise HTML.

**Why not just try JSON and fall back to HTML?** Explicit detection is more readable and
avoids masking real JSON parse errors as "must be HTML". Keeps the two paths fully
independent and easy to remove the legacy branch later.

**Why not store a version field in raw_data?** Would require changing how `FetchChapterContent`
wraps its output, touching the worker and the schema. Out of scope.

### Decision 4: `:auto` backend — fallback on 403/503/connection errors only

`get(:auto)` tries `:direct` then falls back to `:flaresolverr` on:
- `{:error, {:http_error, 403}}` — Cloudflare challenge
- `{:error, {:http_error, 503}}` — Cloudflare under-attack mode
- `{:error, _}` — connection error (DNS, timeout, etc.)

**Not** on 404 (resource absent), 401, 500, etc. — those are definitive responses that
FlareSolverr wouldn't change.

For RAPID, direct will always get a 403 (Cloudflare). `:auto` will always fall through to
FlareSolverr. The `:auto` backend is not an optimisation for RAPID; it is written for
future adapters (e.g. sites with no Cloudflare where direct works).

## Risks / Trade-offs

**[Risk] FlareSolverr still needed per chapter** — N chapter fetches = N FlareSolverr calls.
For a 200-chapter series this is 200 round-trips, each up to 60 s timeout.
→ Mitigation: `FetchChapterContent` already uses `max_attempts: 5` with Oban backoff; the
pipeline is async. Existing chapters are skipped by `SpawnChapterFetch`'s dedup check, so
re-scrapes only fetch missing chapters.

**[Risk] Chrome truncation on single-chapter content** — If one chapter's text is
exceptionally long, even a single `select=content` call could trigger truncation.
→ Mitigation: single-chapter responses are at most a few KB of plain text. The truncation
issue arose from hundreds of chapters' worth of text in one response. A single chapter
content field is not at risk.

**[Risk] Legacy HTML rows become untestable over time** — as the HTML path ages, tests for
it may bitrot.
→ Mitigation: the HTML fixture (`rapid_chapter_content.html`) is kept in test support.
Tests for v1 are explicitly labelled `# legacy v1` so future maintainers know they can
remove the branch once all legacy rows are gone.

## Migration Plan

No DB migration. Deploy is a standard release. The new `parse_chapter_content` is
backwards-compatible: existing rows parse as before (HTML path). New rows will be written
in JSON format and will parse via the JSON path.

Rollback: revert the release. Legacy rows are unaffected. Any in-flight `FetchChapterContent`
jobs running against the new code that stored JSON raw_data would need re-queuing after
rollback — acceptable risk given scraping is a manual trigger.
