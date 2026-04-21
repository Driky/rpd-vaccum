## Why

The series admin page currently separates chapters and volumes into two independent sections with no relationship between them. For volumed series this is confusing: volumes are listed as a flat management list, while chapters are shown as a flat unordered list — neither display communicates that chapters belong to volumes. For flat series, a large unstructured chapter list offers no way to navigate or collapse it.

## What Changes

- Replace the existing `chapter_list_section` component and `SeriesVolumesComponent` live component with a single unified collapsible "Chapters / Volumes" section
- **Flat series**: a `<details>` element collapsed by default; summary shows `"N Chapters"`; body is the existing flat chapter list with gap markers and per-chapter delete controls
- **Volumed series**: an outer `<details>` collapsed by default; summary shows `"N Volumes (M chapters)"`; body contains one inner `<details>` per volume (also collapsed by default), each showing `"Vol. N — Title (K chapters)"` in its summary and a chapter list in its body; volume delete (danger-styled, confirmation required) and an `[+ Add Volume]` inline form live at the bottom of the outer section
- Volume CRUD (add / delete) moves from the standalone `SeriesVolumesComponent` into the unified section; `SeriesVolumesComponent` is removed
- `deleting_chapter_id` and all chapter-delete event handlers remain in the parent LiveView unchanged
- Volume add/delete event handlers move from `SeriesVolumesComponent` into the parent LiveView

## Capabilities

### New Capabilities

- `admin-chapters-volumes-unified`: Unified collapsible chapter and volume display for the series admin detail page

### Modified Capabilities

- `admin-series-detail`: volumes section requirement changes — the standalone volumes section is replaced by the unified section; delete volume now requires inline confirmation

## Impact

- `reader/lib/rpd_reader_web/live/series_admin_show_live.ex`: new assigns (`chapters_open`, `volumes_open` are NOT needed — pure `<details>` HTML, no server state), volume CRUD event handlers added, `render/1` updated
- `reader/lib/rpd_reader_web/live/series_volumes_component.ex`: deleted entirely
- No Catalog or Ecto changes needed — `list_chapters_with_gaps` for flat, `list_chapters` (which includes `volume_number`) for volumed, `list_volumes` for volume metadata — all already exist
