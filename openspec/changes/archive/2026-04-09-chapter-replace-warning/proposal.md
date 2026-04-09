## Why

When uploading a chapter whose number already exists for a series, the current flow silently fails after the user clicks "Confirm & Save" — the database constraint fires and produces an unhelpful error message ("Failed to save: global_number: has already been taken"). There is no way to intentionally replace a chapter. Admins need a clear, safe path to re-upload a corrected chapter.

## What Changes

- During the PDF upload preview step, detect whether a chapter with the same number already exists for the series
- If a duplicate is detected, display a visible warning in the preview modal: the chapter already exists and will be replaced on confirm
- On confirm, upsert (update the existing row) instead of inserting — preserving the chapter ID and all reading progress
- Add `Catalog.update_chapter/2` to the Catalog context to support the upsert path

## Capabilities

### New Capabilities

_(none)_

### Modified Capabilities

- `series-management`: New requirement — when a duplicate chapter number is detected at preview time, the upload modal warns the user and the confirm action updates the existing chapter rather than failing with a DB error.

## Impact

- `reader/lib/rpd_reader_web/live/series_management_live.ex` — `process_upload` handler adds duplicate check; `confirm_chapter` handler branches on duplicate flag; preview template renders warning
- `reader/lib/rpd_reader/catalog.ex` — new `update_chapter/2` function
- `reader/lib/rpd_reader/catalog/chapter.ex` — changeset reused for updates (no change needed)
- No database schema changes — uniqueness constraints remain; the upsert works at the application layer
- Reading progress unaffected (chapter ID is preserved by updating the existing row)
