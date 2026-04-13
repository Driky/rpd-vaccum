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
