## 1. Admin Gating Fix

- [x] 1.1 Move `/series-management` live route from `require_authenticated_user` to `require_admin_user` live_session in `router.ex`
- [x] 1.2 Write tests: non-admin user is redirected from `/series-management`; admin user can access it

## 2. Database Migrations

- [x] 2.1 Write migration: create `series` table (id, slug unique, title, format, synopsis, source, pdf_processor nullable, timestamps)
- [x] 2.2 Write migration: create `volumes` table (id, series_id FK cascade, number, title, timestamps); unique index on (series_id, number)
- [x] 2.3 Write migration: create `chapters` table (id, series_id FK cascade, volume_id nullable FK cascade, global_number, volume_number nullable, title, content, content_html, word_count, source, timestamps); unique index on (series_id, global_number)
- [x] 2.4 Write migration: add `series_id` (nullable integer, no FK constraint yet) and `global_number` (nullable integer) to `read_chapters`; keep `series_slug` and `chapter_number` columns intact — runs via `Release.migrate()` before seed, series table is empty at this point

## 3. Ecto Schemas

- [x] 3.1 Write tests for `RpdReader.Catalog.Series` schema (changeset validations: slug required, format inclusion, slug uniqueness)
- [x] 3.2 Implement `RpdReader.Catalog.Series` schema with changeset
- [x] 3.3 Write tests for `RpdReader.Catalog.Volume` schema (changeset validations: number required, uniqueness within series)
- [x] 3.4 Implement `RpdReader.Catalog.Volume` schema with changeset
- [x] 3.5 Write tests for `RpdReader.Catalog.Chapter` schema (changeset validations: global_number required, source inclusion, uniqueness within series)
- [x] 3.6 Implement `RpdReader.Catalog.Chapter` schema with changeset
- [x] 3.7 Update `RpdReader.Reading.ReadChapter` schema to use `series_id` and `global_number` fields

## 4. Catalog Module Rewrite

- [x] 4.1 Write tests for `Catalog.list_series/0` against DB fixtures; verify return type matches existing `series_info` map shape
- [x] 4.2 Rewrite `Catalog.list_series/0` to query DB; keep return type identical
- [x] 4.3 Write tests for `Catalog.get_series_meta/1` against DB fixtures
- [x] 4.4 Rewrite `Catalog.get_series_meta/1` to query DB
- [x] 4.5 Write tests for `Catalog.list_chapters/1` against DB fixtures
- [x] 4.6 Rewrite `Catalog.list_chapters/1` to query DB; keep return type identical (list of `%{number, title}`)
- [x] 4.7 Write tests for `Catalog.get_chapter/2` (found by slug + global_number, not found returns nil)
- [x] 4.8 Rewrite `Catalog.get_chapter/2` to query DB; keep return type identical (`%{number, title, html}`)
- [x] 4.9 Write tests for `Catalog.create_series/1` (success, duplicate slug error)
- [x] 4.10 Implement `Catalog.create_series/1`
- [x] 4.11 Write tests for `Catalog.create_volume/2` (success, duplicate number error, flat-series guard)
- [x] 4.12 Implement `Catalog.create_volume/2`
- [x] 4.13 Write tests for `Catalog.create_chapter/3` (success, duplicate global_number error)
- [x] 4.14 Implement `Catalog.create_chapter/3`
- [x] 4.15 Update `Reading` context: replace `series_slug` string lookups with `series_id` integer lookups; update `delete_series_progress/1` accordingly
- [x] 4.16 Run full test suite; fix any regressions in `SeriesLive`, `ChapterLive`, `SeriesManagementLive`

## 5. Seed Logic and Release Orchestration

- [x] 5.1 Write tests for `RpdReader.SeedFromFiles.seed/0`: seeds series + chapters from a fixtures directory; idempotent on second run; preserves `meta.json` title_override/synopsis_override
- [x] 5.2 Implement `RpdReader.SeedFromFiles` module: read `chapters/` dir → upsert `series` rows (from meta.json) → upsert `chapter` rows (parse .md, render HTML via Earmark, compute word count)
- [x] 5.3 Write tests for `RpdReader.SeedFromFiles.finalize_read_chapters/0`: backfills `series_id` + `global_number` from old columns; enforces NOT NULL; adds FK; drops old columns; is idempotent (guards on column existence before acting)
- [x] 5.4 Implement `RpdReader.SeedFromFiles.finalize_read_chapters/0` using raw SQL via `Ecto.Adapters.SQL.query/3`; check `series_slug` column existence before backfilling/dropping
- [x] 5.5 Implement `Mix.Tasks.Rpd.SeedFromFiles` as a thin wrapper that calls `RpdReader.SeedFromFiles.seed/0` then `RpdReader.SeedFromFiles.finalize_read_chapters/0` (for re-running after scraper updates)
- [x] 5.6 Add `RpdReader.Release.migrate_and_seed/0` to `release.ex`: calls `migrate/0`, then `SeedFromFiles.seed/0`, then `SeedFromFiles.finalize_read_chapters/0`
- [x] 5.7 Update `deploy/rpd-vaccum.service`: add a second `ExecStartPre` step after the existing migrate step that mounts both `/app/data` and `/app/chapters` and calls `eval "RpdReader.Release.migrate_and_seed()"`

## 6. PdfExtractor Behaviour

- [x] 6.1 Implement `RpdReader.PdfExtractor` behaviour (`@callback extract(path :: String.t()) :: {:ok, String.t()} | {:error, term()}`)
- [x] 6.2 Write tests for `RpdReader.PdfExtractor.Pdftotext`: mock `System.cmd` — success path returns `{:ok, text}`, non-zero exit returns `{:error, _}`, missing file returns `{:error, _}`
- [x] 6.3 Implement `RpdReader.PdfExtractor.Pdftotext` using `System.cmd("pdftotext", ["-layout", path, "-"])`
- [x] 6.4 Add `config :rpd_reader, :pdf_extractor, RpdReader.PdfExtractor.Pdftotext` to `config.exs`

## 7. PdfProcessor Behaviour

- [x] 7.1 Implement `RpdReader.PdfProcessor` behaviour (`@callback process(raw_text :: String.t()) :: {:ok, %{title: String.t(), content: String.t(), word_count: non_neg_integer()}} | {:error, term()}`)
- [x] 7.2 Write tests for `RpdReader.PdfProcessor.Standard`: strips lone-number lines (page numbers); strips `N,NNN words` / `N words` lines; extracts title from first non-blank line; returns correct word_count; returns `{:error, _}` for blank input
- [x] 7.3 Implement `RpdReader.PdfProcessor.Standard`
- [x] 7.4 Add `config :rpd_reader, :pdf_processor, RpdReader.PdfProcessor.Standard` to `config.exs`
- [x] 7.5 Write tests for `RpdReader.PdfImporter.import/2` (series struct, pdf path): success path returns chapter attrs; respects per-series `pdf_processor` override; propagates extractor errors; propagates processor errors
- [x] 7.6 Implement `RpdReader.PdfImporter`: resolves extractor (from config) + processor (per-series override or config default), runs pipeline, renders `content_html` via Earmark, returns chapter attrs map

## 8. Series Management UI Extension

- [x] 8.1 Write tests for "Add Series": valid submission creates series and shows it in list; duplicate slug shows inline error; empty slug shows validation error
- [x] 8.2 Add "Add Series" button and form/modal to `SeriesManagementLive` (fields: slug, title, format radio/select)
- [x] 8.3 Wire `handle_event("create_series", ...)` → `Catalog.create_series/1`; refresh series list on success
- [x] 8.4 Write tests for "Add Volume": creates volume for volumed series; rejects duplicate number; action absent for flat series
- [x] 8.5 Add "Add Volume" form/modal to `SeriesManagementLive` (shown only when series.format == "volumed")
- [x] 8.6 Wire `handle_event("create_volume", ...)` → `Catalog.create_volume/2`
- [x] 8.7 Write tests for PDF upload flow: successful upload + confirm creates chapter with correct attrs; extraction failure shows error message; temp file deleted on both success and failure
- [x] 8.8 Add `allow_upload(:chapter_pdf, accept: ~w(.pdf), max_entries: 1)` to `SeriesManagementLive` mount
- [x] 8.9 Add upload zone UI: file input / drag-and-drop area, `global_number` integer field, optional `volume_number` field (shown only for volumed series)
- [x] 8.10 Implement `handle_event("validate_upload", ...)` for LiveView upload validation
- [x] 8.11 Implement preview step: on upload, run `consume_uploaded_entries` → `PdfImporter.import/2`; display extracted title + word_count; hold result in socket assigns pending confirmation
- [x] 8.12 Implement `handle_event("confirm_chapter", ...)`: call `Catalog.create_chapter/3` with previewed attrs; show success flash; reset upload state
- [x] 8.13 Run full test suite; fix any regressions

## 9. Docker

- [ ] 9.1 Add `poppler-utils` to the `apt-get install` line in the runtime stage of the root `Dockerfile`
- [ ] 9.2 Verify locally: `docker build` succeeds and `pdftotext --version` is runnable in the image

## 10. Scrapper Handoff Document

- [ ] 10.1 Write `docs/scrapper-db-migration-explore.md`: a ready-to-use `/opsx:explore` prompt for the follow-on scrapper DB integration change, covering current scrapper write path (`.md` files), new DB schema (series/volumes/chapters), integration options (Python SQLite client vs Phoenix API endpoint), and key open questions

## 11. Deploy & Verify

- [ ] 11.1 Deploy new Docker image to production (includes `poppler-utils` and updated systemd unit) — `systemctl restart rpd-vaccum` triggers the full automated sequence: migrate → seed → finalize → start server
- [ ] 11.2 Smoke-test: series list loads, chapter renders, read progress preserved, PDF upload creates a chapter
