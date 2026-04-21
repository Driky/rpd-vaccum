# Spec: Oban Discard Notifier

## Purpose

TBD — defines the `ObanJobNotifier` GenServer that listens for Oban telemetry discard events and broadcasts them to coordinator PubSub channels so the log viewer can surface discarded pipeline jobs without requiring workers to self-report.

## Requirements

### Requirement: ObanJobNotifier forwards discard events to coordinator PubSub channel
The system SHALL provide a `RpdReader.Scrapper.ObanJobNotifier` GenServer that attaches a
`:telemetry` handler for the `[:oban, :job, :exception]` event on startup. When the
telemetry metadata includes `state: :discard` and the job's args contain a non-nil
`coordinator_job_id`, the handler SHALL broadcast two messages to the PubSub topic
`"scrape:job:#{coordinator_job_id}"`:
1. `{:scrape_log, coordinator_id, %{level: "error", message: "[<WorkerShortName>] job <job_id> discarded after <attempt> attempt(s)"}}`
2. `{:job_state, job_id, :discarded}`

The `WorkerShortName` SHALL be derived by taking the last dot-separated segment of the
worker module string (e.g. `"FetchChapterList"` from
`"Elixir.RpdReader.Scrapper.Workers.FetchChapterList"`).

The notifier SHALL be started as a supervised child in `RpdReader.Application`, after
`{Oban, oban_config()}` in the children list.

When `state` is not `:discard`, or when `coordinator_job_id` is absent/nil in job args,
the handler SHALL do nothing.

#### Scenario: Discard event with coordinator_job_id broadcasts log and state
- **WHEN** an Oban job exception telemetry event fires with `state: :discard` and the job args contain `coordinator_job_id: 99`
- **THEN** a `{:scrape_log, 99, %{level: "error", message: _}}` message is broadcast on `"scrape:job:99"`
- **AND** a `{:job_state, job_id, :discarded}` message is broadcast on `"scrape:job:99"`

#### Scenario: Non-discard exception event is ignored
- **WHEN** an Oban job exception telemetry event fires with `state: :failure` (job will retry)
- **THEN** no PubSub message is broadcast

#### Scenario: Discard event without coordinator_job_id is ignored
- **WHEN** an Oban job exception telemetry event fires with `state: :discard` and no `coordinator_job_id` in args
- **THEN** no PubSub message is broadcast

#### Scenario: Worker short name appears in the log message
- **WHEN** a `FetchChapterList` job is discarded
- **THEN** the broadcast log message contains the text `"FetchChapterList"`
