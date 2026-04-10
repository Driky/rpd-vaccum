## Context

The scrapper and reader run in the same Docker container. The scrapper is already triggered by `ScrapperLive` via `Port.open`, which streams stdout line-by-line. The PDF import path (`PdfExtractor.Pymupdf` → `PdfImporter`) already follows the pattern of "Python outputs raw content, Elixir renders HTML and writes DB." This change extends that same pattern to web scraping, replacing the current write-to-disk → seed-on-restart loop.

Current state:
- Scrapper writes `.md` + `meta.json` files to `/app/chapters/`
- `SeedFromFiles` reads those files on restart and upserts to DB with Earmark-rendered HTML
- New chapters are invisible to the reader until a restart or manual seed

## Goals / Non-Goals

**Goals:**
- Newly scraped chapters are readable in the reader immediately after scraping completes
- The reader is the sole writer to the DB (Ecto changesets, Earmark for HTML)
- Progress display in `ScrapperLive` remains fully functional and readable
- Incremental scraping: skip chapters already in the DB

**Non-Goals:**
- Gap-filling (chapters missing in the middle of a series) — deferred
- Retiring `SeedFromFiles` entirely — kept as a historical bootstrap / disaster recovery tool
- Changing cover image storage — covers remain on disk
- Changing how volumed chapters work — `volume_id` stays null for scraped chapters

## Decisions

### Decision 1: JSONL as the wire format

Each stdout line from the scrapper is a JSON object with a `type` field:
- `{"type": "log", "message": "..."}` — progress shown in UI
- `{"type": "series", "slug": "...", "title": "...", "synopsis": "..."}` — series metadata
- `{"type": "chapter", "number": N, "title": "...", "content": "...", "word_count": N}` — chapter data
- `{"type": "done", "total": N, "new": N, "skipped": N}` — completion
- `{"type": "error", "message": "..."}` — failure

**Why JSONL over alternatives:**
- Single JSON blob: doesn't stream; user sees no progress until scraping completes
- Separate stderr/stdout: `Port.open` uses `:stderr_to_stdout`, so stderr is already merged
- Named pipes / sockets: overcomplicated for a single-container setup

`ScrapperLive` handles each line with `Jason.decode/1`. Non-JSON lines (e.g., unexpected Python tracebacks) fall back to plain log display.

### Decision 2: `--last N` for incremental scraping

`ScrapperLive` queries `Catalog.last_chapter_number(series_slug)` before opening the Port and passes `--last N`. The scrapper skips chapters with `number ≤ N`.

**Why `--last N` over passing a full list:**
- Passing all chapter numbers is verbose and grows unbounded for long series
- `--last N` is correct for the 99% case (linear scraping of a live series)
- Gaps are deferred to a future change; `--last 0` (or omitting the flag) fetches all

### Decision 3: Reader owns all DB writes

`ScrapperLive` calls `Catalog.upsert_series/1` and `Catalog.upsert_scraped_chapter/2` as JSONL lines arrive. Earmark renders `content_html` in Elixir.

**Why not direct SQLite from Python:**
- Mirrors the existing PDF import pattern (already proven)
- Ecto changesets validate data; Earmark renders HTML consistently
- Eliminates schema drift risk: Python never touches the DB schema

### Decision 4: Port line buffer increase

Chapter content can exceed 10,000 characters (2,000-word chapters). The current `{:line, 4096}` in `Port.open` would split long JSON lines across multiple messages, breaking `Jason.decode/1`.

**Decision:** Increase port line buffer to `{:line, 524_288}` (512 KB). Chapters larger than 512 KB are pathological and not expected for web novels.

### Decision 5: `upsert_series/1` only updates scrapper-owned fields

The series upsert updates only `title`, `synopsis`, and `updated_at` on conflict. Fields like `format`, `pdf_processor`, and `source` are set only on insert and never overwritten by the scrapper.

**Why:** Protects admin-edited fields from being clobbered on re-scrape.

### Decision 6: Remove `SeedFromFiles` from automatic startup

`Release.migrate_and_seed/0` is replaced with `Release.migrate/0` in the systemd unit. `SeedFromFiles` remains as a callable Mix task for historical data bootstrap. It is never called automatically going forward.

## Risks / Trade-offs

- [JSONL line too large for buffer] → Mitigated by increasing buffer to 512 KB (Decision 4). Risk remains for unusually long chapters; if hit, the line is dropped and a parse error is logged.
- [Scrapper crash mid-batch] Some chapters written, others not → Upserts are idempotent; re-running with a new `--last N` recovers correctly. No cross-chapter transaction needed.
- [Series not yet in DB when first chapter arrives] → The scrapper emits `series` before any `chapter` lines. `upsert_series/1` runs first. `upsert_scraped_chapter/2` can rely on the series existing.
- [.md files left on disk from old scrapes] → Harmless; `SeedFromFiles` is no longer run automatically, so they won't be re-imported. Can be cleaned up manually.

## Migration Plan

1. Deploy updated scrapper (JSONL output, `--last N` flag, no file writes) and updated reader together in the same image build.
2. No data migration needed: existing chapters are already in the DB from previous `SeedFromFiles` runs.
3. Update systemd unit: replace `migrate_and_seed` pre-start step with `migrate` only.
4. Verify: scrape a series → chapters appear without restart.
5. Rollback: revert image + restore systemd unit to `migrate_and_seed`. Existing `.md` files are still on disk; `SeedFromFiles` will re-sync the DB on next restart.

## Open Questions

- Should `log` lines from the scrapper include a machine-readable `chapter_number` field alongside the human-readable `message`? Useful if `ScrapperLive` wants to show a progress bar. Not needed for MVP.
- Should `SeedFromFiles` be called explicitly in the systemd unit after a fresh deploy (first boot with no DB)? Currently handled by the `migrate_and_seed` pre-start; with this change, a fresh deploy with no existing DB would have an empty chapter list until chapters are scraped. Acceptable for a personal project; worth documenting in the deployment runbook.
