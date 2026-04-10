## 1. Scrapper — JSONL output

- [ ] 1.1 Add `--last N` flag to `scrapper scrape` CLI command (default 0)
- [ ] 1.2 Replace `writer.write_chapter()` and `writer.write_meta()` calls in the `scrape` command with JSONL `print()` calls to stdout
- [ ] 1.3 Emit `{"type": "series", ...}` line after fetching series metadata
- [ ] 1.4 Emit `{"type": "log", ...}` lines for all progress messages (replace raw `click.echo` / `print` calls)
- [ ] 1.5 Emit `{"type": "chapter", ...}` line per downloaded chapter (number, title, content, word_count)
- [ ] 1.6 Emit `{"type": "done", ...}` line on successful completion
- [ ] 1.7 Emit `{"type": "error", ...}` line and exit non-zero on failure
- [ ] 1.8 Implement `--last N` skip logic: skip chapters where number ≤ N; emit a log line for the skipped range
- [ ] 1.9 Remove `.md` and `meta.json` write functions from `writer.py`
- [ ] 1.10 Run `uv run ruff check src/` and fix any issues

## 2. Reader — Catalog functions

- [ ] 2.1 Add `Catalog.last_chapter_number/1` — returns MAX(global_number) for a series slug, or 0 if no chapters
- [ ] 2.2 Add `Catalog.upsert_series/1` — insert or update series by slug; on conflict update only title, synopsis, updated_at; insert with source="scraped", format="flat"
- [ ] 2.3 Add `Catalog.upsert_scraped_chapter/2` — upsert chapter on (series_id, global_number); render content_html via Earmark; set source="scraped", volume_id=nil
- [ ] 2.4 Write tests for `last_chapter_number/1`
- [ ] 2.5 Write tests for `upsert_series/1` (new series, existing series — confirm format not overwritten)
- [ ] 2.6 Write tests for `upsert_scraped_chapter/2` (insert, update)

## 3. Reader — ScrapperLive JSONL parsing

- [ ] 3.1 Increase Port line buffer from `{:line, 4096}` to `{:line, 524_288}`
- [ ] 3.2 Query `Catalog.last_chapter_number/1` before opening the Port; build `--last N` arg
- [ ] 3.3 Replace ANSI-strip-and-log logic with `Jason.decode/1` dispatch on each line
- [ ] 3.4 Handle `log` type: append message to scrape_log (preserves existing UI behaviour)
- [ ] 3.5 Handle `series` type: call `Catalog.upsert_series/1`
- [ ] 3.6 Handle `chapter` type: call `Catalog.upsert_scraped_chapter/2`; append progress message to scrape_log
- [ ] 3.7 Handle `done` type: show summary in UI
- [ ] 3.8 Handle `error` type: show error in UI
- [ ] 3.9 Handle non-JSON fallback: append raw line to scrape_log (no crash)
- [ ] 3.10 Write tests for ScrapperLive JSONL parsing (unit-test the handle_info clauses)

## 4. Reader — Remove SeedFromFiles from startup

- [ ] 4.1 Change `Release.migrate_and_seed/0` to call only `Repo.migrate/0` (remove `SeedFromFiles.seed()` call)
- [ ] 4.2 Update `deploy/rpd-vaccum.service` ExecStartPre to use `migrate` instead of `migrate_and_seed`
- [ ] 4.3 Update `deploy/HOWTO.md` to document that `mix rpd.seed_from_files` is now a manual-only tool

## 5. Verification

- [ ] 5.1 Run `mix precommit` (compile + format + credo + test) — fix any failures
- [ ] 5.2 Manually test: scrape a known series URL → confirm chapters appear in reader without restart
- [ ] 5.3 Manually test incremental scrape: scrape same series again → confirm `--last N` skips existing chapters, only new ones written
- [ ] 5.4 Manually test progress log: confirm scrape log in UI remains readable with JSONL changes
