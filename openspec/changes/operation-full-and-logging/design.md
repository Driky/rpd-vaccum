## Context

`OperationDispatcher` routes scrape operations based on `artifact` + `operation` + `scope`. The UI exposes three operations (`fetch`, `parse`, `full`) but `route/5` has no clause for `"full"`, causing a `FunctionClauseError` crash on every attempt.

A critical existing behaviour shapes this design: **all fetch workers already auto-chain their parse worker on success** — `FetchChapterContent` always enqueues `ParseChapterContent`, `FetchChapterList` always enqueues `ParseChapterList`, `FetchSeriesMeta` always enqueues `ParseSeriesMeta`. Option B (fetch triggers parse) is already the live architecture.

This means `"full"` is not the missing "fetch + parse" pairing — `"fetch"` already does that. The meaningful role for `"full"` is narrower: covering the combined missing-raw + missing-catalog gap that neither `fetch + missing` nor `parse + missing` alone addresses.

## Goals / Non-Goals

**Goals:**
- Make `"full"` a valid, non-crashing operation for all artifacts and scopes
- Give `chapters + full + missing` unique useful semantics
- Emit structured progress logs (start + summary) from every dispatcher route
- Keep the log viewer always visible, starting collapsed

**Non-Goals:**
- Changing the auto-chain behaviour in fetch workers
- Supporting `cover + full` (no parse step exists for cover)
- Changing the meaning or behaviour of `fetch` or `parse` operations

## Decisions

### Decision 1: `"full"` routes for non-chapter artifacts

`chapter_list + full` and `series_meta + full` are **aliases for their `fetch` counterparts**. Since fetch already chains parse, there is no behavioural difference. The dispatcher routes `"full"` to the same code path as `"fetch"` for these artifacts.

Alternative considered: define `"full"` as "re-fetch + re-parse from scratch". Rejected — re-fetch already triggers re-parse via auto-chain; there is no separate "force re-parse" problem to solve.

### Decision 2: `"full"` routes for `chapters`

| Scope | `full` behaviour |
|---|---|
| `all` | Alias for `fetch + all` (already fetches + auto-parses every chapter) |
| `range` | Alias for `fetch + range` (already fetches + auto-parses range) |
| `missing` | **Dual dispatch**: enqueue `fetch(missing)` + `parse(missing)` from the same dispatcher run |

For `chapters + full + missing`:
- `fetch(missing)` enqueues `FetchChapterContent` for chapters with no raw result. Each fetch auto-chains `ParseChapterContent` on success.
- `parse(missing)` enqueues `ParseChapterContent` for chapters with raw but no catalog entry.
- No overlap or race: the chapters targeted by `parse(missing)` already have raw data; the chapters targeted by `fetch(missing)` have no raw data yet and are not selected by `parse(missing)`.
- Both dispatches happen immediately within the same dispatcher `perform/1` call.

Alternative considered: single dispatcher enqueues fetches with a flag that triggers an extra parse sweep when all fetches complete. Rejected — requires coordination logic not present in the codebase (no Oban Pro workflows).

### Decision 3: `cover + full` disabled in the UI

The `cover + full` radio combination is disabled in `SeriesAdminShowLive` alongside the existing `cover + parse` disable. No dispatcher clause is added for `cover + full` — the UI prevents it from being submitted.

### Decision 4: Dispatcher progress logging

Every `route/5` clause logs:
- **Start**: `[Artifact] Starting <operation> (<scope>)` at level `info`
- **Summary**: `[Artifact] Done — N job(s) enqueued` or `[Artifact] Nothing to do` at level `info` or `success`

For `chapters + full + missing`, two summary lines are emitted: one for the fetch pass, one for the parse pass.

The `coordinator_job_id` is passed to all `WorkerHelper.log/4` calls so logs appear on the coordinator's PubSub channel.

### Decision 5: Log viewer always rendered, starts collapsed

The `<%= if @active_jobs != [] do %>` guard in `SeriesAdminShowLive` is removed. The `job_log_viewer` component is rendered unconditionally (like `health_section` and `metadata_section`), defaulting to collapsed. It auto-expands when a job is dispatched (same mechanism as current expand-on-activity logic). An empty state message ("No jobs yet") is shown when `active_jobs` is empty.

## Risks / Trade-offs

- **`full + missing` double-count in logs**: Two summary lines for one "full" operation may be confusing. Mitigation: prefix each summary with `[fetch pass]` / `[parse pass]`.
- **`all` and `range` scope for `full` are `fetch` aliases**: Operators expecting `full` to do something different from `fetch` for these scopes may be surprised. Mitigation: document in the UI label/tooltip that `full` = fetch+parse, and that fetch already chains parse.
- **Log viewer always rendered**: Adds a DOM element to every series admin page load even when there are no jobs. The component is lightweight (empty list render) — acceptable.
