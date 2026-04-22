## Context

`ObanJobNotifier` is a GenServer that attaches a telemetry handler to `[:oban, :job, :exception]`. It currently handles only the case where a child job is discarded and its `coordinator_job_id` arg is non-nil — broadcasting a generic "discarded after N attempts" message to the coordinator's PubSub channel. Three gaps leave crashes invisible in the log viewer:

1. Coordinator-level jobs (e.g. `OperationDispatcher` dispatched directly from the admin UI) have no `coordinator_job_id` in args. The notifier returns `:ok` immediately — nothing reaches the live view.
2. The actual exception is available in telemetry metadata (`reason`) but unused. The broadcast carries no diagnostic information.
3. The notifier only broadcasts PubSub. It never writes to `scrape_job_logs`, so on page reload the error is lost.

Additionally, `OperationDispatcher` can crash before any `WorkerHelper.log` call (e.g. `FunctionClauseError` in `route/5`), meaning even the coordinator's own logging doesn't fire.

## Goals / Non-Goals

**Goals:**
- Any discarded Oban job that participates in the scrape pipeline surfaces an error entry in the log viewer, both live and after reload.
- The error message includes the actual exception text, not just "discarded after N attempts".
- `OperationDispatcher` crashes are logged via `WorkerHelper` before Oban telemetry fires (belt-and-suspenders).

**Non-Goals:**
- Logging retryable failures (`:failure` state) — the existing spec explicitly excludes these, and flooding the viewer with retry noise is undesirable.
- Changing the logging contract for child workers that already have a `coordinator_job_id`.

## Decisions

### Decision: coordinator fallback — broadcast to own channel

When `coordinator_job_id` is nil, the job IS the coordinator. Broadcast to `"scrape:job:#{job.id}"`. `SeriesAdminShowLive` subscribes to exactly that topic after dispatching the job, so this requires no UI changes.

Alternative considered: require callers to always pass `coordinator_job_id` in args. Rejected — it would need changes everywhere an `OperationDispatcher` is enqueued (admin UI, tests) and is fragile for future dispatch sites.

### Decision: persist to scrape_job_logs via WorkerHelper.log

Reuse `WorkerHelper.log/4` rather than calling `Repo.insert!` directly in the notifier. This keeps the DB-write-then-broadcast pattern in one place and avoids duplicating the changeset logic.

The effective channel to log against: `coordinator_job_id || job.id`. This means for child jobs the log row is attributed to the coordinator (existing behaviour), and for coordinator-level jobs the log row is attributed to itself.

### Decision: rescue in OperationDispatcher only (not all workers)

A `rescue` block in `OperationDispatcher.perform/2` fires before Oban's telemetry and ensures the error is persisted even if the notifier misfires. Applied only to `OperationDispatcher` because:
- It is the only coordinator-level worker dispatched without a parent.
- Its `route/5` can fail on an unmatched clause (known gap with "full" operation).
- Other workers are child jobs and already covered by the notifier's coordinator broadcast.

Alternative: add rescue to all workers. Rejected as over-engineering — child workers already have the notifier safety net.

### Decision: include Exception.message(reason) in the log message

Telemetry metadata provides `reason` (the exception struct or exit term). Format: `"[WorkerShortName] job <id> discarded: <Exception.message(reason)>"`. Falls back to `inspect(reason)` for non-exception exits.

## Risks / Trade-offs

- [Risk] `WorkerHelper.log/4` calls `Repo.insert!` — if the DB is unavailable the notifier handler will raise. → This is acceptable: if the DB is down, nothing in the pipeline works anyway. The telemetry handler already had an implicit DB dependency (broadcast succeeds but log is lost).

- [Trade-off] Persisting crash logs in the notifier means the `scrape_job_logs` table now receives entries from two code paths (explicit `WorkerHelper.log` calls and the notifier). Duplicate entries are possible if a worker logs before crashing AND the notifier also fires. → Acceptable: duplicate log lines are visible and harmless; they don't affect correctness.

## Open Questions

None — scope is narrow and well-defined.
