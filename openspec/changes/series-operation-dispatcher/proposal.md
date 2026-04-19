## Why

`SpawnChapterFetch` checks `scrape_raw_results` to decide which chapters to process — if a raw result exists it skips the chapter, even if that chapter was never stored in the `chapters` table. Re-scraping a series with all raw results present spawns 0 jobs. Additionally, the pipeline has no way to target individual artifacts (chapter list only, series meta only, cover only) or to re-parse from raw without re-fetching.

## What Changes

- New `OperationDispatcher` Oban worker: accepts an operation config (`artifact`, `operation`, `scope`, `chapter_numbers`) and fans out the correct child jobs
- Artifacts: `chapter_list`, `series_meta`, `cover`, `chapters`
- Operations per artifact: `fetch`, `parse`, `full` (fetch+parse pipeline)
- Scopes for chapters: `all`, `missing`, `range`
- Fix `SpawnChapterFetch` smart routing: check `chapters` table first; chapters already stored → skip; have raw but not stored → `ParseChapterContent`; have neither → `FetchChapterContent`

## Capabilities

### New Capabilities

- `series-operation-dispatcher`: Flexible Oban worker dispatching targeted scrape/parse operations per artifact type, operation, and scope

### Modified Capabilities

- `job-based-scrapping`: `SpawnChapterFetch` behavior changes to three-way routing (skip/reparse/fetch)

## Impact

- New `lib/rpd_reader/scrapper/workers/operation_dispatcher.ex`
- Updated `lib/rpd_reader/scrapper/workers/spawn_chapter_fetch.ex`
- No schema migrations
- Depends on `chapter-range-notation` for range scope resolution
