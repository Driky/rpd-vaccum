## Context

The scrapper pipeline is an Oban job graph. A coordinator job (`ScrapeSeriesPage`) fans out
to fetch/parse/store workers. Workers pass a `coordinator_job_id` down through job args so
child logs are collected on the coordinator's PubSub topic. Lineage is tracked in
`scrape_job_lineage` so two recursive CTEs — `pipeline_active?` and `pipeline_final_state` —
can determine when the whole pipeline is done.

Current state:
- Only fetch workers (`FetchSeriesMeta`, `FetchChapterList`, `FetchCover`,
  `FetchChapterContent`) emit log lines. All parse and store workers are silent.
- `FetchChapterContent` breaks the chain: it enqueues `ParseChapterContent` without the
  `coordinator_job_id` and without calling `record_lineage`. The orphaned subtree
  (`ParseChapterContent` → `StoreChapterContent`) is invisible to the recursive CTEs.
- The `level` field is stored in `scrape_job_logs` and broadcast in PubSub but stripped
  before reaching the UI; `log_viewer` renders all entries in one muted colour.

## Goals / Non-Goals

**Goals:**
- Fix premature pipeline-done signal for Madara (external-fetch) series.
- Every meaningful pipeline operation emits at least one log line with structured context.
- The UI renders log entries with level-appropriate colour and a clear per-entry marker.

**Non-Goals:**
- Changing the Oban job graph topology or adding new workers.
- Migrating the DB schema (no new columns or tables needed).
- Retroactively colouring pre-existing log entries in the DB.

## Decisions

### 1. Fix coordinator chain in the existing workers rather than a new routing layer

**Decision**: Patch `FetchChapterContent` to pass `coordinator_job_id` to
`ParseChapterContent`, and `ParseChapterContent` to pass it to `StoreChapterContent`.
Call `WorkerHelper.record_lineage` at each handoff.

**Alternatives considered**:
- Introduce a wrapper/router worker — adds complexity and a new job type with no behaviour change.
- Store coordinator_job_id in the raw/parsed result rows and look it up — indirect, brittle.

**Rationale**: The fix is surgical (two workers, two missing lines each). It follows the
pattern already established by every other worker in the pipeline.

### 2. Extend `level` to include `success` (convention only, no migration)

**Decision**: Use four level values — `info` (action starting), `success` (operation
completed), `warn` (partial/skipped), `error` (failure). The `level` column is a free-text
field; no migration is needed.

**Alternatives considered**:
- Keep `info` for both starting and completion, detect intent from keywords in the message —
  fragile and couples the renderer to message content.
- Add a DB check constraint — unnecessary strictness; would require a migration.

**Rationale**: Cleanest semantic split. The renderer only needs to switch on four values.
Existing `info` rows from before this change render as blue (action colour) — visually
acceptable for historical entries.

### 3. Structured `[Category] verb details` message format (convention, not parsed)

**Decision**: All workers format messages as `[Category] verb details`. The renderer does
NOT parse the category tag — it colours by `level` only. The bracket tag is purely for
human readability.

**Alternatives considered**:
- Separate `category` column in DB — schema change, more complexity.
- Parse `[...]` in the renderer to style the tag differently — fragile.

**Rationale**: Simple, zero-migration, consistent. The colourisation is already fully
expressed by `level`; the bracket tag adds human context without coupling renderer and format.

### 4. Thread `level` through the full LiveView stack

**Decision**: `load_job_logs/1` returns `[%{level: String.t(), message: String.t()}]`.
`ScrapperLive.scrape_log` and `JobsLive.job_logs` become lists of maps.
`log_viewer` receives `log :: [map()]` and renders each entry with colour from `level`.

**Alternatives considered**:
- Keep logs as `[String.t()]` and prefix level as a sigil character in the message —
  couples format to transport and pollutes the DB message text.

**Rationale**: The `level` is already in the DB and PubSub payload; threading it through is
mechanical and lets each layer stay ignorant of colour logic.

### 5. `›` (U+203A) as the per-entry start marker

**Decision**: Prepend `›` in the rendered HTML (not in the DB message). It is a fixed
leading character in each log `<div>`, styled with the level colour.

**Rationale**: Narrow right-pointing angle quotation mark — visually unambiguous, not used
in log content, renders cleanly in monospace. Added in the template, not stored, so it costs
nothing at the log-call sites.

## Risks / Trade-offs

- **Historical log entries**: existing DB rows with `level = 'info'` will be rendered as
  blue (action colour). This is slightly misleading for completion messages already stored,
  but acceptable — they all pre-date this change and will age out via the retention job.
- **Coordinator chain fix changes `pipeline_active?` behaviour**: `ParseChapterContent` and
  `StoreChapterContent` jobs for Madara series will now be counted. For large series (hundreds
  of chapters), the UI may show `:running` significantly longer than before the fix — this is
  correct behaviour, not a regression.
- **Word count in `store_chapter_inline`**: `SpawnChapterFetch` currently discards the
  `coordinator_job_id` inside `store_chapter_inline`. After the fix the private fn needs the
  `coordinator_job_id` passed in so it can log against the coordinator topic.

## Migration Plan

No DB migration. Deploy is a single release containing the patched workers and updated
LiveView components. Rollback restores silent logging and the pre-existing premature-done
behaviour — no data is lost.
