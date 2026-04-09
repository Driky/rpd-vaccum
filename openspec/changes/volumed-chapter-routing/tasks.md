## 1. Database Migrations

- [x] 1.1 Write migration: make `chapters.global_number` nullable; replace unique index `(series_id, global_number)` with partial unique index `(series_id, global_number) WHERE volume_id IS NULL`; add unique index `(series_id, volume_id, volume_number)`
- [x] 1.2 Write migration: add nullable `chapter_id` integer column to `read_chapters`; backfill via JOIN on `(series_id, global_number)`; delete orphaned rows; make `chapter_id` NOT NULL; add FK constraint to `chapters.id`; add unique index `(user_id, chapter_id)`; drop old unique index `(user_id, series_id, global_number)`; drop `global_number` and `series_id` columns from `read_chapters`

## 2. Catalog Context

- [x] 2.1 Write tests for updated `Catalog.list_chapters/1`: returned maps include `:id` and `:volume_number`; volumed chapters sorted by (volume_number, chapter_within_volume); flat chapters sorted by global_number
- [x] 2.2 Update `Catalog.list_chapters/1` to include `:id` and `:volume_number` in returned maps
- [x] 2.3 Write tests for updated `Catalog.get_chapter`: flat series lookup by (slug, global_number) unchanged; volumed series lookup by (slug, volume_number, chapter_within_volume)
- [x] 2.4 Update `Catalog.get_chapter` to dispatch on series format (add volumed variant signature)
- [x] 2.5 Write tests for `Catalog.get_prev_chapter/2(series_slug, chapter_id)` and `get_next_chapter/2`: prev/next by DB ordering; returns nil at series boundaries; crosses volume boundaries correctly
- [x] 2.6 Implement `Catalog.get_prev_chapter/2` and `get_next_chapter/2` using DB ordering (volume_number ASC, volume_chapter_number ASC for volumed; global_number ASC for flat)
- [x] 2.7 Write tests for `Catalog.create_chapter/3`: global_number optional for volumed series; required for flat series; unique constraint enforced per format
- [x] 2.8 Update `Catalog.create_chapter/3` to make global_number optional for volumed chapters

## 3. Reading Context

- [x] 3.1 Write tests for `Reading.mark_read/2(user_id, chapter_id)` and `mark_unread/2(user_id, chapter_id)`; existing mark_read/3 and mark_unread/3 removed
- [x] 3.2 Replace `Reading.mark_read/3` and `mark_unread/3` with `mark_read/2(user_id, chapter_id)` and `mark_unread/2(user_id, chapter_id)`
- [x] 3.3 Write tests for `Reading.list_read_chapter_ids/2(user_id, series_id)`: returns MapSet of chapter_id integers; empty MapSet when none read
- [x] 3.4 Replace `Reading.list_read_numbers/2` with `list_read_chapter_ids/2` returning MapSet of chapter_id integers
- [x] 3.5 Write tests for updated `Reading.next_to_read/2`: returns `%{volume: nil, number: n}` for flat series; `%{volume: v, number: n}` for volumed series; returns first chapter address when no history
- [x] 3.6 Update `Reading.next_to_read/2` to return `%{volume: integer | nil, number: integer}`
- [x] 3.7 Run full test suite; fix any regressions in Reading and Catalog

## 4. Router

- [x] 4.1 Add route `/serie/:series/volume/:vol/chapter/:ch` → `ChapterLive, :show` in `router.ex` (within `require_authenticated_user` live_session)

## 5. ChapterLive

- [x] 5.1 Write tests for `ChapterLive` volumed URL pattern: handle_params loads correct chapter; is_read uses chapter.id; prev/next preloading uses get_prev/next_chapter
- [x] 5.2 Update `handle_params/3` to handle both URL patterns (`chapter` param for flat, `vol` + `ch` params for volumed); load chapter via appropriate `Catalog.get_chapter` variant
- [x] 5.3 Update `preload_adjacent/3` to use `Catalog.get_prev_chapter/2` and `get_next_chapter/2` instead of `number ± 1`
- [x] 5.4 Update `navigate_prev`/`navigate_next` events to use preloaded adjacent chapter struct's address (volume + number or global_number) to build the correct push_patch path
- [x] 5.5 Update `chapter_read` event to call `Reading.mark_read/2(user_id, chapter.id)` using the loaded chapter struct
- [x] 5.6 Update `is_read` assignment to use `chapter.id` from the loaded struct instead of the URL number param

## 6. SeriesLive

- [x] 6.1 Write tests for SeriesLive show: chapter list links use volumed URL for volumed series; read status checked by chapter.id; toggle_read uses chapter_id
- [x] 6.2 Update `fetch_reading_progress/2` to call `Reading.list_read_chapter_ids/2` and updated `next_to_read/2`
- [x] 6.3 Update `toggle_read` event handler: read `phx-value-chapter-id` instead of `phx-value-number`; call `Reading.mark_read/2(user_id, chapter_id)` and `mark_unread/2`
- [x] 6.4 Update chapter list template: use `chapter.id` for MapSet membership; use `phx-value-chapter-id`; build chapter link URL based on series format (flat: `/serie/:slug/:number`, volumed: `/serie/:slug/volume/:vol/chapter/:ch`)
- [x] 6.5 Update "Continue reading" button and modal: build URL from `next_chapter.volume` + `next_chapter.number`; update display to show volume context for volumed series
- [x] 6.6 Thread `series_format` through assigns in `assign_chapter_list/2` so the template can branch on it

## 7. SeriesManagementLive

- [x] 7.1 Write tests for PDF upload form: global_number field absent for volumed series; only volume_number field shown; successful upload creates chapter with correct attrs and no global_number
- [x] 7.2 Update PDF upload form to hide global_number field for volumed series; pass volume_number to `Catalog.create_chapter/3` without global_number
- [x] 7.3 Update `handle_event("confirm_chapter", ...)` to call `Catalog.create_chapter/3` without global_number for volumed series

## 8. Final Verification

- [ ] 8.1 Run full test suite; fix any regressions across all contexts
- [ ] 8.2 Manually verify: add Quest Academy vol 7 ch 32 via PDF upload; confirm URL is `/serie/quest-academy/volume/7/chapter/32`; confirm read progress works; confirm prev/next navigation works
