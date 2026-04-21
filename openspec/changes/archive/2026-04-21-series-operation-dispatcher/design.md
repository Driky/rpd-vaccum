## Context

The current pipeline always starts from the source URL. `SpawnChapterFetch` is the fan-out point after a chapter list is parsed, but its "already exists" check is wrong. There is no way to re-parse from raw without re-fetching, or to update only the chapter list/meta/cover without triggering a full scrape.

## Goals / Non-Goals

**Goals:**
- `OperationDispatcher` handles all targeted operation dispatch
- `SpawnChapterFetch` fixed to use correct existence check
- Individual artifact-level operations (chapter list, meta, cover)

**Non-Goals:**
- UI (series-operations-panel)
- Progress visibility changes (log viewer is unchanged)

## Decisions

### 1. OperationDispatcher as a separate Oban worker

Keeps dispatch logic out of LiveViews, makes it auditable in the jobs log, and allows the operation config to be re-run (Oban retry). The worker itself acts as coordinator: its job_id is passed as `coordinator_job_id` to all child jobs.

### 2. SpawnChapterFetch three-way routing

Check order:
1. Chapter has row in `chapters` table → skip (already stored)
2. Chapter has `scrape_raw_results` row but no `chapters` row → enqueue `ParseChapterContent`
3. Neither → enqueue `FetchChapterContent`

This fixes the "511 already exist, 0 jobs" bug. Behavioral change for `ScrapeSeriesPage` flows: previously all raw-result chapters were skipped; now they get re-parsed into the catalog.

### 3. Parse-only operations require existing raw results

For `operation: "parse"`, `OperationDispatcher` queries `scrape_raw_results` to get `raw_result_id` per chapter. If no raw result exists for a requested chapter, that chapter is skipped with a log warning.

### 4. Cover parse not supported

`artifact: "cover", operation: "parse"` is rejected — cover is a binary blob stored on the filesystem, not re-parseable in the same way. Only `fetch` and `full` apply to cover.

### 5. Chapter list / meta full pipeline

`artifact: "chapter_list", operation: "full"` enqueues `FetchChapterList`; the existing `ParseChapterList → SpawnChapterFetch` chain runs automatically after. No special handling needed.

## Risks / Trade-offs

- [SpawnChapterFetch behavioral change] Re-scraping a series where all chapters have raw results will now trigger `ParseChapterContent` jobs for each chapter not yet in `chapters`. This is correct, but could be surprising for series that intentionally have unparsed raw data. → Document in release notes; the behavior is strictly better.
- [JSON path query for active jobs] Used in `admin-series-detail` to scope the log viewer. SQLite `json_extract` is supported; add index if needed.
