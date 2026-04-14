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
insertion order. The worker filter prefix used to identify scrape jobs SHALL be
`"RpdReader.Scrapper.Workers."` (without `"Elixir."` prefix, matching how Oban stores
module names via `inspect/1`).

#### Scenario: Job list shows all scrape job types
- **WHEN** a user navigates to `/jobs`
- **THEN** they see rows for ScrapeSeriesPage, FetchChapterContent, ParseChapterContent,
  StoreChapterContent, and all other scrape worker types present in Oban

#### Scenario: Worker prefix matches Oban storage format
- **WHEN** Oban jobs exist with worker `"RpdReader.Scrapper.Workers.ScrapeSeriesPage"`
- **THEN** the jobs page lists them (the LIKE filter uses `"RpdReader.Scrapper.Workers.%"`)

#### Scenario: Discarded job shows failed badge with retry count
- **WHEN** an Oban job is in `discarded` state after 5 attempts
- **THEN** the row shows a "Failed" badge and `5/5` attempt count

#### Scenario: Retryable job shows next retry time
- **WHEN** an Oban job is in `retryable` state scheduled for a future time
- **THEN** the row displays the scheduled_at timestamp

### Requirement: ScrapperLive subscribes to PubSub exactly once per scrape
`ScrapperLive` SHALL subscribe to `"scrape:job:#{coordinator_job_id}"` exactly once per
active scrape. The subscription SHALL be established in `handle_params/3` (when `job_id`
is present in URL params). The `handle_event` callbacks for `scrape`, `rescrape`, and
`scrape_with_new_url` SHALL NOT call `Phoenix.PubSub.subscribe` — they push-patch to the
URL with the new job id, which triggers `handle_params` to subscribe. Duplicate subscriptions
cause every PubSub message to be received twice, doubling all log lines.

#### Scenario: Log lines appear exactly once per event
- **WHEN** a scrape is submitted via the form and a child worker broadcasts one log line
- **THEN** exactly one copy of that log line appears in the scrape log panel

#### Scenario: handle_params establishes the subscription
- **WHEN** the URL changes to `/scrapper?job_id=42` (via push_patch from handle_event)
- **THEN** `handle_params` subscribes to `"scrape:job:42"` exactly once

#### Scenario: Navigating to an already-active scrape does not double-subscribe
- **WHEN** a user reloads the scrapper page with `?job_id=42` already in the URL
- **THEN** the LiveView subscribes once and receives each log line exactly once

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
