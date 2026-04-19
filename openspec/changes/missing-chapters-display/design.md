## Context

`Catalog.list_chapters/1` returns only chapters that exist in the `chapters` table. When a series has holes in its `global_number` sequence (e.g. 1–200, 205–511), the series show page silently skips the gap — readers experience a confusing narrative jump with no indication that chapters are missing. Admins have no at-a-glance signal on the management page either.

The `series_info` map already carries `missing_raw_count` (chapters without raw scrape data). We add a parallel `missing_chapter_count` field (chapters missing from the stored sequence). The series show page gets a new `list_chapters_with_gaps/1` function that interleaves placeholder entries for every hole.

## Goals / Non-Goals

**Goals:**
- Surface chapter gaps in two places: management card (count badge) and series show page (placeholder rows)
- Keep placeholders visible to all users so gaps are explicit, not hidden
- Improve chapter list page visual design while touching the template

**Non-Goals:**
- Explaining *why* chapters are missing or providing a recovery action (that is the scrapper UI's concern)
- Detecting gaps in volumed series (volumed chapters use `volume_number` within a volume, not a globally sequential `global_number`; gap detection is only meaningful for flat series)
- Pagination or virtual scrolling for very long chapter lists

## Decisions

### 1. Gap computation: arithmetic over stored global_numbers

`missing_chapter_count` is computed as `(max - min + 1) - count` for a series, where `max`, `min`, and `count` come from the `chapters` table. This is a single aggregating query with no dependency on the scraper's chapter list.

Alternative: compare against the chapter list from `scrape_parsed_results`. Rejected — this requires joining scraper tables into catalog queries, couples the catalog to the scraper schema, and is overkill for the display goal. The gap in stored chapters is the authoritative signal.

### 2. list_chapters_with_gaps/1 returns a mixed list

The function returns a list where each element is either a real chapter map (`%{id, number, title, volume_number}`) or a placeholder (`%{missing: true, number: N}`). The caller (LiveView template) pattern-matches on `Map.get(ch, :missing)` to decide rendering.

Alternative: return two separate lists and merge in the template. Rejected — harder to maintain correct sort order and more complex template logic.

### 3. Gap detection only for flat series

For flat series, `global_number` is strictly sequential and gaps are meaningful. For volumed series, chapters are numbered within their volume — the concept of a "missing global chapter N" does not apply. `list_chapters_with_gaps/1` returns a plain chapter list (no placeholders) when the series format is "volumed".

### 4. Placeholder rows are non-interactable for all users

Users (not just admins) see placeholder rows. A grayed-out, non-linked row communicates "the story has a gap here" clearly without requiring any admin knowledge. Read toggles and navigation links are omitted from placeholders.

### 5. missing_chapter_count in series_info

Computed in `list_series/0` via a single grouped query (MIN/MAX/COUNT per series, gap = max - min + 1 - count). Added to `build_series_info/5` and exposed via `get_series_meta/1`. Only meaningful for flat series; returns 0 for volumed series.

### 6. Chapter list visual redesign

The series show page template is redesigned using the `frontend-design` skill while we are already touching it for placeholder support. Goals: cleaner typography, better read-state differentiation, improved spacing. The redesign must preserve all existing interactivity (toggle read, delete for admin, continue reading button).

## Risks / Trade-offs

- [Large gap lists] A series missing 100 chapters would add 100 placeholder rows. For very long series this could make the page unwieldy. → Acceptable for now; collapsible gap sections are a future concern.
- [Volumed series silently skipped] Gaps in volumed series are not detected. → Documented as a known limitation; can be addressed if volumed gap detection is needed later.
- [Count query cost] `list_series/0` gains another aggregating query. Both `count_missing_raw_by_series/0` and the new `count_missing_chapters_by_series/0` run on every page load of the management and library pages. → Acceptable at current scale; both are simple GROUP BY queries on indexed columns.
