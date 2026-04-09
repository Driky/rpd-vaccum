## Why

When adding a chapter via PDF upload for a volumed series, the user is asked for a global chapter number they have no way of knowing. Volumed chapters have a natural identifier — (volume number, chapter within volume) — that should be used instead.

## What Changes

- **BREAKING** Chapter URLs for volumed series change from `/serie/:slug/:global_number` to `/serie/:slug/volume/:vol/chapter/:ch`
- `global_number` becomes nullable on the `chapters` table for volumed chapters; uniqueness for volumed chapters is enforced by `(series_id, volume_id, volume_number)` instead
- Read-progress tracking (`read_chapters`) migrates from `(user_id, series_id, global_number)` to `(user_id, chapter_id)`, with a data migration that backfills `chapter_id` from the existing flat-series read records
- `Reading.list_read_numbers/2` renamed to `list_read_chapter_ids/2`, returning a `MapSet` of chapter DB ids
- `Reading.mark_read/3` and `mark_unread/3` simplified to `mark_read/2(user_id, chapter_id)` and `mark_unread/2(user_id, chapter_id)`
- `Reading.next_to_read/2` returns `%{volume: integer | nil, number: integer}` instead of a plain integer
- `Catalog.get_chapter` dispatches on series format; new `get_prev_chapter/2` and `get_next_chapter/2` by DB ordering replace `number ± 1` arithmetic
- `Catalog.list_chapters/1` includes `:id` and `:volume_number` in returned maps; `create_chapter/3` makes `global_number` optional for volumed chapters
- PDF upload form in `SeriesManagementLive` drops the `global_number` field for volumed series
- `ChapterLive` prev/next navigation uses preloaded adjacent chapter structs instead of `number ± 1`
- `SeriesLive` toggle-read and chapter links updated to use `chapter_id` and format-aware URL building

## Capabilities

### New Capabilities

- `volumed-chapter-routing`: Semantic URL routing for volumed chapters using volume/chapter path segments, and all associated catalog, reading-progress, and UI changes

### Modified Capabilities

_(none — no existing specs to delta)_

## Impact

- `router.ex`: new route `/serie/:series/volume/:vol/chapter/:ch`
- `reader/lib/rpd_reader/catalog.ex`: `get_chapter`, `list_chapters`, `create_chapter`, new `get_prev_chapter`/`get_next_chapter`
- `reader/lib/rpd_reader/reading.ex`: `mark_read`, `mark_unread`, `list_read_numbers`, `next_to_read`
- `reader/lib/rpd_reader_web/live/chapter_live.ex`: `handle_params`, `preload_adjacent`, `navigate_prev`/`navigate_next`
- `reader/lib/rpd_reader_web/live/series_live.ex`: `toggle_read`, chapter links, next_chapter display
- `reader/lib/rpd_reader_web/live/series_management_live.ex`: PDF upload form
- New Ecto migration: `read_chapters` backfill + constraint change; `chapters` global_number nullable + index changes
