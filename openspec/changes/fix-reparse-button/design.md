## Context

`ScrapperLive` has a "Re-parse from raw data" button that has always been rendered disabled or dead — it has no `phx-click` attribute. The pipeline stores raw chapter HTML in `scrape_raw_results`, then parses it into `scrape_parsed_results`, then stores it into the `chapters` table. When the store step fails silently (or was never reached), raw data sits in the DB with no corresponding catalog entry. Currently there is no way to recover without directly manipulating the database.

The `series_info` map already carries `missing_raw_count` (chapters in `chapters` table with no raw result). We need an analogous `reparse_count` (raw results with no `chapters` entry) to both drive the button enabled state and expose the health signal to the UI.

## Goals / Non-Goals

**Goals:**
- Wire the button so it enqueues `ParseChapterContent` for each chapter with raw data but no catalog entry
- Add `reparse_count` to `series_info` so the enabled condition is accurate
- Keep the fix minimal — no pipeline logic changes, no new Oban queues

**Non-Goals:**
- Fixing `SpawnChapterFetch`'s "already exists" check (deferred to series management redesign)
- Re-scraping or re-fetching anything (this only re-parses existing raw data)
- Progress tracking / live log for the re-parse operation

## Decisions

### 1. Query design: raw results without a chapters row

`find_chapters_needing_reparse/1` joins `scrape_raw_results` LEFT OUTER JOIN `chapters` on `(series_id, chapter_number = global_number)` and returns rows where `chapters.id IS NULL`. This is a single DB round-trip, returns exactly what `ParseChapterContent` needs, and mirrors the existing `find_missing_raw_chapters/1` pattern in `JobQueries`.

Alternative considered: checking for absence of `scrape_parsed_results` instead. Rejected — a chapter could have a parsed result but still not be stored if `StoreChapterContent` failed. We want to re-parse from raw regardless.

### 2. Which job to enqueue: ParseChapterContent

`ParseChapterContent` takes `raw_result_id`, `series_id`, `chapter_number`, `chapter_title`, and `coordinator_job_id` (optional). It calls the adapter's `parse_chapter_content/1`, inserts a new `scrape_parsed_results` row, then enqueues `StoreChapterContent`. This is the right entry point — it re-runs both the parse and store steps from the raw data.

Alternative: enqueue `StoreChapterContent` directly using the latest existing parsed result. Rejected — if the parse itself was bad, we want a fresh parse; and it adds complexity to find the latest parsed result per chapter.

### 3. reparse_count in series_info

Computed once in `list_series/0` via a single aggregating query (raw results count per series minus chapters count per series, clamped to 0). Added to `build_series_info/5` and the `series_info` typespec. `get_series_meta/1` also computes it (single-series path).

The button's enabled condition becomes `series.reparse_count > 0` (replacing the current approximation that checks `missing_raw_count < chapter_count`).

## Risks / Trade-offs

- [Duplicate parsed results] Each re-parse inserts a new `scrape_parsed_results` row without cleaning up old ones. → Acceptable; the store step uses the parsed result ID passed to it, so old rows are orphaned but harmless. Cleanup is a separate concern.
- [No coordinator job / live log] Enqueued jobs are fire-and-forget from the UI perspective. The user sees a flash count but no live progress. → Acceptable for this fix scope; a proper progress view belongs to the redesign.
- [Chapter title accuracy] `find_chapters_needing_reparse/1` must recover the chapter title from the raw result or the latest chapter list parse. Raw results don't store titles; the chapter list parsed result does. If no chapter list is available, `ParseChapterContent` defaults to `"Chapter N"`. → Acceptable fallback.
