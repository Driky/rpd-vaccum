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

---

## Bug Fixes — Round 7

### Bug G: Integration validation failures — cover binary, incomplete lineage, blank slug, stuck log viewer

Four separate bugs found during task 10.1 production validation.

---

**G1 — Cover binary rejected by `TEXT` column (`0x89` PNG magic byte)**

`FetchCover` fetches the cover image as raw bytes and stores them in `scrape_raw_results.raw_data`, which is declared `TEXT` in Postgres and `:string` in the Ecto schema. PNG binary starts with `\x89`, which is not valid UTF-8. PostgreSQL rejects the insert with `ERROR 22021 (character_not_in_repertoire)`. FetchCover retries five times and is discarded; the cover is never stored.

The URL itself is accessible (confirmed manually). The failure is purely a column-type mismatch.

**Fix (D14):** Migrate `raw_data` from `TEXT` to `BYTEA`. Update the Ecto field from `:string` to `:binary`. No encoding layer is needed: existing rows (JSON/text) are valid UTF-8 and the USING cast is lossless; `File.write/2` in `StoreCover` accepts binary without change; chapter content read back via `:binary` is still an Elixir binary (identical to `:string` for UTF-8 data). No changes to any reader of `raw_data` are required.

---

**G2 — Incomplete lineage recording breaks historical logs and pipeline status detection**

`scrape_job_lineage` is only populated by workers that explicitly call `Repo.insert_all("scrape_job_lineage", ...)`. Production inspection shows four workers skip this step:

| Worker | Enqueues | Lineage recorded? |
|---|---|---|
| `FetchSeriesMeta` | `ParseSeriesMeta` | ❌ |
| `FetchChapterList` | `ParseChapterList` | ❌ |
| `ParseSeriesMeta` | `StoreSeriesMeta` | ❌ |
| `ParseChapterList` | `SpawnChapterFetch` | ❌ |

Consequences:
- `load_job_logs/1` recursive CTE from the coordinator can only reach the coordinator's two direct children (FetchSeriesMeta, FetchChapterList). All other pipeline logs (FetchCover retries, SpawnChapterFetch, 56× StoreChapterContent) are absent from the historical view. They appear in real-time PubSub only.
- `pipeline_active?/1` checks `scrape_job_lineage WHERE parent_job_id = coordinator_id`. With no edges beyond depth 1, it reports `:idle` as soon as FetchSeriesMeta and FetchChapterList complete — even while 50+ chapter jobs are still running.

**Fix (D15):** Each of the four workers calls `record_lineage/2` (same helper already in `SpawnChapterFetch`) after enqueuing its child job. Additionally, update `pipeline_active?/1` to use the same recursive CTE as `load_job_logs/1` so it correctly reflects active state across the full tree. Introduce `pipeline_final_state/1` which queries all descendant states (via recursive CTE) and returns `:ok`, `:partial`, or `:error`.

---

**G3 — Trailing-slash URL yields blank slug → `MatchError` before any log**

`extract_slug/1` in `ScrapperLive`:

```elixir
"/novel/the-reincarnated-assassin-is-a-genius-swordsman/"
|> String.split("/")
# → ["", "novel", "the-reincarnated-assassin-is-a-genius-swordsman", ""]
|> List.last()
# → ""  ← trailing slash creates empty last segment
```

`ScrapeSeriesPage.perform/1` uses `slug_override || series_slug || default_slug(url)`. In Elixir, `""` is truthy (only `nil` and `false` are falsy), so `default_slug` is never called. `Catalog.upsert_series(%{slug: "", title: ""})` returns `{:error, changeset}`. The bare `{:ok, series} = ...` match raises `MatchError` before any `WorkerHelper.log` call. The log viewer shows nothing; the job retries five times (discarded).

**Fix (D16):**
- Fix `extract_slug/1` to reject empty segments: add `|> Enum.reject(&(&1 == ""))` before `List.last()`.
- Add a defensive guard in `ScrapeSeriesPage.perform/1`: treat `slug_override` as absent when it is `nil` or `""`. Use `if slug_override not in [nil, ""]`.
- Add `WorkerHelper.log(job_id, "info", "Starting scrape for #{series_url}", nil)` as the first statement in `ScrapeSeriesPage.perform/1` so the log viewer always shows at least one message, even when the job fails immediately.

---

**G4 — Log viewer stuck at `:running`; no pipeline completion broadcast**

The LiveView sets `scrape_status: :running` on job dispatch and only transitions to a done state on receiving `{:job_state, _, :completed | :discarded}` via PubSub. Two structural gaps prevent this event from arriving:

1. `WorkerHelper.broadcast_state/2` broadcasts only to `"scrape:job:<own_job_id>"`. The LiveView is subscribed to `"scrape:job:<coordinator_id>"`. No child worker's completion reaches the LiveView unless it IS the coordinator.

2. No pipeline worker calls `broadcast_state` at all — it is only used in `ImportPdfChapter`. The coordinator itself returns `:ok` within milliseconds without broadcasting anything, so no event ever reaches the LiveView regardless of timing.

Result: if `pipeline_active?` evaluates to `true` when the user opens `?job_id=N` (which it will when direct children are still in `available`/`executing` state), the page stays at `:running` indefinitely.

**Fix (D17):**
- Extend `WorkerHelper.broadcast_state/3` to accept an optional `coordinator_job_id`. When provided and different from `job_id`, also broadcast to `"scrape:job:<coordinator_job_id>"` — matching the dual-broadcast pattern already in `log/4`.
- All pipeline workers call `broadcast_state(job_id, :completed, coordinator_job_id)` on success and `broadcast_state(job_id, :discarded, coordinator_job_id)` on failure, before returning.
- The LiveView's `handle_info({:job_state, _, _}, socket)` re-evaluates `pipeline_active?` on every incoming state event. Only when `pipeline_active?` returns `false` does it call `pipeline_final_state/1` and assign the terminal status.

---

**G5 — Pipeline completion has three distinct states**

The current `{:done, :ok, msg}` / `{:done, :error, msg}` binary is insufficient. In practice the pipeline can:
- Complete with all jobs succeeded (e.g. chapters stored, cover stored)
- Complete with some jobs discarded (e.g. chapters stored but cover failed after 5 retries)
- Fail entirely (coordinator itself was discarded before spawning any children)

**Fix (D17, continued):** Three terminal states:

| State | Condition |
|---|---|
| `{:done, :ok, msg}` | All descendant jobs have state `completed` |
| `{:done, :partial, msg}` | Coordinator `completed`; ≥1 descendant `discarded` |
| `{:done, :error, msg}` | Coordinator itself `discarded` |

Determination is made by `pipeline_final_state/1` using the recursive descendant CTE, checking coordinator state first, then counting discarded descendants.

---

### Decisions — Round 7

**D14 — `raw_data` column type changed from `TEXT` to `BYTEA`**

Rationale: PNG and other binary artifacts cannot be stored in `TEXT`. `BYTEA` is the correct Postgres type for arbitrary bytes. The migration uses `USING raw_data::bytea` which is lossless for existing UTF-8 text rows.

**D15 — All intermediate workers record lineage; `pipeline_active?` made recursive**

Rationale: The lineage table must be a complete DAG from coordinator to leaf jobs for both historical log loading and pipeline status detection to work correctly. The recursive CTE already exists in `load_job_logs`; `pipeline_active?` needs the same traversal.

**D16 — `extract_slug` rejects empty path segments; `ScrapeSeriesPage` guards against blank slug**

Rationale: Elixir's `||` operator treats `""` as truthy. A blank slug_override must be treated as absent. Defence-in-depth: fix at both the source (LiveView helper) and the consumer (ScrapeSeriesPage). Initial log statement added so errors are always visible in the log viewer.

**D17 — `broadcast_state/3` extended; three-state pipeline completion**

Rationale: The LiveView has no mechanism to transition out of `:running` without PubSub events. Dual-broadcast matches the existing pattern in `log/4`. Re-checking `pipeline_active?` on every incoming event is correct for a fan-out pipeline where there is no single "last" job — the first event that arrives when the tree is empty triggers the transition.

---

## Bug Fixes — Round 8

### D18 — `HttpClient.post(:direct, url, body, opts)` added

**Decision:** Add a `post/3` clause to `HttpClient` for the `:direct` backend. Sends a `Req.post/2` request with the Chrome User-Agent header and the given body. Accepts the same `req_options` keyword as `get/3` for test injection.

**Rationale:** The Madara AJAX chapter list endpoint requires POST. `HttpClient` previously only supported GET. POST is needed for no other current adapter, but the addition is minimal and self-contained.

**Alternative considered:** Add a generic `:flaresolverr` POST path as well. Deferred: no current adapter routes Madara through FlareSolverr, and FlareSolverr's `request.get` command is sufficient for the RAPID use case.

### D19 — `Adapters.Madara.fetch_chapter_list/1` rewritten as single POST; `fetch_all_pages/3` removed

**Decision:** `fetch_chapter_list/1` constructs `ajax_url = String.trim_trailing(series_url, "/") <> "/ajax/chapters/"` and calls `HttpClient.post(:direct, ajax_url, "")`. No pagination loop.

**Rationale:** The Madara `/ajax/chapters/` endpoint is not paginated. It returns all chapters in a single HTML fragment on any POST request. The `?t=N` counter in `fetch_all_pages/3` was a cache-busting timestamp mistaken for a page index. The termination heuristic (body < 10 bytes) never fires because every response — including error pages — is well above 10 bytes. The result is an unbound loop that holds an Oban worker slot indefinitely.

**Alternative considered:** Keep the pagination loop but fix the termination condition (e.g. stop when the response contains no `li.wp-manga-chapter` elements). Rejected: more complex, still makes unnecessary extra requests, and doesn't address the GET vs POST issue.

### D20 — `parse_series_meta/1` prefers `data-src` over `src` for cover URL

**Decision:** `Floki.attribute("data-src") |> List.first()` is tried first. If nil or empty, fall back to `Floki.attribute("src") |> List.first()`.

**Rationale:** Madara sites lazy-load cover images via the standard `data-src` / `src` placeholder pattern. The existing fixture used a hand-crafted `src` attribute (never lazy), masking the production behaviour. The `dflazy.jpg` placeholder URL that was being fetched and stored as the series cover is a 1×1 pixel transparent GIF — not useful content.

### D21 — `ScrapeSeriesPage` passes `queue: adapter_module.fetch_queue()` at insert time

**Decision:** `FetchSeriesMeta.new(args, queue: adapter_module.fetch_queue())` and `FetchChapterList.new(args, queue: adapter_module.fetch_queue())`. Oban allows per-insert queue override via the second argument to `new/2`.

**Rationale:** `:rapid_fetch` (2 workers) and `:madara_fetch` (3 workers) serve different traffic patterns: RAPID jobs call FlareSolverr (slow, 90s timeout); Madara jobs call direct HTTP (fast, 30s timeout). Mixing them would cause fast Madara jobs to be delayed behind slow FlareSolverr calls. The adapter's `fetch_queue/0` already exists for exactly this purpose; `ScrapeSeriesPage` was not calling it.

## Open Questions

- None — all design decisions are resolved.
