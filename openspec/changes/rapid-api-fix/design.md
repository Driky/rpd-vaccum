## Context

The Elixir scrapper was built assuming RAPID pages are served as static HTML that FlareSolverr can unlock. In production, RAPID's server detects FlareSolverr and returns a stripped page: `seriesIdFromAstro: null`, `allChaptersJson: "[]"`. This makes it impossible to scrape chapters via HTML parsing regardless of how the parser is written.

Browser investigation revealed RAPID is an Astro + Supabase application. The Supabase PostgREST API at `/api/db/rest/v1/` is publicly accessible with no authentication. It returns full series metadata, cover URLs, and chapter content (plain text) in a single request per resource — no Cloudflare challenge, no JS execution required.

Three additional display bugs were found in production: the Jobs page is always empty (wrong Oban worker name prefix), log lines appear doubled (double PubSub subscription), and cover images always 403 (cover URL not known at pipeline start, falls back to series page URL).

## Goals / Non-Goals

**Goals:**
- Fix Jobs page (worker prefix), doubled logs (subscription dedup), cover 403 (late-bind cover URL)
- Rewrite `Adapters.Rapid` to use the PostgREST API
- Make `free_at <= now` the chapter availability signal
- Skip the fetch/parse workers for RAPID chapters (content arrives with the chapter list)
- Trigger `FetchCover` from `StoreSeriesMeta` once the cover URL is known

**Non-Goals:**
- Changes to the Madara adapter or its pipeline
- Pagination of the chapter list API (all 197 chapters fit in one response)
- Authenticated access to PREMIUM chapters beyond the free window
- Changes to the `ScrapeSeriesPage` coordinator interface

## Decisions

### D1 — RAPID adapter calls PostgREST directly, no FlareSolverr

**Decision:** `fetch_series_meta/1` calls `/api/db/rest/v1/series?slug=eq.{slug}`. `fetch_chapter_list/1` calls `/api/db/rest/v1/chapters?series_id=eq.{uuid}&order=chapter_number.asc`. Both use `HttpClient.get(:direct, url)`.

**Rationale:** The API is unauthenticated and returns structured JSON — no HTML parsing, no Cloudflare bypass needed. FlareSolverr is unreliable for RAPID (bot-detected) and adds latency.

**Alternative considered:** Keep FlareSolverr, fix bot detection via session persistence. Rejected: fragile, requires ongoing maintenance, and the open API makes it unnecessary.

### D2 — `fetch_series_meta` fetches the series row; `fetch_chapter_list` fetches chapters using series UUID from args

**Decision:** `ScrapeSeriesPage` passes `series_url` to both `FetchSeriesMeta` and `FetchChapterList`. `FetchSeriesMeta` fetches `/api/db/rest/v1/series?slug=eq.{slug}` and stores the raw JSON (includes `id`). `FetchChapterList` receives the series UUID via job args (set by `StoreSeriesMeta` or derived from `parse_series_meta` result). To avoid a sequencing dependency, `FetchChapterList` extracts the slug from `series_url` and calls the series API itself to resolve the UUID, then fetches chapters.

**Alternative considered:** Two-phase: `FetchSeriesMeta` → `ParseSeriesMeta` → `FetchChapterList`. Rejected: adds latency and sequencing complexity. The chapter list can independently resolve the UUID from the slug.

**Simpler alternative adopted:** `FetchChapterList` derives the slug from `series_url` (last path segment), calls `/api/db/rest/v1/series?slug=eq.{slug}` to get the UUID, then calls `/api/db/rest/v1/chapters?series_id=eq.{uuid}`. One worker, two API calls, no dependency on `FetchSeriesMeta`.

### D3 — Chapter content stored directly by `SpawnChapterFetch` via `StoreChapterContent`

**Decision:** `parse_chapter_list` returns chapter maps that include a `content` key when content is present in the API response. `SpawnChapterFetch` detects the presence of `content` in each chapter map and enqueues `StoreChapterContent` directly, bypassing `FetchChapterContent` and `ParseChapterContent`.

**Rationale:** The fetch and parse steps are no-ops for RAPID — content is already plain text in the chapter list. Skipping them avoids unnecessary DB rows and queue pressure.

**Alternative considered:** Populate `scrape_raw_results` with the content from the list response, then run `ParseChapterContent` as a no-op passthrough. Rejected: pointless indirection that bloats the DB.

### D4 — `FetchCover` enqueued by `StoreSeriesMeta`, not `ScrapeSeriesPage`

**Decision:** `ScrapeSeriesPage` no longer enqueues `FetchCover`. Instead, `StoreSeriesMeta` enqueues `FetchCover` after storing the series, using the `cover_url` from the parsed data (absolute URL constructed from base URL + relative path).

**Rationale:** The cover URL is only known after `parse_series_meta` runs. Enqueuing upfront forces a fallback to `series_url` which 403s on Cloudflare-protected sites. Late-binding guarantees the correct URL is used.

**Impact:** `ScrapeSeriesPage` loses one direct child; `StoreSeriesMeta` gains a child enqueue. `scrape_job_lineage` records the relationship with `StoreSeriesMeta` as parent.

### D5 — Base URL extracted from `series_url`, passed through pipeline

**Decision:** The RAPID base URL (e.g. `https://t87p34ahr7i09lm.live`) is derived from `series_url` by taking the scheme + host. It is passed as `"base_url"` in job args through the pipeline wherever relative URLs need to be made absolute (cover URL, chapter URLs).

**Rationale:** Avoids hardcoding the domain, supporting any RAPID mirror URL.

### D6 — `free_at <= utc_now()` is the availability filter

**Decision:** `parse_chapter_list` filters chapters where `free_at` (parsed as UTC datetime) is less than or equal to the current UTC time, and `is_locked` (if present) is false or absent. `access_type == "FREE"` is ignored — it only reflects a static classification for the first ~10 permanently-free chapters and does not reflect time-based unlocks.

**Rationale:** Confirmed by browser inspection: chapter 145 (`access_type: "PREMIUM"`, `free_at: 2026-04-12T18:00`) was freely accessible; chapter 146 (`free_at: 2026-04-14T00:00`) was not. `free_at <= now` is the correct signal.

## Risks / Trade-offs

**[Risk] RAPID closes the unauthenticated API** → Mitigation: The adapter is isolated; if the API closes, revert to FlareSolverr + HTML path or a new approach. The `SiteAdapter` behaviour makes swapping easy.

**[Risk] Chapter list exceeds PostgREST default page size** → Mitigation: The current series has 197 chapters and `Content-Range: 0-196/197` confirms all fit in one response. If RAPID adds a server-side limit, add `Range` header or `limit`/`offset` pagination in `fetch_chapter_list`. Non-issue for now.

**[Risk] `StoreSeriesMeta` enqueuing `FetchCover` breaks the lineage graph** → Mitigation: `StoreSeriesMeta` records the lineage row (`parent: store_series_meta_job_id, child: fetch_cover_job_id`) so `JobsLive` child listing remains correct.

**[Risk] Skipping `FetchChapterContent`/`ParseChapterContent` breaks re-scrape idempotency** → Mitigation: `SpawnChapterFetch` already checks `scrape_raw_results` for existing rows before spawning. The content-present path writes to `scrape_raw_results` as well (with `raw_data = content`) to preserve the skip-if-exists logic on re-scrape.

## Migration Plan

1. Deploy new code — no DB schema changes required
2. Existing `scrape_raw_results` rows remain valid; re-scraping a series will skip already-stored chapters
3. No rollback complexity — the adapter change is self-contained; old FlareSolverr path for Madara is unchanged

---

## Round 2 — Bug Fix Decisions

### D7 — RAPID PostgREST API calls routed through FlareSolverr

**Decision:** `fetch_series_meta/1` and `fetch_chapter_list/1` use `HttpClient.get(:flaresolverr, ...)` instead of `:direct`. `fetch_cover/1` continues to use `:direct` (static asset CDN, not API).

**Rationale:** D1 assumed the PostgREST API was not Cloudflare-protected. Integration testing disproved this: Erlang's TLS fingerprint is rejected at the network layer with HTTP 403. FlareSolverr uses real Chromium, so its TLS fingerprint passes. The earlier HTML-scraping concern (RAPID returning a stripped page to FlareSolverr) does not apply to JSON API endpoints — if Cloudflare passes the request, the API returns JSON regardless of browser identity.

**Alternative considered:** Add `curl-impersonate` to Docker and create a new `:curl` backend. Rejected: FlareSolverr is already in the stack, already configured, and handles the Cloudflare check correctly. Adding curl-impersonate is additional Docker complexity for the same outcome.

### D8 — FlareSolverr backend extended to forward custom headers

**Decision:** `HttpClient.get(:flaresolverr, url, opts)` reads `opts[:req_options][:headers]` (a list of `{name, value}` tuples) and, when non-empty, includes them as a `"headers"` map in the FlareSolverr JSON payload. Empty/absent headers omit the key.

**Rationale:** The RAPID adapter needs to pass `apikey: anon_placeholder` through the proxied request. FlareSolverr's `request.get` API supports a `headers` field. Without forwarding, the header is silently dropped.

### D9 — PDF extraction via `pdftotext` (poppler-utils)

**Decision:** `PdfExtractor.Pdftotext` calls `pdftotext <path> -` (stdout mode). `poppler-utils` is added to the Dockerfile runtime `apt-get install`. Config switches from `Pymupdf` to `Pdftotext`.

**Rationale:** The Python scrapper that `Pymupdf` depended on no longer exists. No mature pure-Elixir PDF text extraction library exists. `pdftotext` is the most reliable, battle-tested extractor for text-based PDFs (the typical format of webnovel chapter files). The Rustler/NIF approach was considered but deferred as overkill for the use case.

### D10 — PDF import runs as an Oban job (`Workers.ImportPdfChapter`)

**Decision:** On upload form submit, `SeriesManagementLive` copies the LiveView temp file to a stable temp path, enqueues `ImportPdfChapter`, and subscribes to `"scrape:job:<id>"`. The job extracts text, stores the chapter, and uses `WorkerHelper.log` + `broadcast_state` for observability. The modal transitions from the upload form to a live log view. Batch upload is deferred.

**Rationale:** The previous sync-in-LiveView approach had no retry, no observability, and would block the LiveView process for large PDFs. Oban provides retry semantics and the existing `WorkerHelper` pattern gives free log streaming without additional infrastructure. The full-async (no preview) UX matches the user's stated preference.

**Alternative considered:** Keep the preview step; move only the final storage to a job. Rejected by user preference in favour of simpler full-async flow.

### D11 — Temp file lifecycle for PDF upload

**Decision:** `consume_uploaded_entries` copies the LiveView temp file to `System.tmp_dir!/0 <> "/rpd_pdf_<unique_int>.pdf"` within the callback (before Phoenix cleans up the upload temp). The Oban job deletes this file after processing (success or error).

**Rationale:** Phoenix cleans up upload temp files after `consume_uploaded_entries` returns. The job must have access to the file at run time, so a copy is needed. A `System.tmp_dir!` path is sufficient — no persistent storage required, and no user-visible path is exposed.

### D12 — HTML entity decoding and head block stripping moved to `preprocess_html`

**Decision:** Decode `&#160;` and `&nbsp;` to regular space, strip `<!DOCTYPE...>`, and strip the full `<head>.*?<\/head>` block (including embedded `<style>`) inside `preprocess_html/1`, before any tag-level stripping or parsing. Remove the dead `<head>.*?<\/head>` step that was in `split_title_and_body/1`.

**Rationale:** The original code called `String.replace(~r/<\/?(html|body|head|title)[^>]*>/i, "")` before `String.replace(~r/<head>.*?<\/head>/si, "")`. The first call stripped the `<head>` and `</head>` open/close tags, leaving the CSS content between them intact; the second call then found no `<head>` marker to match — a silent no-op. Moving the block strip to `preprocess_html` (which runs first, before `split_title_and_body`) guarantees CSS never reaches `html_to_chunks`.

HTML entity decoding is placed at the very start of `preprocess_html` so that `&#160;` → ` ` applies uniformly to both the title extraction and the body tokenisation, ensuring TSV word-matching works correctly on words that `pdftohtml` joined with non-breaking spaces.

**Alternative considered:** Decode entities only in the title after `strip_tags`. Rejected: body tokenisation also needs plain spaces; a single early decode is simpler and covers both cases.

### D13 — `parse_tsv` updated for 12-column pdftotext format; `preprocess_html` extended for `<br/>` and all numeric entities

**Decision:** Update `parse_tsv/1` to match 12-column pdftotext TSV (add `_blk` for `block_num` between `par_num` and `line_num`). Use `Float.parse` for `top` and `height` (pdftotext outputs decimal floats, not integers). Extend `preprocess_html/1` with: `String.replace(~r/<br\s*\/?>/, "")` (placed after CSS/DOCTYPE strip), and `String.replace(~r/&#(\d+);/, ...)` for a general numeric entity decode (placed after the explicit `&#160;` → space step). Update the `tsv_word/7` test helper to produce 12-column rows.

**Rationale:** Integration testing with Chapter 34 confirmed pdftotext (poppler on the production system) outputs 12 columns including `block_num`. The original 11-column pattern silently discarded every word row — `line_groups` was always empty, paragraph detection never ran, and `build_content([], chunks)` dumped all HTML tokens as-is. `Float.parse` is required because coordinates such as `95.62` and `29.25` are rejected by `String.to_integer`. The `<br/>` strip is defence-in-depth: once TSV works, `br/>` chunks are naturally discarded by the TSV-driven loop (they never match a TSV word), but pre-stripping eliminates noise from the chunk queue entirely. The general `&#NNN;` decoder replaces all numeric entities in one pass. It is placed after the explicit `&#160;` → ` ` step so non-breaking spaces are still normalised to plain ASCII spaces (not left as U+00A0). D12 only decoded `&#160;`/`&nbsp;`; D13 extends this to the full numeric entity range, which is required for dialogue quotes (`&#34;`), apostrophes (`&#39;`), smart quotes (`&#8220;`, `&#8221;`) and punctuation (`&#8212;`).

**Alternative considered:** Handle a curated list of known entities (`&#34;`, `&#39;`, `&#8220;`, etc.). Rejected: a single general decoder is simpler, handles any entity pdftohtml might emit, and has no downside for chapter text content.

## Open Questions

- None — all design decisions are resolved.
