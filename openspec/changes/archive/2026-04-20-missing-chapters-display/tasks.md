## 1. Catalog — missing_chapter_count in series_info

- [x] 1.1 Add `missing_chapter_count: non_neg_integer()` to the `series_info` typespec in `catalog.ex`
- [x] 1.2 Add `count_missing_chapters_by_series/0` private helper — query MIN, MAX, COUNT of `global_number` grouped by `series_id` for flat series only; compute `max - min + 1 - count` per series, clamped to 0; return a `%{series_id => count}` map
- [x] 1.3 Wire `count_missing_chapters_by_series/0` into `list_series/0` alongside existing aggregates; pass result to `build_series_info/5`
- [x] 1.4 Add `missing_chapter_count` to `build_series_info/5` signature and returned map
- [x] 1.5 Compute `missing_chapter_count` inline in `get_series_meta/1` (single-series path, same MIN/MAX/COUNT logic)
- [x] 1.6 Write tests: flat series with gap returns correct count; flat series with no gap returns 0; volumed series returns 0; series with 0 or 1 chapter returns 0

## 2. Catalog — list_chapters_with_gaps/1

- [x] 2.1 Add `@doc`, `@spec`, and `list_chapters_with_gaps/1` to `Catalog` — for flat series: fetch real chapters, compute the full integer range min..max, subtract present numbers, interleave `%{missing: true, number: N}` placeholders, sort by number asc
- [x] 2.2 For volumed series and missing/unknown series: delegate to `list_chapters/1` (no placeholders)
- [x] 2.3 Write tests: flat with gap returns placeholder at correct position; flat with no gap matches `list_chapters/1`; volumed matches `list_chapters/1`; empty series returns `[]`

## 3. Series show page — placeholder rows and redesign

- [x] 3.1 Replace `Catalog.list_chapters/1` with `Catalog.list_chapters_with_gaps/1` in `assign_chapter_list/2` in `SeriesShowLive`
- [x] 3.2 Update the chapter list template to pattern-match on `Map.get(chapter, :missing)` — render non-interactable placeholder row (grayed label, chapter number, "Missing" indicator, no link, no read toggle, no delete button) for placeholders
- [x] 3.3 Apply chapter list page visual redesign using the `frontend-design` skill — improve typography, read-state differentiation, spacing, and placeholder styling; preserve all existing interactivity
- [x] 3.4 Write tests: series with gap renders placeholder row at correct position; placeholder has no link; real chapters before and after gap remain interactive

## 4. Series management page — red badge

- [x] 4.1 Add `missing_chapter_count` to the `series_row` component attr list in `SeriesManagementLive`
- [x] 4.2 Add red-backed badge in `series_row` template (alongside yellow raw badge): `<%= if @series.missing_chapter_count > 0 do %> … <% end %>`; use `background-color: #fee2e2; color: #991b1b` to match existing delete button red palette
- [x] 4.3 Write test: series with missing_chapter_count > 0 renders red badge; series with 0 does not
