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
