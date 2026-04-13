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

## Open Questions

- None — all design decisions are resolved based on confirmed API behaviour.
