## Why

The Operations panel is the most frequently used section on the series admin page, but it is buried below the chapter list (which can be hundreds of entries long). The PDF import link is misplaced inside the Danger Zone, which implies destructive intent for a safe action.

## What Changes

- Move the Operations panel to render above the chapter list and volumes component
- Remove the "Import chapter from PDF" link from `danger_zone/1`
- Add the "Import chapter from PDF" link inside `operations_panel/1`, as a secondary text link below the Run button

## Capabilities

### New Capabilities

_(none — this is a pure layout reorder, no new behavior)_

### Modified Capabilities

_(none — no spec-level behavior changes)_

## Impact

- `reader/lib/rpd_reader_web/live/series_admin_show_live.ex`: render/1 section order, danger_zone/1, operations_panel/1
- No database, API, or test logic changes
