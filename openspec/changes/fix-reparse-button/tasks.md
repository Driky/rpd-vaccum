## 1. Catalog — add reparse_count to series_info

- [ ] 1.1 Add `reparse_count: non_neg_integer()` to the `series_info` typespec in `catalog.ex`
- [ ] 1.2 Add `count_reparse_by_series/0` private helper in `Catalog` — LEFT JOIN `scrape_raw_results` (chapter_content) against `chapters` on `(series_id, chapter_number = global_number)`, count rows where `chapters.id IS NULL`, group by series_id
- [ ] 1.3 Wire `count_reparse_by_series/0` into `list_series/0` (alongside `count_missing_raw_by_series/0`) and pass result to `build_series_info/5`
- [ ] 1.4 Add `reparse_count` to `build_series_info/5` signature and returned map
- [ ] 1.5 Compute `reparse_count` inline in `get_series_meta/1` (single-series path)
- [ ] 1.6 Write tests for `reparse_count` accuracy (series with gap, series fully stored, series with no raw)

## 2. JobQueries — find_chapters_needing_reparse/1

- [ ] 2.1 Add `find_chapters_needing_reparse/1` to `JobQueries` — LEFT JOIN `scrape_raw_results` (chapter_content, series_id) against `chapters` (global_number = chapter_number, series_id), return maps with `raw_result_id`, `chapter_number`, `series_id`, `adapter_module`
- [ ] 2.2 Resolve `chapter_title` per chapter from the latest `scrape_parsed_results` chapter-list parse; fall back to `"Chapter N"` when no chapter list exists
- [ ] 2.3 Write tests: returns only unpersisted chapters; returns `[]` when all stored; handles series with no raw results

## 3. ScrapperLive — wire up the button

- [ ] 3.1 Add `phx-click="reparse_from_raw"` and `phx-value-series-id={@series.id}` to the Re-parse button in `series_card_controls`
- [ ] 3.2 Update the `re_parse_enabled` condition to `@series.reparse_count > 0`
- [ ] 3.3 Add `handle_event("reparse_from_raw", %{"series-id" => series_id_str}, socket)` — parse id, call `JobQueries.find_chapters_needing_reparse/1`, enqueue one `ParseChapterContent` job per result, show flash info with count
- [ ] 3.4 Handle empty result: show flash info "No chapters to re-parse" instead of enqueueing
