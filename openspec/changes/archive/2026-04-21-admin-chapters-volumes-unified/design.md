## Context

**Current state:**
- `chapter_list_section/1` — function component, renders flat list from `@chapters` (includes gap markers for flat series; for volumed returns un-gapped list with `volume_number` field populated)
- `SeriesVolumesComponent` — LiveComponent; loads `Catalog.list_volumes/1` itself; handles `open_add_volume`, `close_add_volume`, `create_volume`, `delete_volume` events with `phx-target={@myself}`; sends flash to parent via `send(self(), {:put_flash, ...})`

**Key data model facts:**
- `Catalog.list_chapters_with_gaps/1` for flat series returns `%{id, number, title, volume_number: nil}` with gap placeholders
- `Catalog.list_chapters_with_gaps/1` for volumed series delegates to `list_chapters/1` (inner join — no gaps) returning `%{id, number: chapter.volume_number, title, volume_number: vol.number}`
- `Catalog.list_volumes/1` returns `[%Volume{id, number, title, series_id}]`
- `series_info.format` is `"flat"` or `"volumed"`

## Goals / Non-Goals

**Goals:**
- Single section for all chapter/volume display and volume CRUD
- `<details>/<summary>` for collapsibility — zero JS, zero server state, browser native
- Flat series: collapsible chapter list with gap marker support
- Volumed series: nested collapsibility (outer section → per-volume)
- Volume delete: danger-styled inline confirmation (mirrors the existing chapter delete pattern already in the parent LiveView)
- Volume add: inline form at bottom of outer section (replaces `SeriesVolumesComponent` form)
- `SeriesVolumesComponent` deleted

**Non-Goals:**
- Animating the open/close transition
- Persisting collapsed state across page reloads
- Any change to the Catalog API or DB schema

## Decisions

### `<details>` vs server-side toggle
Use `<details>/<summary>` exclusively. No `phx-click`, no assigns for open/closed. This avoids a round-trip for what is purely a display toggle and keeps the component stateless for this concern.

### Data loading for the unified section
Load `list_volumes` in `handle_params/3` (alongside the existing `list_chapters_with_gaps` call) and add `@volumes` to the socket assigns. The unified component receives both `@chapters` and `@volumes`. This removes the self-loading behaviour from `SeriesVolumesComponent`.

### Volume delete confirmation
Mirror the existing chapter delete pattern:
- New assign: `deleting_volume_id` (integer | nil)
- Events: `confirm_delete_volume`, `cancel_delete_volume`, `delete_volume`
- Rendered inline per-volume at the bottom of each volume's `<details>` body

### Add volume form
Moved inline into the parent LiveView as a function component. Assigns: `add_volume_form` (nil when hidden). Events: `open_add_volume`, `close_add_volume`, `create_volume` — same names as before but now handled by the parent LiveView (no `phx-target` needed).

### Chapter grouping for volumed series
```elixir
chapters_by_volume = Enum.group_by(chapters, & &1.volume_number)
```
Each `volume` from `@volumes` maps to `Map.get(chapters_by_volume, vol.number, [])`. Chapters without a volume (impossible with current inner-join query, but defensive) are silently omitted.

### Summary text
- Flat: `"#{length(chapters)} Chapters"` (gap placeholders excluded from count)
- Volumed outer: `"#{length(volumes)} Volumes (#{total_chapter_count} chapters)"`
- Volumed per-volume: `"Vol. #{vol.number}#{if vol.title, do: " — #{vol.title}"} (#{length(vol_chapters)} chapters)"`

## Risks / Trade-offs

- [chapters without volume_id in volumed series] → silently hidden due to inner join in `list_chapters`. Already true today. Not introduced by this change.
- [delete_volume with existing chapters] → chapters cascade-delete in DB; admin is warned in the confirmation text.
- [SeriesVolumesComponent deletion] → no other module references it (it is only used in `series_admin_show_live.ex`).

## Migration Plan

1. Add `@volumes` and `@deleting_volume_id` assigns to `mount/3` and `handle_params/3`
2. Move volume event handlers into parent LiveView
3. Replace `chapter_list_section` + `<.live_component SeriesVolumesComponent>` in `render/1` with new unified function component
4. Delete `series_volumes_component.ex`
5. Run `mix precommit`
