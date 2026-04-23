## Why

The `"full"` operation is exposed in the admin UI but crashes every time it's used — `OperationDispatcher` has no matching route clause for it. Two further issues compound this: dispatcher jobs complete with no log output when they find nothing to do (making "nothing happened" indistinguishable from "something happened"), and the log viewer vanishes once a job succeeds, hiding the results the operator just waited for.

## What Changes

- **`OperationDispatcher`** gains `"full"` route clauses for all supported artifacts. For `chapters` and `series_meta`, `"full"` = fetch then parse, sequenced by passing `auto_parse: true` through the fetch child job's args so parse is triggered automatically on fetch success. For `chapter_list`, `"full"` also chains parse after fetch. `cover + full` is **disabled in the UI** (cover has no parse step).
- **`"full" + chapters + missing`** fetches chapters with no raw result, then each fetched chapter triggers a parse pass scoped to "missing from catalog" — covering both the newly-fetched chapter and any chapter that already had raw data but was never parsed.
- **`OperationDispatcher`** emits a structured log at the start of each route and a summary at the end (N child jobs enqueued, or "nothing to do") for every route path and scope.
- **`SeriesAdminShowLive`** log viewer is always rendered, starting collapsed, and auto-expands when a job is dispatched — matching the collapsible pattern of the other admin sections.

## Capabilities

### New Capabilities

_(none)_

### Modified Capabilities

- `series-operation-dispatcher`: new `"full"` routes; `auto_parse` flag threading; dispatcher-level start + summary logging for all routes
- `series-operations-panel`: `cover + full` radio disabled; log viewer always rendered, starts collapsed, expands on dispatch
- `scrape-observability`: requirement for dispatcher progress logging (start + summary per route)

## Impact

- `reader/lib/rpd_reader/scrapper/workers/operation_dispatcher.ex` — new `"full"` route clauses, log calls
- `reader/lib/rpd_reader/scrapper/workers/fetch_chapter_content.ex` — `auto_parse` handling
- `reader/lib/rpd_reader/scrapper/workers/fetch_chapter_list.ex` — `auto_parse` handling
- `reader/lib/rpd_reader/scrapper/workers/fetch_series_meta.ex` — `auto_parse` handling
- `reader/lib/rpd_reader_web/live/series_admin_show_live.ex` — log viewer always-rendered, `cover + full` disabled
- Tests for dispatcher, fetch workers, and LiveView
