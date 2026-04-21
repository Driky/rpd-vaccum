## Context

The scrapper pipeline uses a coordinator/child model. A coordinator job (e.g.
`ScrapeSeriesPage`, `OperationDispatcher`) spawns child workers. Child workers
dual-broadcast their log and state events: once on their own topic
(`"scrape:job:#{child_id}"`), and once on the coordinator's topic
(`"scrape:job:#{coordinator_id}"`).

`SeriesAdminShowLive` subscribes to each coordinator's topic and routes incoming
`:scrape_log` events to the matching job entry in `active_jobs` using the `job_id`
field carried in the event payload. The mismatch: child workers broadcast
`{:scrape_log, child_id, ...}` even on the coordinator channel, but `active_jobs`
only tracks coordinator IDs. No match → silent drop.

`ScrapperLive` is unaffected — it ignores `_job_id` and appends to a flat list.
`ObanJobNotifier` already uses `coordinator_id` as `job_id` in coordinator-channel
broadcasts.

## Goals / Non-Goals

**Goals:**
- Coordinator-channel broadcasts carry the coordinator's ID as `job_id` so
  `SeriesAdminShowLive.append_job_log` matches correctly.
- Both `:scrape_log` and `:job_state` events are fixed consistently.

**Non-Goals:**
- No changes to `ScrapperLive`, `SeriesAdminShowLive`, or any worker caller.
- No DB schema changes.
- No changes to the child's own-topic broadcast (still uses child's ID there).

## Decisions

**Fix in `WorkerHelper`, not in the LiveView.**

Alternatives considered:
- _Fix `SeriesAdminShowLive.append_job_log` to fall back to selected job_: Fragile —
  multiple coordinators can be active simultaneously; the fallback target is ambiguous.
- _Add `coordinator_job_id` as a separate field in the payload_: Works, but breaks the
  simple `{:scrape_log, job_id, payload}` tuple shape shared by all consumers; more
  invasive.
- _Fix in `WorkerHelper` (chosen)_: Minimal, one-file change. The coordinator-channel
  broadcast is the right place to set identity to coordinator, mirroring what
  `ObanJobNotifier` already does. Both consumers that care about `job_id` on the
  coordinator channel (`SeriesAdminShowLive`) receive the correct ID; the one that
  ignores it (`ScrapperLive`) is unaffected.

## Risks / Trade-offs

- [Child ID lost on coordinator channel] → Acceptable: coordinator-channel subscribers
  care about routing to the right job entry, not which specific child emitted the log.
  The child's own topic still carries the child's ID for any subscriber that needs it.
- [No test coverage for dual-broadcast today] → Mitigated: add unit test for
  `WorkerHelper.log/4` covering the coordinator-channel payload's `job_id`.
