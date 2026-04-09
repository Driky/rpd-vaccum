## 1. Catalog Layer

- [x] 1.1 Write tests for `Catalog.delete_chapter/1`: chapter is removed from DB; reading progress rows for that chapter are cascade-deleted; returns `{:ok, chapter}`; raises on unknown ID
- [x] 1.2 Implement `Catalog.delete_chapter/1` using `Repo.get!` + `Repo.delete`

## 2. Series Page — Admin Assign

- [x] 2.1 Write test: `SeriesLive` assigns `is_admin: true` for admin users and `is_admin: false` for regular users
- [x] 2.2 Add `:is_admin` assign to `SeriesLive` mount/assign helpers

## 3. Delete Controls — Template

- [x] 3.1 Write test: chapter list renders a delete button per row when `is_admin` is true
- [x] 3.2 Write test: chapter list renders no delete buttons when `is_admin` is false
- [x] 3.3 Add conditional trash icon button to each chapter row in the series page template (visible only when `@is_admin`)

## 4. Inline Confirmation State

- [x] 4.1 Write test: clicking the delete button for a chapter sets `confirm_delete_id` to that chapter's id; other rows are unaffected
- [x] 4.2 Write test: the chapter row renders inline Cancel and Confirm Delete controls when `confirm_delete_id` matches its id
- [x] 4.3 Add `@confirm_delete_id` assign (default `nil`) and `handle_event("delete_chapter", ...)` handler that sets it
- [x] 4.4 Update template to render inline confirmation row when `@confirm_delete_id == chapter.id`
- [ ] 4.5 Write test: clicking Cancel clears `confirm_delete_id` and the row returns to normal
- [ ] 4.6 Add `handle_event("delete_chapter_cancel", ...)` handler that resets `confirm_delete_id` to `nil`

## 5. Confirm Delete

- [ ] 5.1 Write test: confirming delete calls `Catalog.delete_chapter/1` and the chapter no longer appears in the refreshed list
- [ ] 5.2 Write test: after deletion, `confirm_delete_id` is reset to `nil`
- [ ] 5.3 Add `handle_event("delete_chapter_confirm", ...)` handler that verifies `is_admin`, calls `Catalog.delete_chapter/1`, resets `confirm_delete_id`, and refreshes the chapter list via `assign_chapter_list/2`
