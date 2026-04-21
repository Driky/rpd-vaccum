## MODIFIED Requirements

### Requirement: PubSub broadcasts job log and status events
When any scrape Oban worker appends a log line, it SHALL:
1. Insert a row into `scrape_job_logs`.
2. Broadcast `{:scrape_log, job_id, %{message: m, level: l, logged_at: t}}` on PubSub
   topic `"scrape:job:#{job_id}"` where `job_id` is the worker's own Oban job ID.
3. When a `coordinator_job_id` is provided and differs from the worker's own `job_id`,
   additionally broadcast `{:scrape_log, coordinator_job_id, %{message: m, level: l, logged_at: t}}`
   on PubSub topic `"scrape:job:#{coordinator_job_id}"` — using `coordinator_job_id` as the
   `job_id` field in the payload so that coordinator-channel subscribers can route the
   event to the correct job entry by ID.

When a job transitions state, the system SHALL broadcast
`{:job_state, job_id, new_state}` on topic `"scrape:job:#{job_id}"`. When a
`coordinator_job_id` is provided and differs, additionally broadcast
`{:job_state, coordinator_job_id, new_state}` on topic
`"scrape:job:#{coordinator_job_id}"` — again using `coordinator_job_id` as the
`job_id` field in the coordinator-channel payload.

The `level` field in the broadcast payload SHALL be one of `info | success | warn | error`.

#### Scenario: Log broadcast matches DB write
- **WHEN** a worker logs "fetching chapter 42"
- **THEN** a DB row is inserted AND a PubSub message is broadcast before the function returns

#### Scenario: State change broadcast on completion
- **WHEN** an Oban job transitions to `completed`
- **THEN** `{:job_state, job_id, :completed}` is broadcast on `"scrape:job:#{job_id}"`

#### Scenario: Broadcast payload includes level
- **WHEN** a worker logs a success message
- **THEN** the PubSub payload `%{level: "success", message: …}` is received by subscribers

#### Scenario: Coordinator-channel log payload uses coordinator ID
- **WHEN** a child worker with `job_id=42` and `coordinator_job_id=10` calls `WorkerHelper.log/4`
- **THEN** the broadcast on `"scrape:job:10"` carries `{:scrape_log, 10, %{…}}` (not `{:scrape_log, 42, …}`)

#### Scenario: Coordinator-channel state payload uses coordinator ID
- **WHEN** a child worker with `job_id=42` and `coordinator_job_id=10` calls `WorkerHelper.broadcast_state/3`
- **THEN** the broadcast on `"scrape:job:10"` carries `{:job_state, 10, state}` (not `{:job_state, 42, state}`)

#### Scenario: Own-topic broadcast unaffected
- **WHEN** a child worker with `job_id=42` and `coordinator_job_id=10` calls `WorkerHelper.log/4`
- **THEN** the broadcast on `"scrape:job:42"` still carries `{:scrape_log, 42, %{…}}`
