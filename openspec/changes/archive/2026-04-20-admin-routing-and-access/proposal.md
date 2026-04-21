## Why

`/scrapper` and `/jobs` are accessible to any logged-in user, not just admins — any invited user can trigger scrape jobs or browse job history. This is a security gap that needs closing. The fix is coupled with establishing the `/admin/series` route namespace that the series management redesign builds on.

## What Changes

- Move `/scrapper` and `/jobs` live_session to `require_admin_user`
- Add `/admin/series` (SeriesAdminLive) and `/admin/series/:slug` (SeriesAdminShowLive) routes under `require_admin_user`
- Create empty shell LiveView modules for both new routes (page title + nav only; content arrives in subsequent changes)
- Redirect `/scrapper` → `/admin/series` and `/series-management` → `/admin/series`
- Remove legacy `/series-management` and `/series-management/:id/import` routes (replaced by admin namespace)

## Capabilities

### New Capabilities

- `admin-routing`: Correct access control for all admin routes; `/admin/series` namespace with shell LiveViews; redirects from deprecated URLs

### Modified Capabilities

_(none — existing LiveView modules are unchanged; only routing changes)_

## Impact

- `lib/rpd_reader_web/router.ex` — route moves and additions
- New `lib/rpd_reader_web/live/series_admin_live.ex` (shell)
- New `lib/rpd_reader_web/live/series_admin_show_live.ex` (shell)
- No schema migrations, no existing LiveView logic changes
