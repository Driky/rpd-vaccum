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
