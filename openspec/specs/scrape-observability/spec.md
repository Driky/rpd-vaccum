# Spec: Scrape Observability

## Purpose

Defines the job monitoring and observability layer for the Elixir scraping pipeline. Covers the `JobsLive` list view, the job detail view with live log streaming, PubSub broadcast contracts for log and state events, manual retry, and the per-series active job count on `ScrapperLive`.

## Requirements

### Requirement: JobsLive displays all scrape jobs with status and type
The system SHALL provide a `RpdReaderWeb.JobsLive` LiveView mounted at `/jobs` (auth
required). It SHALL display a paginated list of Oban jobs related to scraping, showing for
each: job type (worker module short name), current state (`available | executing | completed
| retryable | discarded`), series slug (if applicable), attempt count (`N/max_attempts`),
inserted_at, and scheduled_at for retryable jobs. The list SHALL default to descending
insertion order and SHALL be filterable by state.

#### Scenario: Job list shows all scrape job types
- **WHEN** a user navigates to `/jobs`
- **THEN** they see rows for ScrapeSeriesPage, FetchChapterContent, ParseChapterContent,
  StoreChapterContent, and all other scrape worker types present in Oban

#### Scenario: Executing job shows running indicator
- **WHEN** an Oban job is in `executing` state
- **THEN** the row displays a running indicator (e.g. animated spinner)

#### Scenario: Discarded job shows failed badge with retry count
- **WHEN** an Oban job is in `discarded` state after 5 attempts
- **THEN** the row shows a "Failed" badge and `5/5` attempt count

#### Scenario: Retryable job shows next retry time
- **WHEN** an Oban job is in `retryable` state scheduled for a future time
- **THEN** the row displays the scheduled_at timestamp

### Requirement: Job detail view streams live logs and shows child jobs
Clicking a job row in `JobsLive` SHALL navigate to or open a full-page detail view for
that job. The detail view SHALL display: all `scrape_job_logs` rows for the job (loaded on
mount, streamed live via PubSub while executing), the full Oban error list from
`oban_jobs.errors` (one entry per failed attempt), child jobs from `scrape_job_lineage`
(as a list with their own state badges), and a retry button (visible when state is
`discarded`).

#### Scenario: Existing logs loaded on mount
- **WHEN** a user opens the detail view for a completed job
- **THEN** all `scrape_job_logs` rows for that job are displayed in insertion order

#### Scenario: Live log lines appear during execution
- **WHEN** a job is executing and appends a new log line
- **THEN** the log line appears in the detail view within one PubSub cycle without page
  reload

#### Scenario: Page reload restores log state from DB
- **WHEN** a user reloads the detail view of an executing job
- **THEN** all log lines written before the reload are shown; new lines continue streaming

#### Scenario: Error list shows per-attempt details
- **WHEN** a job failed on attempt 2 with "connection timeout"
- **THEN** the error list shows attempt 2, the error message, and the failure timestamp

#### Scenario: Child jobs listed with state
- **WHEN** a `ScrapeSeriesPage` job has spawned `FetchSeriesMeta`, `FetchCover`, `FetchChapterList`
- **THEN** the detail view shows those three children with their individual states

### Requirement: PubSub broadcasts job log and status events
When any scrape Oban worker appends a log line, it SHALL:
1. Insert a row into `scrape_job_logs`.
2. Broadcast `{:scrape_log, job_id, %{message: m, level: l, logged_at: t}}` on PubSub
   topic `"scrape:job:#{job_id}"`.
When a job transitions state (executing → completed, retryable, discarded), the system
SHALL broadcast `{:job_state, job_id, new_state}` on the same topic.

#### Scenario: Log broadcast matches DB write
- **WHEN** a worker logs "fetching chapter 42"
- **THEN** a DB row is inserted AND a PubSub message is broadcast before the function returns

#### Scenario: State change broadcast on completion
- **WHEN** an Oban job transitions to `completed`
- **THEN** `{:job_state, job_id, :completed}` is broadcast on `"scrape:job:#{job_id}"`

### Requirement: Manual retry re-enqueues a discarded job
The detail view SHALL expose a "Retry" button for jobs in `discarded` state. Clicking it
SHALL re-insert the job into Oban with `attempt: 0` and state `available`, preserving the
original `args`. The button SHALL be hidden for jobs in any other state.

#### Scenario: Retry button visible for discarded jobs only
- **WHEN** viewing a job with state `discarded`
- **THEN** a "Retry" button is visible; for jobs with state `completed` it is absent

#### Scenario: Retry re-enqueues with reset attempt count
- **WHEN** the user clicks "Retry" on a discarded job
- **THEN** the job is re-inserted into Oban with the original args and `attempt: 0`

### Requirement: ScrapperLive shows per-series active job count
The existing `ScrapperLive` series card SHALL display the count of active (executing or
available) Oban jobs related to that series. This provides at-a-glance visibility without
navigating to `JobsLive`.

#### Scenario: Active job count shown on series card
- **WHEN** 12 Oban jobs are queued or executing for series "world-after-the-fall"
- **THEN** the series card shows "12 jobs active" (or equivalent indicator)

#### Scenario: No indicator when series has no active jobs
- **WHEN** no Oban jobs are queued or executing for a series
- **THEN** the series card shows no active job indicator
