## Context

The reader currently identifies all chapters by `global_number` — a monotonically increasing integer unique within a series. For flat series this is natural (chapter 47 is chapter 47). For volumed series the global number is an implementation artifact the user never sees and can't infer: when adding chapter 32 of volume 7 via PDF upload the user has no way to know the global chapter count.

The `read_chapters` table uses `(user_id, series_id, global_number)` as its unique key. Changing the chapter identity model requires migrating this table.

Quest Academy is the only volumed series in the system and has no chapters yet, which eliminates any need to migrate existing volumed-chapter read-progress records.

## Goals / Non-Goals

**Goals:**
- Volumed chapter URLs use `(volume_number, chapter_within_volume)` — no global number visible to the user
- PDF upload form for volumed series requires only `volume_number`
- Read-progress tracking works correctly for both flat and volumed series after migration
- Flat series behavior is unchanged

**Non-Goals:**
- Changing the scraper or `SeedFromFiles` (those only handle flat markdown chapters)
- Removing `global_number` from the `chapters` table entirely (kept for flat series ordering)
- Retroactively assigning volume structure to existing flat series

## Decisions

### 1. Chapter identity in `read_chapters`: use `chapter_id` FK

**Decision**: Replace `(series_id, global_number)` with a direct `chapter_id` FK to `chapters.id`.

**Alternatives considered**:
- Keep `global_number` and add `(volume_id, volume_number)` conditionally — two code paths forever, complex queries
- Composite key `(series_id, volume_id, volume_number)` for volumed, `(series_id, global_number)` for flat — same problem

`chapter_id` is simpler, unambiguous, and works for both formats. The backfill migration is a one-time join.

### 2. `next_to_read` return type: `%{volume: integer | nil, number: integer}`

**Decision**: Return a map instead of a plain integer.

`volume: nil` signals flat series (URL: `/serie/:slug/:number`); `volume: integer` signals volumed (URL: `/serie/:slug/volume/:vol/chapter/:number`). LiveView builds the path by pattern-matching on this map.

**Alternatives considered**:
- Return a pre-built path string — wrong layer for a context function
- Return the full Chapter struct — exposes DB internals to the web layer; overkill
- Two separate functions — callers would need to know the series format upfront

### 3. Adjacent chapter navigation: `get_prev_chapter/2` and `get_next_chapter/2`

**Decision**: New `Catalog` functions that find the previous/next chapter by DB ordering (volume_number ASC, volume_chapter_number ASC for volumed; global_number ASC for flat). `ChapterLive` preloads both and uses the preloaded structs for `navigate_prev`/`navigate_next` events.

**Why**: The `number ± 1` trick breaks across volume boundaries (chapter 1 of volume 2 is not `last_chapter_of_vol_1 + 1`). DB-ordered lookup is correct and simple.

### 4. `global_number` stays on `chapters`, nullable for volumed

**Decision**: Make `global_number` nullable; add partial unique index `(series_id, global_number) WHERE volume_id IS NULL` for flat chapters; add unique index `(series_id, volume_id, volume_number)` for volumed chapters.

**Why**: Dropping `global_number` entirely would break `SeedFromFiles` and require a larger migration. Keeping it nullable preserves flat-series ordering logic unchanged.

### 5. Two live routes, single `ChapterLive`

**Decision**: Add a second route `/serie/:series/volume/:vol/chapter/:ch` that dispatches to the same `ChapterLive` module. `handle_params` pattern-matches on which params are present.

**Why**: Keeps all chapter-reading logic in one place. The format difference is only in how the chapter is looked up and how URLs are constructed.

## Risks / Trade-offs

- **`read_chapters` backfill** — migration joins on `(series_id, global_number)` to find `chapter_id`. Any `read_chapters` row with a `(series_id, global_number)` pair that doesn't exist in `chapters` will be orphaned. Mitigation: delete orphaned rows before the constraint change (they represent reads of chapters no longer in the DB).
- **Partial index on `chapters`** — SQLite supports partial indexes; confirmed supported by Ecto SQLite3 adapter.
- **SeriesLive template complexity** — chapter list now branches on series format for URL building. Mitigation: extract a `chapter_path/2` helper component or function to keep the template readable.

## Migration Plan

1. **DB migration A** (chapters table):
   - Make `global_number` nullable
   - Drop existing unique index `(series_id, global_number)`
   - Add partial unique index `(series_id, global_number) WHERE volume_id IS NULL`
   - Add unique index `(series_id, volume_id, volume_number)`

2. **DB migration B** (read_chapters table):
   - Add `chapter_id` nullable integer column
   - Backfill: `UPDATE read_chapters SET chapter_id = chapters.id FROM chapters WHERE read_chapters.series_id = chapters.series_id AND read_chapters.global_number = chapters.global_number`
   - Delete orphaned rows where `chapter_id IS NULL`
   - Make `chapter_id` NOT NULL
   - Add FK constraint to `chapters.id`
   - Drop old unique index `(user_id, series_id, global_number)`
   - Add unique index `(user_id, chapter_id)`
   - Drop `global_number` and `series_id` columns from `read_chapters`

Rollback: standard Ecto `down/0` reverses both migrations. No deploy-time risk since Quest Academy has no volumed chapters yet.
