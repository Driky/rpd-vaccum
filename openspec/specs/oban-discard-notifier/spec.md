# Spec: Oban Discard Notifier

## Purpose

Defines the `ObanJobNotifier` GenServer that listens for Oban telemetry discard events and broadcasts them to coordinator PubSub channels so the log viewer can surface discarded pipeline jobs without requiring workers to self-report.

## Requirements

### Requirement: ObanJobNotifier forwards discard events to coordinator PubSub channel
The system SHALL provide a `RpdReader.Scrapper.ObanJobNotifier` GenServer that attaches a
`:telemetry` handler for the `[:oban, :job, :exception]` event on startup. When the
telemetry metadata includes `state: :discard`, the handler SHALL determine the target
channel as follows:
- If the job's args contain a non-nil `coordinator_job_id`, the target is `coordinator_job_id`.
- Otherwise (coordinator-level job), the target is the job's own `id`.

The handler SHALL then:
1. Write a `scrape_job_log` row via `WorkerHelper.log/4` attributed to the target ID, with level `"error"` and message `"[<WorkerShortName>] job <job_id> discarded: <exception_message>"`, where `<exception_message>` is `Exception.message(reason)` when `reason` is an exception struct, or `inspect(reason)` otherwise.
2. Broadcast `{:scrape_log, target_id, %{level: "error", message: <message>}}` to PubSub topic `"scrape:job:#{target_id}"`.
3. Broadcast `{:job_state, job_id, :discarded}` to PubSub topic `"scrape:job:#{target_id}"`.

The `WorkerShortName` SHALL be derived by taking the last dot-separated segment of the
worker module string (e.g. `"FetchChapterList"` from
`"Elixir.RpdReader.Scrapper.Workers.FetchChapterList"`).

The notifier SHALL be started as a supervised child in `RpdReader.Application`, after
`{Oban, oban_config()}` in the children list.

When `state` is not `:discard`, the handler SHALL do nothing.

#### Scenario: Discard event with coordinator_job_id broadcasts log and state to coordinator
- **WHEN** an Oban job exception telemetry event fires with `state: :discard` and the job args contain `coordinator_job_id: 99`
- **THEN** `WorkerHelper.log/4` is called with job_id=99, level="error", a message containing the exception text
- **AND** a `{:scrape_log, 99, %{level: "error", message: _}}` message is broadcast on `"scrape:job:99"`
- **AND** a `{:job_state, job_id, :discarded}` message is broadcast on `"scrape:job:99"`

#### Scenario: Discard event without coordinator_job_id broadcasts to own channel
- **WHEN** an Oban job exception telemetry event fires with `state: :discard` and the job args have no `coordinator_job_id`
- **THEN** `WorkerHelper.log/4` is called with the job's own id as the log target
- **AND** a `{:scrape_log, job_id, %{level: "error", message: _}}` message is broadcast on `"scrape:job:#{job_id}"`
- **AND** the message contains the actual exception text

#### Scenario: Non-discard exception event is ignored
- **WHEN** an Oban job exception telemetry event fires with `state: :failure`
- **THEN** no PubSub message is broadcast and no log row is written

#### Scenario: Exception message included in broadcast
- **WHEN** a job is discarded with a `FunctionClauseError`
- **THEN** the broadcast log message contains the text of `Exception.message(reason)`, not just "discarded after N attempts"

#### Scenario: Worker short name appears in the log message
- **WHEN** a `FetchChapterList` job is discarded
- **THEN** the broadcast log message contains the text `"FetchChapterList"`

### Requirement: OperationDispatcher logs unplanned exceptions before reraising
`OperationDispatcher.perform/2` SHALL wrap its execution in a `rescue` block. On any exception, it SHALL call `WorkerHelper.log/4` with level `"error"` and `Exception.message(e)` as the message, then reraise the original exception with the original stacktrace.

#### Scenario: Unplanned crash is logged before reraise
- **WHEN** `OperationDispatcher.perform/2` raises an unhandled exception (e.g. `FunctionClauseError`)
- **THEN** a `scrape_job_log` row is written with level "error" and the exception message before Oban processes the failure
- **AND** the exception is reraised so Oban's normal discard/retry logic proceeds unaffected
