## Why

`JobsLive` (327 lines) and `ScrapperLive` (564 lines) mix multiple distinct UI sections inside single large `render/1` or function components, making the files hard to navigate and maintain. Extracting named sub-components reduces cognitive load without changing any behavior.

## What Changes

- `JobsLive`: extract the job list section into a `job_list/1` function component and the job detail section into a `job_detail/1` function component; `render/1` becomes a thin dispatcher between the two
- `ScrapperLive`: split the 145-line `series_card/1` into `series_card_header/1` (title, metadata, source badges) and `series_card_controls/1` (scrape controls, log viewer); `series_card/1` becomes a thin wrapper composing both

## Capabilities

### New Capabilities

<!-- None — pure render restructuring, no new user-visible capabilities -->

### Modified Capabilities

<!-- None — requirements are unchanged; only internal component structure changes -->

## Impact

- Modified: `jobs_live.ex`, `scrapper_live.ex`
- No new files; no behavior changes; no spec-level changes
