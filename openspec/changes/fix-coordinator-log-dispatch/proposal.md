## Why

`SeriesAdminShowLive`'s log viewer silently drops every log line emitted by child workers
when an operation is dispatched via `OperationDispatcher`. Users see "Operation dispatched"
and a running spinner, but the log panel stays blank even when the jobs complete
successfully.

## What Changes

- `WorkerHelper.log/4`: when dual-broadcasting to the coordinator's PubSub topic, use
  `coordinator_job_id` as the `job_id` field in the event payload (currently uses the
  child's own `job_id`).
- `WorkerHelper.broadcast_state/3`: same fix for state-change events on the coordinator
  topic.
- No changes to callers, no schema changes, no new workers.

## Capabilities

### New Capabilities

_(none)_

### Modified Capabilities

- `scrape-observability`: The coordinator-channel broadcast contract gains a new rule —
  when a child worker broadcasts on the coordinator's topic, the `job_id` in the payload
  SHALL be the coordinator's ID, not the child's. This is the contract
  `SeriesAdminShowLive.append_job_log` relies on to route events to the right job entry.

## Impact

- `reader/lib/rpd_reader/scrapper/worker_helper.ex` — two broadcast call-sites only.
- `SeriesAdminShowLive` and `ScrapperLive` require no changes (`ScrapperLive` already
  ignores `_job_id` in `:scrape_log` events; `ObanJobNotifier` already uses
  `coordinator_id` as the payload `job_id` on the coordinator channel).
