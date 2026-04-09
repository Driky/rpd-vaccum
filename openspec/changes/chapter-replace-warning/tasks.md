## 1. Catalog Layer

- [x] 1.1 Write tests for `Catalog.update_chapter/2` (title, content, content_html, word_count, source updated; id unchanged)
- [x] 1.2 Implement `Catalog.update_chapter/2` using the existing `Chapter.changeset/2` and `Repo.update/1`

## 2. Duplicate Detection Helper

- [x] 2.1 Write tests for a private `existing_chapter?/2` helper in `SeriesManagementLive` covering flat series (match on `series_id + global_number`) and volumed series (match on `series_id + volume_id + volume_number`), plus no-match cases
- [x] 2.2 Implement the helper in `SeriesManagementLive`

## 3. Upload Flow — Duplicate Awareness

- [x] 3.1 Write tests: after `process_upload`, `upload_chapter_exists` is `true` when duplicate exists and `false` otherwise (flat and volumed)
- [x] 3.2 Add duplicate check at the end of the `process_upload` handler; assign `upload_chapter_exists` to socket
- [x] 3.3 Write test: preview modal renders a warning message when `upload_chapter_exists` is `true`
- [x] 3.4 Add conditional warning block to the preview step in the upload modal template

## 4. Confirm — Upsert Path

- [x] 4.1 Write tests: `confirm_chapter` calls `Catalog.update_chapter` when `upload_chapter_exists` is `true`, and `Catalog.create_chapter` when `false`
- [x] 4.2 Update `confirm_chapter` handler to branch on `upload_chapter_exists` and call the appropriate Catalog function
- [x] 4.3 Write test: confirming an upload for an existing chapter preserves the chapter ID in the database
