## 1. Admin Chapter List Section in SeriesAdminShowLive

- [x] 1.1 Use `/frontend-design:frontend-design` to design the admin chapter list layout
- [x] 1.2 Add chapter list section to `SeriesAdminShowLive` using `Catalog.list_chapters/1`
- [x] 1.3 Render each chapter row with title, number, and delete control

## 2. Delete Chapter Feature

- [x] 2.1 Implement inline confirmation state: `deleting_chapter_id` assign (nil by default)
- [x] 2.2 Handle `"confirm_delete_chapter"` event: set `deleting_chapter_id` to show confirmation
- [x] 2.3 Handle `"cancel_delete_chapter"` event: clear `deleting_chapter_id`
- [x] 2.4 Handle `"delete_chapter"` event: call `Catalog.delete_chapter/1`, refresh chapter list
- [x] 2.5 Verify FK cascade removes reading progress on deletion

## 3. Clean Up SeriesShowLive

- [x] 3.1 Remove `@is_admin` assign and all admin-conditional rendering from `SeriesShowLive`
- [x] 3.2 Remove delete chapter event handlers from `SeriesShowLive`
- [x] 3.3 Switch `SeriesShowLive` to use `Catalog.list_chapters_with_gaps/1` for the reader chapter list
- [x] 3.4 Render gap placeholder rows (grayed out, no link, no read toggle)

## 4. Tests

- [x] 4.1 Test admin sees delete controls on `/admin/series/:slug` chapter list
- [x] 4.2 Test no delete controls on reader `/serie/:series` page
- [x] 4.3 Test inline confirmation appears on click, disappears on cancel
- [x] 4.4 Test confirmed deletion removes chapter and refreshes list
- [x] 4.5 Test gap placeholders render in reader chapter list
