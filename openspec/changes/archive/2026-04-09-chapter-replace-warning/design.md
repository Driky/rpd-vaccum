## Context

The chapter upload flow in `SeriesManagementLive` is a two-step process: the admin picks a PDF and chapter number (process step), then reviews extracted data and confirms (preview step). Currently, duplicate detection only happens at the database layer — when the confirm event fires `Catalog.create_chapter`, the uniqueness constraint fails and an opaque error is shown in the modal ("Failed to save: global_number: has already been taken"). There is no way to intentionally replace a chapter.

The fix moves duplicate detection to the end of `process_upload` — once the chapter number is known — so the warning is visible in the preview step, before the user commits.

## Goals / Non-Goals

**Goals:**
- Detect duplicate chapter at preview time and surface a clear warning in the modal
- On confirm, update the existing chapter row (upsert) to replace its content
- Preserve the chapter ID so reading progress is unaffected
- Handle both flat series (conflict on `series_id + global_number`) and volumed series (conflict on `series_id + volume_id + volume_number`)

**Non-Goals:**
- Chapter deletion from the series page (separate change)
- Deduplication in the scrapper CLI
- Bulk/batch replace
- Changing the DB uniqueness constraints

## Decisions

### Decision: Check for duplicate at end of `process_upload`, not at `confirm_chapter`

The chapter number is known after `process_upload` sets `@upload_preview`. Checking at that point means the user sees the warning before they click confirm, giving them a chance to cancel if it's a mistake.

Alternative — check at `confirm_chapter`: simpler code, but the user only learns of the conflict after they've already committed to the action. Worse UX.

### Decision: Upsert via `Repo.get_by` + `Repo.update` (application-level), not `Repo.insert` with `on_conflict`

Manual get+update:
- Explicit: easy to read, test, and debug
- Preserves chapter ID (FK from `read_chapters` stays valid)
- Works identically across SQLite and Postgres

`Repo.insert` with `on_conflict: :replace_all`:
- Would reset `inserted_at` and the chapter ID may change depending on driver behaviour
- Less transparent

### Decision: Store duplicate flag as a separate socket assign (`upload_chapter_exists: boolean`)

A boolean assign alongside `upload_preview` is the simplest approach. The `confirm_chapter` handler reads it to branch between create and update.

Alternative — embed in the preview struct: tighter coupling, requires changing the preview struct shape.

### Decision: `Catalog.update_chapter/2` added to the Catalog context

Keeps persistence logic in the context layer. `SeriesManagementLive` only calls `Catalog.*` functions; it never touches `Repo` directly.

## Risks / Trade-offs

- **Race condition**: chapter is created by another process between the duplicate check and the confirm → `Repo.get_by` in the update path returns `nil` → fall back to `Catalog.create_chapter` or surface a retry message.  
  Mitigation: wrap the upsert in a `Repo.transaction` or simply retry — this is an extremely unlikely scenario in a single-admin app.

- **Volumed series complexity**: duplicate check key differs by format (`global_number` for flat, `volume_id + volume_number` for volumed) → branch in the check helper mirrors the existing `build_chapter_attrs` branch.

## Migration Plan

No database changes. No data migration. The feature is purely additive application logic. Deploy is a standard release with no rollback concerns.
