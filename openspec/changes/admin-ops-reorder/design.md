## Context

The series admin detail page (`/admin/series/:slug`) renders sections in this order:
1. Job log viewer
2. Health
3. Metadata overrides
4. Chapter list
5. Volumes (volumed series only)
6. **Operations** ← buried after potentially hundreds of chapter rows
7. Danger Zone (contains "Import chapter from PDF" link — wrong placement)

The Operations panel is the primary action surface on this page (run scraper jobs). The chapter list is a read-only reference display. The PDF import link signals manual data entry, not a dangerous action.

## Goals / Non-Goals

**Goals:**
- Operations panel renders before chapter list and volumes
- PDF import link lives inside the operations panel as a secondary action
- Danger zone contains only the delete-series form

**Non-Goals:**
- Chapter list collapsibility (separate change)
- Volume/chapter unification (separate change)
- Any behaviour changes to operations form, PDF import flow, or delete flow

## Decisions

**Render order in `render/1`**: swap `operations_panel` and the chapter/volumes block.

New order:
1. Job log viewer
2. Health
3. Metadata overrides
4. **Operations** ← moved up
5. Chapter list
6. Volumes
7. Danger Zone

**PDF import placement**: rendered as a secondary text link at the bottom of `operations_panel/1`, after the Run button row. Kept visually subordinate (smaller text, muted colour) to avoid competing with the primary Run action. No form or JS needed — it is a `<.link navigate={...}>`.

**No state changes**: this is a pure template reorder. No new assigns, no new events, no LiveComponent changes.

## Risks / Trade-offs

- None. All sections are independent components; reordering them has no side-effects.
