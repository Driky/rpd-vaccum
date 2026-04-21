## Context

`SeriesManagementLive` currently handles: series list display, metadata overrides (title/synopsis), volume management, PDF import, and series delete. This change migrates all except the list display to a dedicated per-series page. After this change, `SeriesManagementLive` is deleted.

## Goals / Non-Goals

**Goals:**
- Unified per-series admin page: health, metadata, volumes, delete, log viewer, operations stub
- Clean removal of `SeriesManagementLive`

**Non-Goals:**
- Operations panel UI (series-operations-panel change)
- Chapter list admin section (admin-chapter-list-cleanup change)

## Decisions

### 1. Inline metadata form, not modal

The existing metadata edit uses a modal (opened via `open_edit`). On a dedicated page there is space for an inline form — no modal overhead, simpler state management.

### 2. Series-scoped log viewer

On mount, query `oban_jobs` WHERE `args->>'series_id' = series_id AND state IN ('available','executing','scheduled','retryable')`. Subscribe to PubSub for each active job. Same multi-job selector pattern as `admin-series-list`. Scoping by `series_id` arg means only jobs for this series appear — coordinator jobs don't carry `series_id` directly, so only child jobs (FetchChapterContent, ParseChapterContent, etc.) appear. On `:job_state` terminal event, remove from active list.

### 3. Operations stub

A clearly labeled placeholder section ("Operations — coming soon") prevents the page from feeling incomplete while `series-operations-panel` is being built.

### 4. PDF import route

Moves from `/series-management/:id/import` to `/admin/series/:slug/import` (using slug for consistency with the new namespace). The `PdfImportLive` module itself is unchanged; only the route and the link to it change.

### 5. Remove SeriesManagementLive

The module and its tests are deleted in this change. Router entries are removed (the redirect from admin-routing-and-access change already handles `/series-management` → `/admin/series`).

## Risks / Trade-offs

- [Series-scoped job query] Querying `oban_jobs` by `args->>'series_id'` uses a JSON path query. This works in SQLite with `json_extract`. Needs testing on the actual DB. → Add an index on `args->>'series_id'` if performance is a concern (low priority at current scale).
