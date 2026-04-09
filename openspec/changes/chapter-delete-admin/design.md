## Context

The series page (`SeriesLive`, `:show` action) is currently accessible to all authenticated users and has no admin-specific logic. The chapter list renders read/unread toggles and navigation links. Admin users are identified via `socket.assigns.current_scope.user.is_admin` — a pattern already established in `SeriesManagementLive` and `UserAuth`.

The `Catalog` context has no `delete_chapter/1` function. The database already has `ON DELETE CASCADE` on `read_chapters.chapter_id`, so deleting a chapter row automatically removes all associated reading progress with no application-level cleanup.

## Goals / Non-Goals

**Goals:**
- Show a trash icon per chapter row when the current user is admin
- Inline confirmation flow: click trash → row switches to "Are you sure? Cancel / Delete" → confirm triggers delete
- Delete chapter row via `Catalog.delete_chapter/1`; reading progress removed by DB cascade
- Refresh chapter list in the LiveView after deletion

**Non-Goals:**
- Bulk delete
- Soft delete / undo
- Delete from the series management page (different LiveView, different workflow)
- Any change to the non-admin reader experience

## Decisions

### Decision: Inline confirmation state via `@confirm_delete_id` socket assign

A single assign (`nil` when idle, `chapter.id` when waiting for confirmation) toggles the affected row between its normal display and a confirm/cancel state. No separate modal required.

Alternative — modal dialog: more overhead, unnecessary for a single-item destructive action that is already admin-only.

Alternative — optimistic delete with undo timer: too complex for an admin-only tool.

### Decision: `Catalog.delete_chapter/1` accepts a chapter ID (integer)

`SeriesLive` only has chapter IDs available from the chapter list (the list_chapters query returns `%{id, number, title, volume_number}` maps). Accepting an ID directly avoids an extra `Repo.get!` in the caller.

Internally the function does `Repo.get!(Chapter, id) |> Repo.delete()`.

### Decision: `:is_admin` assigned once at mount, not re-checked per event

The admin flag is stable for the duration of a session. Reading it from `current_scope.user.is_admin` at mount and storing it in assigns is consistent with how other LiveViews handle role-based rendering. Events that mutate data (delete) re-verify the flag before executing.

### Decision: Chapter list refreshed by re-running `Catalog.list_chapters/1` after delete

The existing `assign_chapter_list/2` helper already loads the full chapter list. Calling it again after a successful delete re-renders the list with the deleted chapter gone. No need for client-side list manipulation.

## Risks / Trade-offs

- **Accidental delete**: Mitigated by inline confirmation. Admin-only access reduces exposure further.
- **Delete of a chapter that is the user's `next_chapter`**: After deletion and list refresh, `next_chapter` is recomputed — it will advance to the next unread or become `nil` if none remain. No stale state.
- **Race condition — user reading the chapter while admin deletes it**: The reader (`ChapterLive`) will return a 404-equivalent on next navigation. Acceptable for an admin maintenance action.

## Migration Plan

No database changes. No data migration. Purely additive application logic.
