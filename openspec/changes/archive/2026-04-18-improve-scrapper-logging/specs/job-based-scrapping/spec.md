## MODIFIED Requirements

### Requirement: scrape_job_logs persists per-job log lines with retention
The system SHALL maintain a `scrape_job_logs` table with columns: `id`, `oban_job_id`
(bigint, not null), `level` (text: `info | success | warn | error`), `message` (text),
`logged_at` (timestamptz). A nightly Oban periodic job SHALL delete rows older than 7 days
where the associated `oban_jobs` row has `state = 'completed'`. Rows for `discarded` jobs
SHALL be retained indefinitely until the job is retried or manually dismissed.

#### Scenario: Worker appends log line to table
- **WHEN** an Oban worker calls the internal log helper with a message
- **THEN** a `scrape_job_logs` row is inserted with the worker's `oban_job_id`, the level,
  and the message

#### Scenario: Retention job deletes old successful logs
- **WHEN** the nightly retention Oban job runs
- **THEN** `scrape_job_logs` rows older than 7 days for `completed` jobs are deleted; rows
  for `discarded` jobs are untouched

## ADDED Requirements

### Requirement: FetchChapterContent propagates coordinator_job_id to the parse/store chain
`FetchChapterContent` SHALL include `coordinator_job_id` in the args of the
`ParseChapterContent` job it enqueues, and SHALL call `WorkerHelper.record_lineage/2` to
record the parent–child relationship. `ParseChapterContent` SHALL in turn include
`coordinator_job_id` in the args of the `StoreChapterContent` job it enqueues and call
`WorkerHelper.record_lineage/2`. This ensures the recursive CTE in `pipeline_active?` and
`pipeline_final_state` traverses the full job tree for both RAPID (inline) and Madara
(external-fetch) series.

#### Scenario: ParseChapterContent job includes coordinator_job_id
- **WHEN** `FetchChapterContent` completes and enqueues `ParseChapterContent`
- **THEN** the `ParseChapterContent` job args contain `coordinator_job_id` matching the
  original coordinator job id

#### Scenario: StoreChapterContent job includes coordinator_job_id
- **WHEN** `ParseChapterContent` completes and enqueues `StoreChapterContent`
- **THEN** the `StoreChapterContent` job args contain `coordinator_job_id`

#### Scenario: Lineage recorded at each handoff
- **WHEN** `FetchChapterContent` enqueues `ParseChapterContent`
- **THEN** a `scrape_job_lineage` row is inserted with parent = FetchChapterContent job id
  and child = ParseChapterContent job id

#### Scenario: pipeline_active? waits for store completion on Madara series
- **WHEN** all `FetchChapterContent` jobs have completed but `StoreChapterContent` jobs are
  still executing for a Madara series
- **THEN** `pipeline_active?` returns `true` (the pipeline is NOT yet complete)

#### Scenario: pipeline_active? returns false only when full tree is done
- **WHEN** all `StoreChapterContent` jobs have completed for a Madara series
- **THEN** `pipeline_active?` returns `false`
