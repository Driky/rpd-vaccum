# Scrapper DB Integration — Explore Prompt

This file is a ready-to-use `/opsx:explore` prompt for the follow-on change that migrates the scrapper to write chapter data directly to the SQLite database instead of Markdown files.

---

## Prompt

```
/opsx:explore

## Context

The `rpd-vaccum` monorepo has two sub-projects:
- `reader/` — Phoenix/LiveView app (Elixir)
- `scrapper/` — CLI scraper (Python, UV)

In the `pdf-import-and-db-migration` change, chapters were moved from Markdown files to a SQLite database. The `series`, `volumes`, and `chapters` tables now live in `reader/priv/repo/migrations/`. Chapter content is stored in `chapters.content` (markdown) and `chapters.content_html` (pre-rendered HTML).

The **scrapper still writes Markdown files** (`chapters/{slug}/chapter-{nnnn}.md`) and does not touch the database. After deployment, `RpdReader.Release.migrate_and_seed/0` re-reads the Markdown files and upserts them into the DB. This works but is manual: newly scraped chapters don't appear until the service is restarted or `mix rpd.seed_from_files` is run.

## Goal of this explore session

Design a follow-on change that makes the scrapper write chapters **directly to the SQLite database**, eliminating the seed step for new chapters. After this change:
- New chapters scraped from RoyalRoad appear in the reader immediately.
- The seed step (`SeedFromFiles`) becomes redundant for new chapters (it can remain for historical data bootstrap or be retired).

## Current scrapper write path

Key files to read:
- `scrapper/src/scrapper/cli.py` — main CLI entry point, `scrape` command
- `scrapper/src/scrapper/client.py` — HTTP scraping logic, produces `ChapterData` objects
- `scrapper/src/scrapper/writer.py` (if it exists) — writes `.md` files

The scrapper:
1. Fetches chapters from the Royal Road API / HTML
2. Converts to Markdown
3. Writes `chapters/{slug}/chapter-{nnnn}.md`
4. Updates `chapters/{slug}/meta.json` (last_scraped_at, chapter count, etc.)

## New DB schema (in `reader/priv/repo/migrations/`)

Tables relevant to the scrapper:
- `series` — slug, title, format, synopsis, source, timestamps
- `volumes` — series_id FK, number, title, timestamps
- `chapters` — series_id FK, volume_id nullable FK, global_number, volume_number nullable, title, content, content_html, word_count, source, timestamps

The `source` field distinguishes scraped chapters (`"scraped"`) from PDF-imported ones (`"pdf"`).

The SQLite database is at the path configured by `DATABASE_PATH` env var (default `reader/priv/repo/db.sqlite3` in dev; `/app/data/db.sqlite3` in prod).

## Integration options to evaluate

### Option A: Python SQLite client (direct DB writes)

The scrapper uses Python's built-in `sqlite3` module to write directly to the SQLite file.

Pros:
- No network dependency
- Atomic writes
- Simple — no API to build or maintain

Cons:
- Python and Elixir must agree on the DB path
- Bypasses Ecto validations/callbacks
- Risk of schema drift if migrations evolve without updating the scrapper
- Requires the scrapper to run on the same host as the DB file (breaks if DB is ever remote)

### Option B: Phoenix API endpoint (HTTP POST)

The reader exposes an authenticated HTTP endpoint (e.g., `POST /api/chapters`) that accepts chapter data and calls `Catalog.create_chapter/3` internally. The scrapper POSTs JSON to this endpoint.

Pros:
- Goes through Ecto changeset validation
- Decoupled — scrapper doesn't need DB access
- Could run scrapper remotely
- Easier schema evolution (Elixir owns the schema)

Cons:
- Requires an API key / authentication scheme
- More moving parts (the reader must be running when the scrapper runs)
- Additional endpoint to maintain

### Option C: Hybrid — SQLite direct + schema version check

Like Option A but the scrapper reads a `schema_version` from the DB (via a `schema_migrations` table) and fails fast if the version is newer than it expects.

## Key open questions

1. **Where does the scrapper run?** Same host as the reader (can access the DB file), or a separate machine? This is the deciding factor between Option A and B.

2. **Should the seed step (`SeedFromFiles`) be retired or kept as a fallback?** If the scrapper writes to DB directly, `migrate_and_seed` on restart is redundant for new chapters. But it's useful for the initial historical import and disaster recovery.

3. **HTML rendering**: The reader pre-renders HTML (`content_html`). Should the scrapper call Earmark (not available in Python) or should the reader expose an endpoint to convert Markdown to HTML? Or should HTML rendering move to query time instead of storage?

4. **Word count**: Currently computed by `SeedFromFiles` when parsing `.md` files. If the scrapper writes to DB, it should compute word count in Python (simple to implement).

5. **meta.json**: After this change, should `meta.json` be retired? Currently used for title/synopsis overrides and cover metadata. The `series` table has a `synopsis` field. Cover files remain on disk in any case.

6. **Backwards compatibility**: During the transition, should both the `.md` file write path and the DB write path be active? Or is a clean cutover preferred?

7. **volumes**: The scrapper doesn't know about volumes (a reader-side concept). If a series is volumed in the DB, how does the scrapper assign `volume_id`? Probably leave `volume_id` null for scraped chapters (volume assignment is a manual admin action).

## What to produce from this explore

1. A recommended integration option with rationale.
2. A migration plan for the scrapper (Python changes required).
3. A migration plan for the reader (any new endpoints or schema changes needed).
4. Identification of any new risks or open questions not listed above.
5. A draft proposal for the follow-on change.
```
