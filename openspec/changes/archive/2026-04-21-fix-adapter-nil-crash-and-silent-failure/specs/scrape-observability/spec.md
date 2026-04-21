## ADDED Requirements

### Requirement: Discarded pipeline jobs surface in the coordinator log viewer
When any pipeline job in the scrapper system reaches the Oban `discard` state (all retry
attempts exhausted, or explicitly discarded), a log entry with level `"error"` SHALL appear
in the admin log viewer for the associated coordinator job. This applies regardless of
whether the job crashed before issuing any explicit log or broadcast.

The mechanism is `ObanJobNotifier` (see `oban-discard-notifier` spec), which broadcasts the
discard event to the coordinator's PubSub channel. No change to the LiveView `handle_info`
handlers is required — the broadcast payload format matches existing `{:scrape_log, …}` and
`{:job_state, …}` contracts.

#### Scenario: Coordinator log viewer shows discard when child crashes before logging
- **WHEN** a child pipeline job (e.g. `FetchChapterList`) crashes before writing any log and exhausts all retries
- **THEN** the coordinator's log viewer displays an error entry indicating the job was discarded

#### Scenario: Coordinator log viewer shows discard for a gracefully-failed job
- **WHEN** a child pipeline job returns `{:error, reason}` on every attempt and is finally discarded by Oban
- **THEN** the coordinator's log viewer displays an error entry for the discard event

#### Scenario: Discard entry does not appear for jobs without a coordinator
- **WHEN** an Oban job in `discard` state has no `coordinator_job_id` in its args
- **THEN** no additional PubSub message is broadcast; no log viewer is affected
