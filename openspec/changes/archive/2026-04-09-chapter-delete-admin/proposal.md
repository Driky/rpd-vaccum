## Why

Once a chapter is in the database there is no way to remove it — admins cannot correct a bad import or make room for a re-scrape without direct database access. Adding a per-chapter delete action on the series page gives admins a self-service path to clean up and re-upload chapters without developer intervention.

## What Changes

- On the series page (`/serie/:slug`), admin users see a trash icon beside each chapter in the chapter list
- Clicking the icon switches that chapter row into an inline confirmation state ("Are you sure? Cancel / Delete")
- Confirming deletes the chapter from the database; reading progress for that chapter is cascade-deleted automatically by the existing FK constraint
- Non-admin users see no change — the delete controls are invisible to them
- Add `Catalog.delete_chapter/1` to the Catalog context

## Capabilities

### New Capabilities

_(none)_

### Modified Capabilities

- `series-management`: New requirement — admin users can delete individual chapters from the series page, with inline confirmation before the delete is executed.

## Impact

- `reader/lib/rpd_reader_web/live/series_live.ex` — add `:is_admin` assign; add `handle_event("delete_chapter_confirm", ...)` and `handle_event("delete_chapter_cancel", ...)` and `handle_event("delete_chapter", ...)`; update chapter list template with conditional delete controls and inline confirm state
- `reader/lib/rpd_reader/catalog.ex` — new `delete_chapter/1` function
- No database schema changes — the existing `ON DELETE CASCADE` on `read_chapters.chapter_id` handles progress cleanup automatically
- No impact on non-admin users or the reader experience
