## Why

The Elixir scrapper is broken in production: the Jobs page shows no jobs, log lines appear doubled in the UI, cover images always fail with 403, and RAPID series yield 0 chapters. The root cause of the chapter problem is that FlareSolverr is bot-detected by RAPID's server, which returns a stripped page with no chapter data. Investigation revealed that RAPID runs on Supabase with an unauthenticated PostgREST API that returns full series metadata and chapter content directly — making FlareSolverr unnecessary for RAPID entirely.

## What Changes

- **Fix**: `JobsLive` worker prefix corrected from `"Elixir.RpdReader.Scrapper.Workers."` to `"RpdReader.Scrapper.Workers."` so the Jobs page lists Oban jobs
- **Fix**: `ScrapperLive` double PubSub subscription removed — `handle_params` owns the subscription; `handle_event` callbacks no longer subscribe
- **Fix**: Cover fetch 403 eliminated — cover URL now comes from the RAPID API response and is triggered by `StoreSeriesMeta`, not hardcoded to `series_url` in `ScrapeSeriesPage`
- **Rewrite**: `Adapters.Rapid` replaced — uses RAPID's unauthenticated Supabase PostgREST API (`/api/db/rest/v1/series` and `/api/db/rest/v1/chapters`) via `:direct` HTTP; no FlareSolverr
- **Change**: Free chapter detection uses `free_at <= now` instead of `access_type == "FREE"` (the static flag only covers the first ~10 chapters; `free_at` is the real availability signal)
- **Change**: Chapter content comes directly from the API (`content` field is plain text); `FetchChapterContent` and `ParseChapterContent` workers are skipped for RAPID — `SpawnChapterFetch` stores content directly via `StoreChapterContent`
- **Change**: `FetchCover` is enqueued by `StoreSeriesMeta` (after meta is parsed and cover URL is known), not by `ScrapeSeriesPage` upfront
- **Change**: Series base URL passed through the pipeline to resolve relative cover and chapter URLs to absolute

## Capabilities

### New Capabilities

- `rapid-api-adapter`: RAPID adapter using the Supabase PostgREST API — series metadata and full chapter content fetched via unauthenticated REST, free-window detection via `free_at`, cover URL from API response

### Modified Capabilities

- `elixir-site-adapters`: `fetch_series_meta` and `fetch_chapter_list` for RAPID now call REST API endpoints; `parse_series_meta` parses JSON (not HTML); `parse_chapter_list` parses JSON chapter array with `free_at` filter and includes `content`; `fetch_cover` receives an absolute URL from the pipeline
- `job-based-scrapping`: `ScrapeSeriesPage` no longer enqueues `FetchCover` upfront; `StoreSeriesMeta` enqueues `FetchCover` with extracted cover URL; `SpawnChapterFetch` can store content directly when present in the parsed chapter map (skipping fetch/parse workers)
- `scrape-observability`: `JobsLive` worker prefix fixed; `ScrapperLive` subscription deduplication

## Impact

- `lib/rpd_reader/scrapper/adapters/rapid.ex` — full rewrite
- `lib/rpd_reader/scrapper/workers/scrape_series_page.ex` — remove upfront `FetchCover` enqueue
- `lib/rpd_reader/scrapper/workers/store_series_meta.ex` — enqueue `FetchCover` with cover URL
- `lib/rpd_reader/scrapper/workers/spawn_chapter_fetch.ex` — direct-store path when content present
- `lib/rpd_reader_web/live/jobs_live.ex` — fix worker prefix constant
- `lib/rpd_reader_web/live/scrapper_live.ex` — remove duplicate subscriptions
- Tests updated for all modified modules
- No dependency changes; no DB schema changes; no breaking API changes

---

## Bug Fixes — Round 2

### Bug A: RAPID PostgREST API still returns 403

Integration testing revealed that Cloudflare blocks Erlang/Req HTTP requests to the RAPID PostgREST API endpoints (`/api/db/rest/v1/series`, `/api/db/rest/v1/chapters`) with HTTP 403. The `apikey: anon_placeholder` header is correct — the block is at the TLS layer: Erlang's `:ssl` stack produces a non-browser JA3 fingerprint that Cloudflare's bot detection rejects before the request reaches the application.

**Fix**: Route `fetch_series_meta` and `fetch_chapter_list` through the `:flaresolverr` backend (FlareSolverr uses real Chromium — its TLS fingerprint passes Cloudflare detection). The `HttpClient.get(:flaresolverr, ...)` backend is extended to forward custom headers from `req_options` into the FlareSolverr JSON payload (needed to pass `apikey: anon_placeholder` through the proxied request).

### Bug B: PDF chapter import broken; import not integrated into job pipeline

`PdfExtractor.Pymupdf` called the Python `scrapper` CLI (`scrapper pdf-extract`). The Python scrapper was removed as part of the Elixir rewrite, leaving PDF import permanently broken: every upload crashes the LiveView process with `RuntimeError: Neither 'scrapper' nor 'uv' found in PATH`, and the chapter is never stored.

Additionally, PDF import was never integrated into the Oban job pipeline — extraction and storage ran synchronously in the LiveView process with no observability, no retry, and no presence in the jobs UI.

**Fix**:
- Replace `Pymupdf` with a new `PdfExtractor.Pdftotext` module calling the `pdftotext` system command. `poppler-utils` is added to the Dockerfile runtime stage.
- Introduce a new Oban worker `Workers.ImportPdfChapter`: extracts text via `PdfImporter`, stores or replaces the chapter via `Catalog`, logs each step with `WorkerHelper.log`, and broadcasts job state on completion.
- Update `SeriesManagementLive`: the upload modal now collects file + chapter number and enqueues the job immediately on submit (no preview step). The modal transitions to a live log viewer (subscribed to `"scrape:job:<id>"` via PubSub) and shows a Close button when the job completes or fails. The series card refreshes automatically on success.
- Batch PDF upload (multiple files → sequential jobs) is deferred to a future change.

### New Capabilities

- `pdf-import-job`: Oban worker `Workers.ImportPdfChapter` for async PDF chapter import with job logging and state broadcasts

### Additional Modified Capabilities

- `rapid-api-adapter`: `fetch_series_meta` and `fetch_chapter_list` now use `:flaresolverr` backend instead of `:direct`; `HttpClient` FlareSolverr backend extended to forward custom request headers
- `series-management`: Upload modal redesigned for async flow — form step → job log view; `SeriesManagementLive` subscribes to job PubSub channel and handles log + state events inline
- `pdf-import`: `PdfExtractor.Pymupdf` replaced by `PdfExtractor.Pdftotext`; `config.exs` updated

### Additional Impact

- `lib/rpd_reader/scrapper/http_client.ex` — forward `req_options[:headers]` to FlareSolverr payload
- `lib/rpd_reader/scrapper/adapters/rapid.ex` — change `fetch_series_meta` + `fetch_chapter_list` to `:flaresolverr` backend
- `lib/rpd_reader/pdf_extractor/pdftotext.ex` (new) — pdftotext-based extractor
- `lib/rpd_reader/scrapper/workers/import_pdf_chapter.ex` (new) — Oban worker
- `lib/rpd_reader_web/live/series_management_live.ex` — async upload flow + PubSub log viewer
- `reader/config/config.exs` — switch `pdf_extractor` to `Pdftotext`
- `Dockerfile` — add `poppler-utils` to runtime `apt-get install`

---

## Bug Fixes — Round 3

### Bug C: PDF chapter formatting — paragraph breaks lost, bold/italic styling discarded

Integration testing revealed that the rendered chapter text appears as one unbroken wall of text with no paragraph separation. Root cause: `pdftotext` collapses all PDF paragraph spacing within a page into single newlines, and the `Standard` processor relies on blank lines to detect paragraph boundaries — which never appear within a page. Additionally, the form feed character `\f` that `pdftotext` injects at page boundaries attaches directly to the first word of the following page, appearing as garbage. All font styling (bold section headers, italic voice/thought text) is discarded entirely.

Investigation of the raw extraction output confirmed:
- Within a page, paragraph breaks in the PDF correspond to a y-coordinate gap of ≈33.75 pt between consecutive lines (vs normal line spacing of ≈16.5 pt; line height = 29.25 pt). The rule `gap > line_height` reliably identifies all paragraph breaks.
- `poppler-utils` (already in the Docker runtime image) provides `pdftohtml` which emits HTML with `<b>` (bold), `<i>` (italic), and `<hr/>` (page breaks) — no additional dependencies required.
- Examples from Chapter 34: title bold, "Realm Matriarch" system notification headers bold, psionic voice lines italic.

**Fix**:
- New `PdfExtractor.Pdftohtml`: runs `pdftohtml -noframes -stdout path` (for HTML with styling) and `pdftotext -tsv path -` (for per-line y-coordinates), returns `{:ok, %{html: html, tsv: tsv}}`.
- New `PdfProcessor.HtmlAware`: parses pdftohtml HTML for text and inline styling; uses TSV y-coordinates to detect paragraph breaks (gap > line_height → `\n\n`, otherwise space); converts `<b>` → `**...**`, `<i>` → `*...*`; strips `<hr/>`, `<a name=N>` anchors, and `\f` chars; preserves `•` bullets; reconstructs clean Markdown with proper paragraph structure.
- `PdfExtractor` behaviour `@callback` updated to `{:ok, term()} | {:error, term()}` to allow structured return data alongside the existing plain-text extractors.
- Config switched from `Pdftotext` to `Pdftohtml` extractor and from `Standard` to `HtmlAware` processor.

### Additional Modified Capabilities (Bug C)

- `pdf-import`: `PdfExtractor.Pdftohtml` replaces `PdfExtractor.Pdftotext` as default extractor; `PdfProcessor.HtmlAware` replaces `PdfProcessor.Standard` as default processor; `PdfExtractor` behaviour updated to accept structured return data; chapter formatting now preserves paragraph breaks, bold system-notification headers, and italic voice/thought lines

### Additional Impact (Bug C)

- `lib/rpd_reader/pdf_extractor.ex` — update `@callback` return type to `{:ok, term()} | {:error, term()}`
- `lib/rpd_reader/pdf_extractor/pdftohtml.ex` (new) — runs `pdftohtml -noframes -stdout` + `pdftotext -tsv`, returns `{:ok, %{html: html, tsv: tsv}}`
- `lib/rpd_reader/pdf_processor/html_aware.ex` (new) — HTML + TSV parser producing Markdown with paragraphs and inline styling
- `lib/rpd_reader/pdf_importer.ex` — typespec updated to accept `term()` from extractor
- `reader/config/config.exs` — switch `pdf_extractor` to `Pdftohtml`, `pdf_processor` to `HtmlAware`

---

## Bug Fixes — Round 4

### Bug D: PDF content polluted by CSS/DOCTYPE; HTML entities not decoded

Integration testing revealed two bugs in `PdfProcessor.HtmlAware`:

1. **Dead `<head>` block removal.** `split_title_and_body` strips `<head>` and `</head>` open/close tags first, then tries `<head>.*?<\/head>` to remove the head block — but the marker tag is already gone, so the CSS inside `<style>` leaks completely into the body.

2. **`<!DOCTYPE html>` not stripped.** The structural-tag regex (`<\/?(html|body|head|title)[^>]*>`) does not match `<!DOCTYPE html>` (`!DOCTYPE` is not one of the listed names), so it passes through unchanged.

Combined effect: `html_to_chunks/1`'s `[^<]+` arm captures the CSS text, meta-tag attribute text, and DOCTYPE fragment as plain-text tokens. These are stored in `content` and Earmark HTML-escapes them on output, making the chapter page render raw pdftohtml source instead of chapter text.

3. **HTML entities not decoded.** `pdftohtml` encodes non-breaking spaces as `&#160;` (and sometimes `&nbsp;`). These are left as literal text throughout:
   - In the title: stored and rendered as `Chapter&#160;34` (Phoenix auto-escapes `&` → `&amp;`; browser double-decodes to literal `&#160;`).
   - In body text: `Sal&#160;moved` is a single token that never matches the TSV word pair `["Sal", "moved"]`, degrading word-matching accuracy.

**Fix**:
- In `preprocess_html`: decode `&#160;` and `&nbsp;` to regular space before any parsing; strip `<!DOCTYPE...>` and `<head>.*?<\/head>` (the full block including CSS) before any tag-level stripping.
- In `split_title_and_body`: remove the now-dead `<head>.*?<\/head>` step (already handled in `preprocess_html`). Keep structural tag stripping for remaining `<html>`, `<body>` etc. open/close tags.
- Chapters imported with the broken processor must be re-uploaded to get clean content.

### Additional Modified Capabilities (Bug D)

- `pdf-import`: `PdfProcessor.HtmlAware` corrected — CSS/DOCTYPE no longer pollutes chapter content; HTML entities decoded to plain spaces in both title and body; TSV word-matching accuracy restored

### Additional Impact (Bug D)

- `lib/rpd_reader/pdf_processor/html_aware.ex` — fix `preprocess_html` (entity decode + head block stripping); remove dead step from `split_title_and_body`

---

## Bug Fixes — Round 5

### Bug E: TSV parsing broken + `<br/>` leak + remaining numeric HTML entities

Integration testing (Chapter 34 PDF) revealed three additional bugs in `PdfProcessor.HtmlAware`:

1. **`parse_tsv/1` wrong column count.** The `pdftotext -tsv` output on the production system (poppler 0.86+) includes a `block_num` column between `par_num` and `line_num`, giving 12 columns total. `parse_tsv` was written for an 11-column format. The pattern match silently fails for every word row, so `line_groups` is always empty — `build_content([], chunks)` is always called, and the TSV-driven paragraph detection never runs for real PDFs. The existing tests also use 11-column TSV, so they exercise the wrong code path.

2. **`parse_tsv/1` integer parsing on float coordinates.** `pdftotext -tsv` outputs `top` and `height` as decimal floats (e.g. `95.62`, `29.25`). `String.to_integer` raises on these. Bug 1 currently masks this crash, but the fix must switch to `Float.parse`.

3. **`<br/>` leak.** `pdftohtml` inserts `<br/>` after every PDF line. `preprocess_html` does not strip these. Because bug 1 makes `line_groups` empty, `build_content([], chunks)` dumps all chunks — including `{["br/>"], "br/>"}` (the `<` is skipped; `br/>` is matched by the plain-text arm). Stored in Markdown and rendered by Earmark, the bare `>` is HTML-escaped to `&gt;`, producing visible `br/&gt;` after every sentence in the reader.

4. **Remaining numeric HTML entities not decoded.** `pdftohtml` encodes `"` as `&#34;` (and other punctuation similarly). The Bug D fix decoded only `&#160;`/`&nbsp;`. `&#34;` and similar remain literal, causing two problems: (a) bold/italic spans starting with `&#34;` (e.g. `<b>&#34;Why...</b>`) never match the TSV word `"Why` → bold formatting is dropped on all quoted dialogue; (b) entities that reach stored Markdown are `&amp;`-escaped by Earmark, surfacing as `&amp;#34;` in the browser.

**Fix**:
- Update `parse_tsv/1` to 12-column pattern (add `_blk` for `block_num`) and use `Float.parse` for `top`/`height`.
- Extend `preprocess_html/1`: add `String.replace(~r/<br\s*\/?>/, "")` (after the CSS/DOCTYPE strip steps); add a general `String.replace(~r/&#(\d+);/, ...)` pass that decodes all numeric entities (`&#34;` → `"`, `&#39;` → `'`, `&#8220;`/`&#8221;` → `""`/`""`, `&#8212;` → `—`, etc.), placed after the explicit `&#160;` → space step.
- Update the `tsv_word/7` test helper to produce 12-column rows (add `block_num = 0`), ensuring all existing HtmlAware tests exercise the real TSV-driven assembly path.

### Additional Modified Capabilities (Bug E)

- `pdf-import`: `PdfProcessor.HtmlAware` corrected for real pdftotext output — `parse_tsv/1` handles 12-column format with float coordinates; `preprocess_html/1` strips `<br/>` tags and decodes all numeric HTML entities; test helper updated to match real pdftotext format

### Additional Impact (Bug E)

- `lib/rpd_reader/pdf_processor/html_aware.ex` — fix `parse_tsv` column pattern + `Float.parse`; extend `preprocess_html` with `<br/>` strip + `&#NNN;` decode
- `test/rpd_reader/pdf_processor_html_aware_test.exs` — update `tsv_word` helper to 12 columns; add failing tests before fix

---

## Bug Fixes — Round 6

### Bug F: Notification block structure lost — bullets fused with header; italic voice fused with notification header

Integration testing with real `pdftohtml`/`pdftotext -tsv` output (Chapter 34 PDF) confirmed two structural rendering problems in `PdfProcessor.HtmlAware`:

**Sub-problem 1 — Bullets fused with header.** System notification blocks (bold header + bullet list) render as a single run-on paragraph: `**Realm Matriarch** • [Adept] Switcher remnants... • Pinnacle Abilities... • Claimed Abilities...`. Root cause: within a notification block, consecutive lines have a vertical gap of ≈16.5 pt between `top` values, identical to the spacing of normal prose line-wrapping. The threshold test `top - prev_top > prev_height` evaluates to `16.5 > 29.25 = false` for every notification line, so they are all joined with a space.

**Sub-problem 2 — Italic voice fused with notification header.** The psionic-voice/thought line that precedes a notification block (e.g. `*Why aren't you listening to me?*`) shares the same 16.5 pt line gap with the following bold header, so both end up in the same paragraph: `*Why aren't you listening to me?* **Realm Matriarch** • ...`.

**Evidence from real tool output** (`pdftotext -tsv`, poppler 0.86): all body text, notification block headers, and bullet lines share `height = 29.25`. Normal prose continuation and notification internal lines alike have `top` deltas of 16.5–17.25 pt (< 29.25 → space). Only paragraph boundaries produce a 33.75 pt gap (> 29.25 → `\n\n`). The TSV gap method correctly identifies the notification block as a whole paragraph (separated from surrounding prose by 33.75 pt gaps), but cannot distinguish notification internal lines from prose wrapping.

The existing test `"preserves • bullet characters"` used `top=115, height=14` for the second bullet (gap=15 > 14 → falsely triggers a break) instead of real-world tight spacing. It gave false confidence that bullets were being separated.

**Fix**:

**Phase 1 — `split_bullet_lines/1`**: After `build_content`, replace ` • ` (space + bullet + space, also matching a leading-`•` with no preceding space) with `\n\n• ` via `String.replace(content, ~r/ ?• /, "\n\n• ")`. The `•` character appears exclusively in system-notification bullet lists in these novels; it is a reliable semantic marker. Each bullet item and the preceding bold header become separate Markdown paragraphs. Applied before `String.trim()` in `do_process/2`.

**Phase 2 — `split_italic_notification_headers/1`**: After Phase 1, replace `*italic sentence ending with sentence-terminal punctuation* **bold` with a paragraph break between them via `String.replace(content, ~r/(\*[^*\n]+[?!.]\*)\s+(\*\*)/, "\\1\n\n\\2")`. This targets psionic-voice / thought lines whose `<br/>` in the pdftohtml output is adjacent to the notification header's `<b>` tag, but whose 16.5 pt TSV gap prevents the gap-based detector from firing.

**Fixture**: The raw `pdftohtml -noframes -stdout` and `pdftotext -tsv` outputs for Chapter 34 are saved as `reader/test/fixtures/chapter_34_pdftohtml.html` and `reader/test/fixtures/chapter_34_pdftotext.tsv`. A fixture-based integration test runs the full `HtmlAware.process/1` pipeline on these real outputs and asserts correct notification block structure. Fixture tests complement (not replace) focused unit tests: unit tests pin individual behaviours with minimal synthetic inputs; fixture tests catch false-confidence failures arising from hand-crafted inputs that don't match real tool output (like the `gap=15 > 14` bullet test).

### Additional Modified Capabilities (Bug F)

- `pdf-import`: `PdfProcessor.HtmlAware` extended with `split_bullet_lines/1` and `split_italic_notification_headers/1` post-processing steps; system notification blocks now render with each bullet item as a separate paragraph; italic psionic voice lines are separated from notification headers; fixture-based integration test added covering real pdftohtml + TSV output

### Additional Impact (Bug F)

- `lib/rpd_reader/pdf_processor/html_aware.ex` — add `split_bullet_lines/1` + `split_italic_notification_headers/1`; call both from `do_process/2` after `build_content`, before `String.trim()`
- `test/rpd_reader/pdf_processor_html_aware_test.exs` — fix existing `"preserves • bullet characters"` test to use realistic tight TSV spacing (gap ≤ height); add unit tests for Phase 1 (bullet separation) and Phase 2 (italic+header separation); add fixture-based integration test
- `reader/test/fixtures/chapter_34_pdftohtml.html` (new) — raw `pdftohtml -noframes -stdout` output for Chapter 34
- `reader/test/fixtures/chapter_34_pdftotext.tsv` (new) — raw `pdftotext -tsv` output for Chapter 34

---

## Bug Fixes — Round 7

### Bugs G1–G5: Scrapper pipeline validation failures

Production validation (task 10.1) revealed four bugs in the scrapper pipeline and its log viewer.

**G1 — Cover binary stored in `TEXT` column, rejected by PostgreSQL.**
`FetchCover` fetches PNG bytes; `scrape_raw_results.raw_data` is `TEXT`. PostgreSQL rejects `0x89` (PNG magic byte) as invalid UTF-8 (`ERROR 22021`). Cover is discarded after 5 retries. Fix: migrate `raw_data` to `BYTEA`; update Ecto field to `:binary`. Lossless for existing rows.

**G2 — Incomplete lineage breaks historical logs and pipeline status detection.**
Four workers (`FetchSeriesMeta`, `FetchChapterList`, `ParseSeriesMeta`, `ParseChapterList`) enqueue child jobs without recording a lineage edge. The recursive CTE in `load_job_logs` dead-ends at depth 1 — historical logs show only 4 entries; all FetchCover, SpawnChapterFetch, and StoreChapterContent logs are invisible on reload. `pipeline_active?` has the same blindspot: it reports `:idle` as soon as direct children complete, while 50+ chapter jobs are still running. Fix: add `record_lineage/2` call in each of the four workers; make `pipeline_active?` use the recursive CTE.

**G3 — Trailing-slash URL yields blank slug → `MatchError` before any log.**
`extract_slug/1` splits the URL path on `/` and takes `List.last()` — a trailing slash puts `""` at the end. Elixir's `||` treats `""` as truthy, so `ScrapeSeriesPage` passes `slug: ""` to `Catalog.upsert_series`, which returns `{:error, changeset}`. The bare `{:ok, series} =` match raises before any log message. The job retries 5 times, all silently. Fix: filter empty segments in `extract_slug/1`; guard blank `slug_override` in `ScrapeSeriesPage`; add an initial log message before any failure point.

**G4 — Log viewer stuck at `:running`.**
`WorkerHelper.broadcast_state/2` only broadcasts to the worker's own PubSub topic. The LiveView is subscribed to the coordinator's topic. No pipeline worker calls `broadcast_state` at all. Result: once `pipeline_active?` evaluates to `true` on page load, the viewer stays at `:running` forever — no event arrives to trigger a transition. Fix: extend `broadcast_state/3` to dual-broadcast to the coordinator's topic (matching the `log/4` pattern); add `broadcast_state` calls to all pipeline workers at completion/discard; update the LiveView to re-check `pipeline_active?` on every incoming state event and transition only when the tree is idle.

**G5 — Pipeline completion modelled as binary; three states required.**
A pipeline can fully succeed, partially succeed (some jobs discarded, e.g. cover failed), or fully fail (coordinator discarded). Fix: introduce `pipeline_final_state/1` returning `:ok`, `:partial`, or `:error` via descendant state query; update `ScrapperLive` terminal states to `{:done, :ok, msg}`, `{:done, :partial, msg}`, `{:done, :error, msg}`.

### Additional Modified Capabilities (Bugs G1–G5)

- `scrape-observability`: `ScrapperLive` log viewer now correctly loads historical logs for the full pipeline, transitions to one of three terminal states, and never gets stuck at `:running`
- `job-based-scrapping`: cover storage fixed; all workers emit state broadcasts; full lineage graph recorded

### Additional Impact (Bugs G1–G5)

- `priv/repo/migrations/<ts>_alter_raw_data_to_bytea.exs` (new) — `ALTER TABLE scrape_raw_results ALTER COLUMN raw_data TYPE BYTEA USING raw_data::bytea`
- `lib/rpd_reader/scrapper/schemas/scrape_raw_result.ex` — `field(:raw_data, :binary)`
- `lib/rpd_reader/scrapper/worker_helper.ex` — `broadcast_state/3` extended with `coordinator_job_id`
- `lib/rpd_reader/scrapper/workers/fetch_series_meta.ex` — add `record_lineage` + `broadcast_state`
- `lib/rpd_reader/scrapper/workers/fetch_chapter_list.ex` — add `record_lineage` + `broadcast_state`
- `lib/rpd_reader/scrapper/workers/parse_series_meta.ex` — add `record_lineage` + `broadcast_state`
- `lib/rpd_reader/scrapper/workers/parse_chapter_list.ex` — add `record_lineage` + `broadcast_state`
- `lib/rpd_reader/scrapper/workers/store_series_meta.ex` — add `broadcast_state`
- `lib/rpd_reader/scrapper/workers/spawn_chapter_fetch.ex` — add `broadcast_state`
- `lib/rpd_reader/scrapper/workers/store_chapter_content.ex` — add `broadcast_state`
- `lib/rpd_reader/scrapper/workers/fetch_cover.ex` — add `broadcast_state`
- `lib/rpd_reader/scrapper/workers/store_cover.ex` — add `broadcast_state`
- `lib/rpd_reader_web/live/scrapper_live.ex` — fix `extract_slug/1`; `pipeline_active?` recursive; add `pipeline_final_state/1`; three-state `handle_info`

---

## Bug Fixes — Round 8

### Bugs H1–H3: Madara adapter — infinite loop, wrong cover, wrong queue

Production testing against `webnoveltranslations.com` (a Madara-theme site) revealed three bugs.

**H1 — `fetch_chapter_list` infinite loop.**
`fetch_all_pages/3` makes GET requests to `{ajax_url}?t=N` and continues as long as the response exceeds 10 bytes. The Madara `/ajax/chapters/` endpoint returns the full chapter list HTML on every request regardless of the `t` parameter (which is a cache-busting timestamp, not a page index). Every response is >> 10 bytes, so the loop never terminates. The Oban job stays in `executing` state indefinitely with no timeout. Fix: replace `fetch_all_pages/3` with a single POST to `{series_url}ajax/chapters/` — the standard Madara AJAX endpoint returns all chapters in one response. `HttpClient.post(:direct, ...)` is added to support this.

**H2 — `parse_series_meta` extracts lazy-load placeholder cover URL.**
`parse_series_meta/1` reads `.summary_image img[src]`. Real Madara sites lazy-load cover images: `src` holds the placeholder (`/wp-content/themes/madara/images/dflazy.jpg`); the real cover URL is in `data-src`. The test fixture used a hand-crafted `<img src="actual.jpg">` which masked this. Fix: try `data-src` first, fall back to `src`.

**H3 — Madara fetch jobs run in `:rapid_fetch` queue.**
`FetchSeriesMeta` and `FetchChapterList` workers hardcode `queue: :rapid_fetch`. `AdapterRegistry.for_url/1` and `adapter_module.fetch_queue/0` exist but `ScrapeSeriesPage` never passes a queue override when inserting child jobs. Madara fetch jobs (direct HTTP, concurrency 3) compete in the `:rapid_fetch` queue alongside RAPID jobs (FlareSolverr, concurrency 2). Fix: `ScrapeSeriesPage` passes `queue: adapter_module.fetch_queue()` to `FetchSeriesMeta.new/2` and `FetchChapterList.new/2` via Oban's insert-time queue override.

### Additional Modified Capabilities (Bugs H1–H3)

- `elixir-site-adapters`: Madara `fetch_chapter_list` uses single POST; `parse_series_meta` prefers `data-src` for cover URL
- `job-based-scrapping`: `ScrapeSeriesPage` routes fetch jobs to the adapter's configured queue

### Additional Impact (Bugs H1–H3)

- `lib/rpd_reader/scrapper/http_client.ex` — add `post(:direct, url, body, opts \\ [])`
- `lib/rpd_reader/scrapper/adapters/madara.ex` — replace `fetch_all_pages/3` with single `HttpClient.post`; fix `parse_series_meta/1` to prefer `data-src`
- `lib/rpd_reader/scrapper/workers/scrape_series_page.ex` — pass `queue: adapter_module.fetch_queue()` when inserting `FetchSeriesMeta` and `FetchChapterList`
