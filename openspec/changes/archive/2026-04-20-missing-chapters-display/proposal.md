## Why

When a series has gaps in its chapter sequence (e.g. chapters 1–200 and 205–511 but not 201–204), there is currently no way to detect or communicate this to users. Readers hit a confusing jump in the story without knowing chapters are missing, and admins have no at-a-glance health signal on the management page.

## What Changes

- Add `missing_chapter_count` to the `series_info` map in `Catalog` — computed as gaps in the `global_number` integer range across the `chapters` table for each series.
- Add `Catalog.list_chapters_with_gaps/1` — returns chapters interleaved with gap placeholder maps `%{missing: true, number: N}` covering every hole in the sequence.
- **Series management page** (`SeriesManagementLive`): render a red-backed "X missing chapters" badge on each series card, alongside the existing yellow "X chapters without raw data" badge.
- **Series show page** (`SeriesShowLive`): replace `Catalog.list_chapters/1` with `Catalog.list_chapters_with_gaps/1`; render placeholder rows for missing chapter numbers — grayed out, no link, no read toggle — visible to all users.
- **Chapter list page visual redesign**: improve the design of the series show page chapter list using the frontend-design skill while we are already touching the template.

## Capabilities

### New Capabilities

- `missing-chapters-display`: Backend detection of chapter number gaps and their display as non-interactable placeholders on the series show page and as a count badge on the series management card.

### Modified Capabilities

- `catalog-series-lookup`: `series_info` type gains `missing_chapter_count`; `list_series/0` and `get_series_meta/1` compute it. The chapter listing API gains `list_chapters_with_gaps/1`.
- `series-management`: Series management card renders a new red badge for missing chapter count.

## Impact

- `lib/rpd_reader/catalog.ex` — new function `list_chapters_with_gaps/1`, new helper `count_missing_chapters_by_series/0`, updated `series_info` typespec, `build_series_info/5`, `list_series/0`, `get_series_meta/1`
- `lib/rpd_reader_web/live/series_show_live.ex` — use `list_chapters_with_gaps/1`, update template to render placeholders
- `lib/rpd_reader_web/live/series_management_live.ex` — add red badge to `series_row` component
- No schema migrations required
- No breaking changes
