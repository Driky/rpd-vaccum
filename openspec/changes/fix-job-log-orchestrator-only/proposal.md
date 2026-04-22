---
name: fix-job-log-orchestrator-only
type: proposal
status: proposed
---

# Fix: job log viewer select shows all jobs, not just orchestrators

## Problem

When the series admin detail page (`/admin/series/:slug`) loads with active scrape jobs,
`load_active_jobs/2` calls `JobQueries.find_jobs_for_series/1`, which returns **all**
active Oban jobs that have `series_id` in their args — including every child job
(`FetchChapterContent`, `ParseChapterContent`, `StoreChapterContent`, etc.).

The `job_log_viewer` component renders a `<select>` from that list, so the admin can
"select" individual child workers. This is confusing and not useful:

- Child jobs have very short lifetimes; they appear and disappear rapidly.
- Selecting a child job only shows that job's own few log lines, not the full operation log.
- The admin wants to see the log for an entire scrape operation, not a leaf worker.

## Why the fix is safe

`WorkerHelper.log/4` and `WorkerHelper.broadcast_state/3` already implement a
**dual-broadcast** pattern: every child worker publishes its log events on both its own
topic (`scrape:job:<child_id>`) **and** the coordinator's topic
(`scrape:job:<coordinator_id>`).  The coordinator's log entry therefore already aggregates
all child log lines by the time they arrive in the LiveView.

## Goal

- The select should only list **orchestrator jobs** — top-level jobs that have no
  `coordinator_job_id` in their Oban `args`.
- When an orchestrator is selected, the log panel shows all log lines from that orchestrator
  **and all its descendants** (already flowing in via dual-broadcast, no change needed there).
- Child jobs are never listed in the select.

## Definition of "orchestrator"

An orchestrator job is any active job where `args->'coordinator_job_id'` is `NULL` in the
`oban_jobs` table.  Currently these are `ScrapeSeriesPage` and `OperationDispatcher`, but
the filter is generic — it does not hard-code worker names.

## Affected code

- `reader/lib/rpd_reader/scrapper/job_queries.ex` — add or modify
  `find_jobs_for_series/1` to filter on `coordinator_job_id IS NULL`.
- `reader/lib/rpd_reader_web/live/series_admin_show_live.ex` — `load_active_jobs/2` already
  subscribes and maps whatever `find_jobs_for_series` returns, so no logic change needed there
  beyond the query fix.
- `reader/lib/rpd_reader_web/live/series_admin_live.ex` — this live view only ever adds
  coordinator jobs (one per user action), so it is **not affected** by this bug. No change
  required.

## Acceptance criteria

1. `find_jobs_for_series/1` returns only jobs where `coordinator_job_id` is absent from
   `args` (i.e. top-level/orchestrator jobs).
2. When a scrape operation is running, the select on the series admin page lists only the
   orchestrator job(s), not child workers.
3. The log panel still shows all log lines from the operation (orchestrator + children),
   unchanged from today's behaviour when the correct job is selected.
4. If no orchestrator jobs are active, the `job_log_viewer` panel is hidden (existing
   `@active_jobs != []` guard handles this).
5. All existing tests pass; new tests cover the orchestrator-only filter.
