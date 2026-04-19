## Why

The "Re-parse from raw data" button in `ScrapperLive` renders but has no `phx-click` binding — clicking it silently does nothing. When a series has chapters with raw scrape data but no corresponding catalog entry (e.g. after a failed store step), there is no way to recover without directly manipulating the database.

## What Changes

- Wire up the Re-parse button: add `phx-click="reparse_from_raw"` and `phx-value-series-id` to the existing button element.
- Add `JobQueries.find_chapters_needing_reparse/1` — queries chapters that have a `scrape_raw_results` row (`artifact_type = "chapter_content"`) but no row in the `chapters` table.
- Add `handle_event("reparse_from_raw", ...)` in `ScrapperLive` — calls the query, enqueues a `ParseChapterContent` job per result, shows a flash with the count.
- Add `reparse_count` to the `series_info` type in `Catalog` (computed in `list_series/0` and `get_series_meta/1`) so the button's enabled condition accurately reflects whether there are chapters to re-parse.
- Update the `re_parse_enabled` condition in the template to use `series.reparse_count > 0`.

## Capabilities

### New Capabilities

- `reparse-missing-chapters`: Ability to trigger re-parsing of chapters that have raw data but were never stored in the catalog, exposed via the Scrapper UI.

### Modified Capabilities

- `job-based-scrapping`: The `series_info` type gains a `reparse_count` field; `ScrapperLive` gains a new event handler for re-parse dispatch.

## Impact

- `lib/rpd_reader/scrapper/job_queries.ex` — new function `find_chapters_needing_reparse/1`
- `lib/rpd_reader/catalog.ex` — `series_info` type, `list_series/0`, `get_series_meta/1`, `build_series_info/5`
- `lib/rpd_reader_web/live/scrapper_live.ex` — button template, new `handle_event`
- No schema migrations required
- No breaking changes
