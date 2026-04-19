## Why

Admin delete controls embedded in the reader-facing `SeriesShowLive` create visual noise for all users and conflate reading UX with management concerns. The admin detail page needs its own chapter list section for proper management, including delete and missing-chapter visibility.

## What Changes

- Add a chapter list section to `SeriesAdminShowLive` — full chapter list with delete controls and missing-chapter placeholder rows (using `Catalog.list_chapters_with_gaps/1`)
- Remove all admin delete logic from `SeriesShowLive` — reader page becomes purely for reading
- `SeriesShowLive` uses `list_chapters_with_gaps/1` for placeholder rows (visible to all users) but no delete controls for anyone
- Visual design for the admin chapter section via `/frontend-design:frontend-design`

## Capabilities

### New Capabilities

- `admin-chapter-list`: Chapter management section on the admin detail page with delete controls and missing-chapter placeholders

### Modified Capabilities

- `series-management`: Chapter delete moves from `SeriesShowLive` to `SeriesAdminShowLive`

## Impact

- `lib/rpd_reader_web/live/series_admin_show_live.ex` — add chapter list section
- `lib/rpd_reader_web/live/series_show_live.ex` — remove admin delete; switch to `list_chapters_with_gaps/1`
- Depends on `missing-chapters-display` change (provides `list_chapters_with_gaps/1`)
- Depends on `admin-series-detail` change (provides `SeriesAdminShowLive`)
