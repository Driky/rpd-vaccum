## Why

The scrapper still writes Markdown files to disk and the reader seeds from them on each restart, meaning newly scraped chapters only appear after a service restart or a manual seed run. This change makes newly scraped chapters appear in the reader immediately by having the scrapper stream structured data to stdout and letting the reader own all DB writes.

## What Changes

- **BREAKING** `scrapper scrape` no longer writes `.md` files or `meta.json` to disk; it emits JSONL to stdout instead
- `scrapper scrape` gains a `--last N` flag; chapters with number ≤ N are skipped (incremental scraping without re-downloading already-stored content)
- `ScrapperLive` parses JSONL lines from the Port stream and writes each chapter to the DB as it arrives, using Earmark to render `content_html` (same as the PDF import path)
- New Catalog functions: `last_chapter_number/1`, `upsert_series/1`, `upsert_scraped_chapter/2`
- Cover images remain on disk; `SeedFromFiles` is retained for historical bootstrap but is no longer called on normal startup for new chapters
- `writer.py` `.md` and `meta.json` write functions are removed

## Capabilities

### New Capabilities

- `web-scraping`: JSONL-based pipeline for streaming scraped chapter data from the Python scrapper to the Elixir reader. Covers the JSONL wire format, `--last N` skip flag, ScrapperLive JSONL parsing, and Catalog upsert functions for series and scraped chapters.

### Modified Capabilities

- `chapter-storage`: The "Seed task populates DB from filesystem" requirement changes — `SeedFromFiles` is no longer the write path for newly scraped chapters. It remains available as a historical bootstrap tool but is removed from the normal startup sequence (`migrate_and_seed`).

## Impact

- `scrapper/src/scrapper/cli.py` — `scrape` command rewritten to emit JSONL
- `scrapper/src/scrapper/writer.py` — `.md` and `meta.json` write paths removed
- `reader/lib/rpd_reader_web/live/scrapper_live.ex` — JSONL line parsing, DB writes per chapter
- `reader/lib/rpd_reader/catalog.ex` — three new functions
- `reader/lib/rpd_reader/release.ex` — `migrate_and_seed` changed to call only `migrate`; seed is no longer automatic
- `chapters/{slug}/` directories become cover-image-only; no `.md` files created going forward
