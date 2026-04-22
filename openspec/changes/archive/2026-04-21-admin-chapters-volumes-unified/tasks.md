## 1. Extend socket assigns

- [x] 1.1 Add `assign(:volumes, [])` and `assign(:deleting_volume_id, nil)` in `mount/3`
- [x] 1.2 In `handle_params/3`, load `Catalog.list_volumes(series_info.id)` and assign to `:volumes`

## 2. Move volume event handlers into parent LiveView

- [x] 2.1 Add `handle_event("open_add_volume", ...)` — assigns `add_volume_form` from a blank `Volume` changeset
- [x] 2.2 Add `handle_event("close_add_volume", ...)` — clears `add_volume_form`
- [x] 2.3 Add `handle_event("create_volume", ...)` — calls `Catalog.create_volume/2`, reloads `:volumes` on success
- [x] 2.4 Add `handle_event("confirm_delete_volume", ...)` — assigns `deleting_volume_id`
- [x] 2.5 Add `handle_event("cancel_delete_volume", ...)` — clears `deleting_volume_id`
- [x] 2.6 Add `handle_event("delete_volume", ...)` — calls `Catalog.delete_volume/1`, reloads `:volumes`

## 3. Build unified function components

- [x] 3.1 Write `unified_chapters_section/1` — dispatches to flat or volumed variant based on `series_info.format`
- [x] 3.2 Write `flat_chapters_details/1` — wraps existing chapter rows in a `<details>` with count summary; collapsed by default
- [x] 3.3 Write `volumed_chapters_details/1` — outer `<details>` with "N Volumes (M chapters)" summary; iterates volumes
- [x] 3.4 Write `volume_details/1` — inner `<details>` per volume with "Vol. N — Title (K chapters)" summary; lists chapters with delete controls; renders delete confirmation or normal delete button at bottom
- [x] 3.5 Write `add_volume_form_section/1` — renders `[+ Add Volume]` button or inline form (mirrors existing `SeriesVolumesComponent` form markup)

## 4. Wire up render/1

- [x] 4.1 Remove `<.chapter_list_section ...>` call from `render/1`
- [x] 4.2 Remove `<.live_component module={SeriesVolumesComponent} ...>` call from `render/1`
- [x] 4.3 Add `<.unified_chapters_section ...>` in their place (passing `chapters`, `volumes`, `series_info`, `deleting_chapter_id`, `deleting_volume_id`, `add_volume_form`)

## 5. Delete SeriesVolumesComponent

- [x] 5.1 Delete `reader/lib/rpd_reader_web/live/series_volumes_component.ex`
- [x] 5.2 Remove the `alias RpdReaderWeb.SeriesVolumesComponent` from `series_admin_show_live.ex` (if present)

## 6. Tests

- [x] 6.1 Write LiveView test: flat series — unified section collapses; chapter list renders; delete chapter works
- [x] 6.2 Write LiveView test: volumed series — outer summary shows "N Volumes (M chapters)"; per-volume sections render chapters; delete volume confirmation flow works; add volume creates a volume

## 7. Verify

- [x] 7.1 Run `mix precommit` — compile, format, credo, tests all pass
- [x] 7.2 Visually confirm flat series: collapsible chapter list, no volume UI
- [x] 7.3 Visually confirm volumed series: nested collapse, volume CRUD works, delete confirmation works
