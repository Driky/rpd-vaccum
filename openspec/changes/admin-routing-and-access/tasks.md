## 1. Router Changes

- [x] 1.1 Move `/scrapper` route from `require_authenticated_user` to `require_admin_user` pipe
- [x] 1.2 Move `/jobs` route from `require_authenticated_user` to `require_admin_user` pipe
- [x] 1.3 Add `/admin/series` route → `SeriesAdminLive` under `require_admin_user`
- [x] 1.4 Add `/admin/series/:slug` route → `SeriesAdminShowLive` under `require_admin_user`
- [x] 1.5 Add redirect from `/series-management` → `/admin/series`
- [x] 1.6 Add redirect from `/scrapper` → `/admin/series` (or keep for now with access fix)

## 2. Shell LiveViews

- [x] 2.1 Create `SeriesAdminLive` stub module (minimal mount, renders placeholder)
- [x] 2.2 Create `SeriesAdminShowLive` stub module (minimal mount with series lookup, renders placeholder)

## 3. Navigation Updates

- [x] 3.1 Update admin nav links to point to `/admin/series` instead of `/series-management`
- [x] 3.2 Update any hardcoded `/scrapper` links in templates to `/admin/series`

## 4. Tests

- [x] 4.1 Test that `/scrapper` returns 403 for non-admin authenticated user
- [x] 4.2 Test that `/jobs` returns 403 for non-admin authenticated user
- [x] 4.3 Test that `/admin/series` is accessible for admin user
- [x] 4.4 Test that `/admin/series/:slug` is accessible for admin user
- [x] 4.5 Test redirect from `/series-management` to `/admin/series`
