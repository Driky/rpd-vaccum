## Why

Series without saved source URLs crash `OperationDispatcher` with `URI.parse(nil)` because the source URL selector is hidden when `source_urls == []`, so `op_source_url` stays `nil` and the worker unconditionally passes it to `AdapterRegistry.for_url/1`.

## What Changes

- **Operations panel**: replace the conditional `<select>` (hidden when no saved URLs) with a toggle UI: "Use saved URL" / "Enter new URL", gated by whether saved URLs exist.
  - When saved URLs exist: toggle is shown; "Use saved URL" displays the `<select>`, "Enter new URL" displays a text input.
  - When no saved URLs exist: no toggle; a note "No URL saved for this series." is shown above a text input.
- **Run button**: disabled (with a red hint below) when the operation requires a URL (`fetch` or `full`) and no effective source URL is present.
- **OperationDispatcher worker**: guard `AdapterRegistry.for_url/1` — only called when `source_url` is non-nil, preventing crashes on stale or manually requeued jobs.

## Capabilities

### New Capabilities

_(none)_

### Modified Capabilities

- `series-operations-panel`: source URL section behavior changes — toggle between saved/new URL, disabled Run when URL is missing for fetch/full ops.

## Impact

- `lib/rpd_reader_web/live/series_admin_show_live.ex` — new `op_url_mode` assign, updated `op_change` and `run_disabled?`
- `lib/rpd_reader/scrapper/workers/operation_dispatcher.ex` — defensive nil guard on adapter resolution
