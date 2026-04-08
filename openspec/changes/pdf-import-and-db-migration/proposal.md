## Why

Chapter content is stored as flat Markdown files on disk, which makes querying impossible and forces full directory scans on every series listing. Adding support for PDF-sourced chapters (novels distributed as PDFs) requires a proper storage layer — the filesystem has no import workflow.

## What Changes

- **BREAKING** Move chapter and series storage from the filesystem to SQLite; `Catalog` module switches from file reads to DB queries
- **BREAKING** Update `read_chapters` table: replace `series_slug` string + `chapter_number` integer with `series_id` FK + `global_number` integer
- New Ecto schemas: `Series`, `Volume`, `Chapter`
- New Mix task `mix rpd.seed_from_files` to migrate existing Markdown chapters into the DB
- New `PdfExtractor` behaviour + `Pdftotext` implementation (calls `pdftotext` CLI)
- New `PdfProcessor` behaviour + `Standard` implementation (parses raw text into structured chapter data)
- Extend `SeriesManagementLive`: create series, create volumes, upload PDF chapters
- Move `/series-management` route to `require_admin_user` (was `require_authenticated_user`)
- Add `poppler-utils` to the Docker runtime image
- Produce `docs/scrapper-db-migration-explore.md`: a ready-to-use `/opsx:explore` prompt for the follow-on scrapper DB integration change (scrapper write path is unchanged in this change; `mix rpd.seed_from_files` bridges the gap in the interim)

## Capabilities

### New Capabilities

- `chapter-storage`: Ecto-backed storage for series, volumes, and chapters; replaces filesystem reads in `Catalog`
- `pdf-import`: Upload a PDF file through the series management UI; extract and store as a chapter using pluggable extractor and processor strategies

### Modified Capabilities

- `series-management`: Series management page gains create-series, create-volume, and add-chapter-from-PDF actions; access restricted to admin users

## Impact

- **`reader/lib/rpd_reader/catalog.ex`** — full rewrite from filesystem to DB queries
- **`reader/lib/rpd_reader_web/live/series_management_live.ex`** — extended with new actions
- **`reader/lib/rpd_reader_web/router.ex`** — `/series-management` moved to admin live_session
- **`reader/priv/repo/migrations/`** — new migrations for `series`, `volumes`, `chapters`; alter `read_chapters`
- **`Dockerfile`** — add `poppler-utils` to runtime stage
- New modules: `RpdReader.PdfExtractor`, `RpdReader.PdfExtractor.Pdftotext`, `RpdReader.PdfProcessor`, `RpdReader.PdfProcessor.Standard`
- New Mix task: `Mix.Tasks.Rpd.SeedFromFiles`
- New doc: `docs/scrapper-db-migration-explore.md`
