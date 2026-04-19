## 1. Admin Chapter List Section in SeriesAdminShowLive

- [ ] 1.1 Use `/frontend-design:frontend-design` to design the admin chapter list layout
- [ ] 1.2 Add chapter list section to `SeriesAdminShowLive` using `Catalog.list_chapters/1`
- [ ] 1.3 Render each chapter row with title, number, and delete control

## 2. Delete Chapter Feature

- [ ] 2.1 Implement inline confirmation state: `deleting_chapter_id` assign (nil by default)
- [ ] 2.2 Handle `"confirm_delete_chapter"` event: set `deleting_chapter_id` to show confirmation
- [ ] 2.3 Handle `"cancel_delete_chapter"` event: clear `deleting_chapter_id`
- [ ] 2.4 Handle `"delete_chapter"` event: call `Catalog.delete_chapter/1`, refresh chapter list
- [ ] 2.5 Verify FK cascade removes reading progress on deletion

## 3. Clean Up SeriesShowLive

- [ ] 3.1 Remove `@is_admin` assign and all admin-conditional rendering from `SeriesShowLive`
- [ ] 3.2 Remove delete chapter event handlers from `SeriesShowLive`
- [ ] 3.3 Switch `SeriesShowLive` to use `Catalog.list_chapters_with_gaps/1` for the reader chapter list
- [ ] 3.4 Render gap placeholder rows (grayed out, no link, no read toggle)

## 4. Tests

- [ ] 4.1 Test admin sees delete controls on `/admin/series/:slug` chapter list
- [ ] 4.2 Test no delete controls on reader `/serie/:series` page
- [ ] 4.3 Test inline confirmation appears on click, disappears on cancel
- [ ] 4.4 Test confirmed deletion removes chapter and refreshes list
- [ ] 4.5 Test gap placeholders render in reader chapter list
