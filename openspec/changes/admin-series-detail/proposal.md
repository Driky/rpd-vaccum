## Why

No single page exists where an admin can see and manage all aspects of a series. Metadata editing lives in `SeriesManagementLive`, scrape operations in `ScrapperLive`, chapter deletion in `SeriesShowLive`. The series admin detail page unifies these under one URL and removes the need for `SeriesManagementLive`.

## What Changes

- New `SeriesAdminShowLive` at `/admin/series/:slug` with sections: health indicators, metadata editing (title/synopsis overrides), volumes management, delete series, series-scoped log viewer, and an operations stub
- `SeriesManagementLive` removed — all its functionality migrated here
- PDF import route moves from `/series-management/:id/import` to `/admin/series/:slug/import`
- Visual design via `/frontend-design:frontend-design`

## Capabilities

### New Capabilities

- `admin-series-detail`: Per-series admin page covering health, metadata, volumes, delete, and series-scoped job log viewer

### Modified Capabilities

- `series-management`: `SeriesManagementLive` requirements (edit metadata, add volumes, delete series) move to the new detail page; module is removed

## Impact

- New `lib/rpd_reader_web/live/series_admin_show_live.ex` (replaces shell)
- Delete `lib/rpd_reader_web/live/series_management_live.ex`
- `lib/rpd_reader_web/router.ex` — remove series-management routes; update import route
- No schema changes
