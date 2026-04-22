## Why

When a scrape worker crashes with an unplanned exception (e.g. `FunctionClauseError`), the log viewer on `SeriesAdminShowLive` shows nothing — the error is only visible in Oban's raw job detail page. This makes debugging opaque for the admin.

## What Changes

- `ObanJobNotifier` gains three improvements:
  - **Coordinator fallback**: when `coordinator_job_id` is absent/nil, broadcast to the job's own PubSub channel (`"scrape:job:#{job.id}"`) instead of silently ignoring the crash.
  - **Exception message included**: extract `Exception.message(reason)` from telemetry metadata and append it to the broadcast log message.
  - **DB persistence**: insert a `scrape_job_log` row in addition to the PubSub broadcast, so the error survives page reloads.
- `OperationDispatcher.perform/2` wraps its body in a `rescue` block: catches any exception, logs it via `WorkerHelper.log/4`, then reraisesl. Belt-and-suspenders that fires before Oban's telemetry.

## Capabilities

### New Capabilities

- None

### Modified Capabilities

- `oban-discard-notifier`: three new requirements — coordinator fallback, exception message in broadcast, DB persistence of crash logs.

## Impact

- `reader/lib/rpd_reader/scrapper/oban_job_notifier.ex` — core changes
- `reader/lib/rpd_reader/scrapper/workers/operation_dispatcher.ex` — rescue block
- `openspec/specs/oban-discard-notifier/spec.md` — spec updated with new requirements
- No API or schema changes; no new dependencies
