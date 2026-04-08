## Context

The reader app stores chapter content as Markdown files under `chapters/{slug}/chapter-{nnnn}.md`. `Catalog` reads and parses these on every request. A SQLite database already exists (via `ecto_sqlite3`) for user accounts, passkeys, read progress, and app settings — but chapters are entirely filesystem-based.

The goal is to move chapters into SQLite to enable querying and to support PDF import. The scrapper currently writes `.md` files; it is **not** updated in this change. A seed task bridges the gap: it reads existing files and populates the new tables. After this change the scrapper continues writing files, and the seed task can be re-run on demand until a follow-on change migrates the scrapper.

## Goals / Non-Goals

**Goals:**
- Chapter content queryable from SQLite
- PDF file → chapter record via the series management UI (admin only)
- Pluggable PDF extraction (`PdfExtractor` behaviour) and text processing (`PdfProcessor` behaviour)
- Admin-only restriction on series management
- `poppler-utils` available in the Docker runtime image

**Non-Goals:**
- Scrapper writing directly to the database (deferred)
- Cover image upload or storage in DB (covers remain on disk)
- Full-text search over chapter content (future)
- Scrapper API or webhook integration

## Decisions

### D1 — Store both `content` (markdown) and `content_html` (pre-rendered HTML)

`content_html` is what the LiveView renders (`{raw(@chapter.html)}`). Storing it pre-rendered avoids running Earmark on every chapter read. `content` (canonical markdown) is stored alongside for future re-processing (search indexing, re-rendering, word count recalculation).

**Alternative considered:** Store markdown only, render at query time. Rejected: no benefit over the current file approach; adds latency.

**Alternative considered:** Store HTML only. Rejected: loses the canonical source; re-processing PDFs or updating rendering would require re-import.

### D2 — `global_number` is the URL key; `volume_number` is display-only

URL structure (`/serie/:slug/:chapter`) is unchanged. `global_number` is unique within a series and maps to the `:chapter` URL param. `volume_number` (nullable) is the chapter's ordinal within its volume — used only for display ("Vol 2 · Ch 3"). This avoids changing routes, `push_patch` calls, or `read_chapters` query patterns.

**Alternative considered:** Use `chapter_id` as the URL key. Rejected: breaks all existing bookmarks/links and complicates navigation.

### D3 — `read_chapters` references `series_id` (FK) instead of `series_slug` (string)

`series_slug` is replaced by `series_id` (integer FK to `series`). `chapter_number` is renamed `global_number` for clarity. A data migration converts existing rows by joining on `series.slug`. The unique index constraint and query patterns are otherwise unchanged.

**Alternative considered:** Add `series_id` column while keeping `series_slug` for backwards compat. Rejected: unnecessary complexity; this is a personal app with a single owner and no external API consumers.

### D4 — `PdfExtractor` and `PdfProcessor` are both behaviours, each configurable globally and overridable per series

Both extraction (getting text out of a PDF) and processing (parsing that text into structured chapter data) are pluggable. The default extractor is `Pdftotext` (system call to `pdftotext -layout`). The default processor is `Standard` (strips page numbers / word-count footers, detects title from first line, normalises paragraphs).

Per-series override: `series.pdf_processor` (nullable string atom). When set, it takes precedence over the application config default. `pdf_extractor` is not per-series (extraction quality is independent of publisher format).

**Alternative considered:** Single pluggable `PdfImporter` strategy that combines extraction + processing. Rejected: extraction (binary → text) and processing (text → structured data) are independent concerns. Different publishers may need the same extractor but a different processor.

### D5 — PDF upload via Phoenix LiveView `allow_upload`

The chapter upload uses Phoenix LiveView's built-in file upload (`allow_upload/3`, `consume_uploaded_entries/3`). The uploaded file is saved to a temp path, passed to `PdfExtractor`, then immediately deleted. No permanent storage of the original PDF.

**Alternative considered:** Separate HTTP upload endpoint. Rejected: unnecessary complexity; LiveView uploads are well-supported and keep the flow entirely in the LiveView process.

### D6 — Automated migration orchestration via `RpdReader.Release`

The systemd unit already calls `./bin/rpd_reader eval "RpdReader.Release.migrate()"` as an `ExecStartPre` step, mounting only `/app/data`. Seeding requires `/app/chapters`, which is not mounted in that step.

Rather than requiring manual intervention, a second `ExecStartPre` step is added to the systemd unit that mounts both volumes and calls `RpdReader.Release.migrate_and_seed/0`. This function:
1. Runs all pending Ecto migrations (idempotent via Ecto.Migrator)
2. Seeds series/chapters from the filesystem (upserts — idempotent)
3. Backfills `read_chapters.series_id` + `global_number` from old columns
4. Finalizes `read_chapters`: enforces NOT NULL, adds FK, drops old columns — guarded by a column-existence check so it is safe to run on every restart

`load_app/0` (already used by `migrate/0`) is sufficient: Ecto Repo operations, `File` calls, and Earmark (pure function, no process needed) all work under `Application.load`.

The first `ExecStartPre` step (`migrate()`, data-only) is kept so that future schema migrations can run without needing the chapters volume.

`mix rpd.seed_from_files` is retained as a standalone Mix task for re-syncing after scraper runs.

**Alternative considered:** Embed seed logic inside Ecto migration 2.4b. Rejected: the migration ExecStartPre step does not mount `/app/chapters`, so the migration container cannot read chapter files.

## Risks / Trade-offs

- **`pdftotext` output quality is unknown until tested against real PDFs.** `Standard` processor may need iteration. Mitigation: `PdfProcessor` behaviour makes swapping trivial; preview step in the UI shows extracted title and word count before saving.
- **Adding `poppler-utils` increases Docker image size (~15 MB).** Acceptable for a personal app.
- **Scrapper still writes `.md` files after this change.** New scraped chapters won't appear automatically; `migrate_and_seed` must be triggered (i.e. a service restart) or `mix rpd.seed_from_files` run manually. Mitigation: deferred scrapper migration is tracked as a follow-on.
- **`migrate_and_seed` runs on every service restart.** The seed and finalization steps are idempotent, so this is safe but adds a few seconds to startup. Acceptable for a personal app.

## Migration Plan

1. Deploy new Docker image (includes `poppler-utils` and updated systemd unit)
2. systemd `ExecStartPre` runs `Release.migrate()` → creates new tables, adds nullable columns to `read_chapters`
3. systemd `ExecStartPre` runs `Release.migrate_and_seed()` (both volumes mounted) → seeds series/chapters, backfills and finalizes `read_chapters`
4. Server starts — no manual steps required
5. Old `chapters/` files remain in place (covers still served from disk); nothing is deleted

**Rollback:** Revert to previous image. The `chapters/` filesystem is untouched throughout; the old file-based `Catalog` is restored by the rollback. New tables are harmless if left in place.

## Open Questions

- None — all design decisions resolved during pre-implementation exploration.
