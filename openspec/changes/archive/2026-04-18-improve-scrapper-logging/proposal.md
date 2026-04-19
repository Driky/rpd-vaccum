## Why

The scrapper pipeline is largely silent after the first few steps: every parse and store worker
emits no log output, the UI discards the `level` field stored in the database, and a broken
`coordinator_job_id` chain in the Madara (external-fetch) path causes the UI to report
"Scraping completed" while chapters are still being parsed and written to disk.

## What Changes

- **Bug fix**: propagate `coordinator_job_id` and record lineage from `FetchChapterContent`
  through `ParseChapterContent` to `StoreChapterContent`, so `pipeline_active?` and
  `pipeline_final_state` correctly reflect pipeline completion for Madara-style series.
- **Logging completeness**: add `WorkerHelper.log` calls to all silent workers
  (`ParseSeriesMeta`, `StoreSeriesMeta`, `StoreCover`, `ParseChapterList`,
  `SpawnChapterFetch`, `store_chapter_inline`, `ParseChapterContent`, `StoreChapterContent`),
  including meaningful data such as parsed title, chapter counts, word counts, and cover size.
- **Structured message format**: all log messages use a `[Category] verb details` convention
  (e.g. `[Series meta] Fetching from https://…`, `[Chapter 42] Stored inline (1 832 words)`).
- **Extended log levels**: add `success` alongside `info`, `warn`, and `error`; `info` signals
  an action in progress, `success` signals completion.
- **UI color coding**: thread `level` end-to-end from DB query through `handle_info` to the
  template; render each level with a distinct color (blue/green/red/amber) and prefix every
  log entry with `›` so line wraps are visually distinct from new entries.

## Capabilities

### New Capabilities

_(none — all changes modify existing capabilities)_

### Modified Capabilities

- `job-based-scrapping`: add requirement that `coordinator_job_id` and lineage records are
  propagated through the full `FetchChapterContent → ParseChapterContent → StoreChapterContent`
  chain; extend `scrape_job_logs.level` valid values to include `success`.
- `scrape-observability`: add requirements covering (a) which operations each worker must log,
  (b) the `[Category] verb details` message format, (c) level-based log viewer color coding,
  and (d) the `›` per-entry start marker.

## Impact

- **Code**: `FetchChapterContent`, `ParseChapterContent`, `StoreChapterContent`,
  `ParseSeriesMeta`, `StoreSeriesMeta`, `StoreCover`, `ParseChapterList`,
  `SpawnChapterFetch` (workers) — `JobQueries.load_job_logs/1` — `AdminComponents.log_viewer/1`
  — `ScrapperLive.handle_info` — `JobsLive.handle_info`.
- **DB**: no schema migration needed; `level` is a plain text column and `success` is a new
  valid value by convention only.
- **Tests**: existing worker tests will need log assertions; `log_viewer` snapshot or
  attribute tests for color rendering.
- **Behaviour change**: `pipeline_active?` will now correctly wait for `ParseChapterContent`
  and `StoreChapterContent` on Madara series before returning false.
