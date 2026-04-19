## Why

The series operations panel needs to let admins target specific chapters for scrape/parse operations. A range notation (`1-4, 6, 9-13`) is ergonomic for humans but requires a validated parser to be safe. Without it, the UI cannot accept free-form chapter targeting.

## What Changes

- New `RpdReader.Scrapper.ChapterRange` module with `parse/1` and `parse/2`
- `parse/1` — converts `"1-4, 6, 9-13"` to `{:ok, [1,2,3,4,6,9,10,11,12,13]}`; returns `{:error, reason}` for malformed input
- `parse/2` — accepts a `max:` option; returns `{:error, "Chapter N exceeds known max M"}` if any resolved number exceeds the cap
- Pure module (no DB calls); fully unit-testable

## Capabilities

### New Capabilities

- `chapter-range-notation`: Human-readable chapter range string parser with optional cap enforcement

### Modified Capabilities

_(none)_

## Impact

- New `lib/rpd_reader/scrapper/chapter_range.ex`
- No existing code changes; no schema migrations
