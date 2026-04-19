## Context

`SeriesShowLive` currently conditionally renders a trash icon per chapter when `@is_admin`. This couples admin state to a reader-facing template. The delete event handlers (`delete_chapter`, `delete_chapter_confirm`, `delete_chapter_cancel`) live in `SeriesShowLive`. The `missing-chapters-display` change adds `list_chapters_with_gaps/1` but `SeriesShowLive` still uses `list_chapters/1`.

## Goals / Non-Goals

**Goals:**
- Chapter management (delete, gap visibility) on the admin detail page only
- Reader page free of admin state and delete logic
- Both pages use `list_chapters_with_gaps/1`

**Non-Goals:**
- Chapter reordering, bulk delete, or import (separate concerns)

## Decisions

### 1. Delete logic moves entirely to SeriesAdminShowLive

`SeriesShowLive` loses all delete event handlers and the `@is_admin` assign. The admin chapter section in `SeriesAdminShowLive` gets its own `delete_chapter` / `delete_chapter_confirm` / `delete_chapter_cancel` handlers with the same inline confirmation pattern.

### 2. Both pages use list_chapters_with_gaps/1

`SeriesShowLive` switches from `list_chapters/1` to `list_chapters_with_gaps/1` — placeholder rows for missing chapters are shown to all users. `SeriesAdminShowLive` also uses it so the admin sees gaps alongside real chapters in the management list.

### 3. Placeholder rows in admin list have no delete button

A placeholder (`%{missing: true, number: N}`) represents a missing chapter — there is nothing to delete. The row shows the number and a "Missing" label with distinct styling (grayed, no interaction). Design via `/frontend-design`.

### 4. Confirmation pattern unchanged

The inline confirmation (show confirm/cancel for the selected chapter_id) is the same pattern currently in `SeriesShowLive` — just moved to `SeriesAdminShowLive`.

## Risks / Trade-offs

- [Admin muscle memory] Admins who currently delete chapters from the reader page will find the control gone. The red badge on the admin list page (from `missing-chapters-display`) and the detail page are the correct destination. One-time behavior change.
