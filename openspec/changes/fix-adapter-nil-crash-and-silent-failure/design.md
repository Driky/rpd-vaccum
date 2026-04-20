## Context

The scrapper pipeline dispatches Oban jobs through two paths:
1. **`ScrapeSeriesPage`** — the original full-series coordinator. It resolves the adapter from the URL itself via `AdapterRegistry.for_url/1` and passes `adapter_module` as a string to all child jobs.
2. **`OperationDispatcher`** — the newer targeted-operation coordinator. It relies on the caller to pass `adapter_module` in job args. The admin UI's `run_operation` handler never sends this field, so `opts.adapter_module` is always `nil` for operations dispatched from the panel.

All four fetch workers blindly call `args["adapter_module"] |> String.to_existing_atom()` at line 1 of `perform/1`, crashing on `nil` before any log or PubSub broadcast. Oban retries 5 times silently. The coordinator's log viewer never receives any event. The error is only visible in the Oban job detail `errors` field.

## Goals / Non-Goals

**Goals:**
- Eliminate the nil crash by resolving adapter in `OperationDispatcher` when absent.
- Add a nil guard in all four fetch workers as defense-in-depth, surfacing missing-adapter errors in the log viewer immediately.
- Propagate final discard events from any pipeline job to the coordinator's log viewer via an Oban telemetry handler.

**Non-Goals:**
- Changing the admin UI to pass `adapter_module` explicitly (it's business logic that belongs in the backend).
- Adding live-update of job retry counts in the log viewer.
- Covering parse workers — they read `adapter_module` from the DB-stored raw result, not from job args, and cannot receive nil this way.

## Decisions

### Decision 1: Resolve adapter in OperationDispatcher, not in the UI

**Choice:** `OperationDispatcher.perform/1` calls `AdapterRegistry.for_url(source_url) |> to_string()` when `args["adapter_module"]` is nil.

**Alternatives considered:**
- *Pass adapter from UI*: Would require the LiveView to know about `AdapterRegistry` — adapter resolution is business logic and belongs in the backend.
- *Resolve in each fetch worker*: Would require each worker to have `source_url` in args and duplicate the resolution logic across four files.

**Rationale:** `OperationDispatcher` already has `source_url` and is the single fan-out point for all fetch operations. Centralising adapter resolution here mirrors `ScrapeSeriesPage`'s pattern exactly.

### Decision 2: Nil guard returns `{:error, reason}`, does not raise

**Choice:** At the top of each `perform/1`, if `adapter_module` arg is nil: call `WorkerHelper.log(job_id, "error", "[Worker] Missing adapter_module — cannot fetch", coordinator_job_id)`, call `WorkerHelper.broadcast_state(job_id, :discarded, coordinator_job_id)`, return `{:error, "missing adapter_module"}`.

**Rationale:** Returning `{:error, …}` instead of raising lets Oban record the attempt cleanly and (if max_attempts > 1) schedule a retry. Calling `WorkerHelper.log` first ensures the error appears in the log viewer on the very first attempt, before any retry delay. Calling `broadcast_state(:discarded)` is intentionally pessimistic — if the adapter is missing at runtime it will be missing on every retry too, so signalling discard immediately is honest. This is defense-in-depth: Decision 1 should prevent this path from ever being reached in normal operation.

### Decision 3: ObanJobNotifier as a GenServer that attaches `:telemetry` on init

**Choice:** New module `RpdReader.Scrapper.ObanJobNotifier` using `use GenServer`. The `init/1` callback calls `:telemetry.attach/4` on the `[:oban, :job, :exception]` event. Added to the Application supervision tree after `{Oban, oban_config()}`.

**Event handling:** Only acts when `metadata.state == :discard`. Broadcasts two PubSub messages to `"scrape:job:#{coordinator_job_id}"`:
1. `{:scrape_log, coordinator_id, %{level: "error", message: "[<WorkerShortName>] job <id> discarded after <attempt> attempt(s)"}}` — appears as a log entry in the viewer.
2. `{:job_state, job_id, :discarded}` — allows the UI to update job status indicators.

**Alternatives considered:**
- *Oban.Telemetry reporter plugin*: Oban Pro feature, not available.
- *`on_failure/1` worker callback*: Does not exist in Oban 2.x.
- *Module-level `telemetry.attach` in each worker*: Duplicates logic, breaks DRY.
- *Attaching in `Application.start/2` directly*: Works, but a GenServer makes the attachment supervised and testable in isolation.

**Rationale:** Telemetry attachment via GenServer is idiomatic in Phoenix/Elixir apps (see `RpdReaderWeb.Telemetry`). The GenServer approach makes the handler restartable, inspectable, and straightforward to test by directly emitting telemetry events.

### Decision 4: Broadcast both `:scrape_log` and `:job_state` on discard

**Rationale:** `handle_info({:scrape_log, …}, socket)` appends to the visible log; `handle_info({:job_state, …, :discarded}, socket)` updates the job status badge. Both signals are needed for complete UI visibility. Sending only one would leave the log entry without a status update or vice versa. Payload format mirrors existing `WorkerHelper.broadcast_state` and `WorkerHelper.log` broadcasts for backward compatibility with existing LiveView `handle_info` clauses.

## Risks / Trade-offs

- **[Risk] Duplicate discard broadcast**: If a worker's error branch already calls `WorkerHelper.broadcast_state(job_id, :discarded, coordinator_job_id)` before Oban marks it discarded, the coordinator receives two `:job_state` events. → *Mitigation*: The UI `handle_info` for `:discarded` is idempotent (assigns a status; calling it twice does nothing harmful). Duplicate log entries could appear; the notifier message is clearly labelled "discarded after N attempt(s)" and is distinct from the worker's own error log.

- **[Risk] Race on discard vs. coordinator unsubscribe**: If the coordinator's LiveView process has disconnected, PubSub drops the message silently. → *Acceptable*: Same race exists today for all existing broadcasts.

- **[Risk] Nil `source_url` in OperationDispatcher**: If both `adapter_module` and `source_url` are nil, `AdapterRegistry.for_url(nil)` will crash or return the default adapter. → *Mitigation*: `AdapterRegistry.for_url/1` uses `URI.parse` which returns an empty host for nil/empty; the default Rapid adapter is returned. This is no worse than the current crash and can be improved separately.

## Migration Plan

1. Deploy the change — no schema migrations required.
2. Any in-flight jobs with nil `adapter_module` that are currently in `retryable` state will succeed on their next attempt once `OperationDispatcher` is fixed (they are retried with the original args; the dispatcher re-resolves the adapter).
3. No rollback complexity — all changes are additive or replace crashing code with error returns.
