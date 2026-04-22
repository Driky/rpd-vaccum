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

### Requirement: All pipeline workers log their key operations
Every Oban worker in the scrapper pipeline SHALL emit at least one log line per successful
operation using `WorkerHelper.log/4`. The minimum logging contract per worker is:

| Worker | Required log entries |
|---|---|
| `FetchSeriesMeta` | action start (URL), raw stored (id) |
| `ParseSeriesMeta` | parsed result (title) |
| `StoreSeriesMeta` | stored to catalog |
| `FetchCover` | action start (URL), raw stored (id, ext, KB) |
| `StoreCover` | written to disk (path) |
| `FetchChapterList` | action start (URL), raw stored (id) |
| `ParseChapterList` | parsed (N chapters) |
| `SpawnChapterFetch` | summary (N new, M existing → spawning N jobs) |
| `store_chapter_inline` | per chapter: stored inline (chapter_number, word_count) |
| `FetchChapterContent` | action start (chapter_number, URL), raw stored (id) |
| `ParseChapterContent` | parsed (chapter_number, word_count) |
| `StoreChapterContent` | saved to catalog (chapter_number) |

All log calls SHALL use `coordinator_job_id` as the fourth argument so child worker logs
appear on the coordinator's PubSub topic.

#### Scenario: ParseSeriesMeta logs the parsed title
- **WHEN** `ParseSeriesMeta` completes successfully
- **THEN** a `scrape_job_logs` row is inserted with the series title and level `success`

#### Scenario: ParseChapterList logs chapter count
- **WHEN** `ParseChapterList` completes successfully
- **THEN** a `scrape_job_logs` row is inserted containing the number of chapters found

#### Scenario: SpawnChapterFetch logs new vs existing summary
- **WHEN** `SpawnChapterFetch` processes a chapter list of 384 total chapters where 12 already exist
- **THEN** a `scrape_job_logs` row is inserted indicating 372 new and 12 existing

#### Scenario: store_chapter_inline logs word count per chapter
- **WHEN** `SpawnChapterFetch` stores a chapter inline with 1 832 words
- **THEN** a `scrape_job_logs` row is inserted for that chapter number with word count

#### Scenario: StoreChapterContent logs after catalog write
- **WHEN** `StoreChapterContent` successfully writes a chapter to the catalog
- **THEN** a `scrape_job_logs` row is inserted indicating the chapter was saved

#### Scenario: StoreCover logs the disk path
- **WHEN** `StoreCover` writes the cover file to disk
- **THEN** a `scrape_job_logs` row is inserted containing the file path

### Requirement: Log messages use a structured [Category] format
Every log message emitted by a scrapper worker SHALL follow the format
`[Category] verb details` where `Category` is a human-readable label for the operation
domain (e.g. `Series meta`, `Chapter list`, `Cover`, `Chapter N`).
Examples:
- `[Series meta] Fetching from https://…`
- `[Series meta] Parsed — "2000 Years of Magic History in My Head"`
- `[Chapter list] Parsed 384 chapters`
- `[Cover] Stored (id=672, ext=png, 43 KB)`
- `[Chapter 42] Stored inline (1 832 words)`
- `[Chapter 42] Fetching from https://…`

#### Scenario: FetchSeriesMeta log matches format
- **WHEN** `FetchSeriesMeta` logs the series URL
- **THEN** the message starts with `[Series meta] ` (bracket, category, space)

#### Scenario: SpawnChapterFetch inline log matches format
- **WHEN** `store_chapter_inline` logs chapter 7 completion
- **THEN** the message matches `[Chapter 7] Stored inline (…words)`

### Requirement: Log viewer renders level-coloured entries with a per-entry start marker
The `log_viewer/1` component SHALL render each log entry with:
- A `›` (U+203A right-pointing angle quotation mark) prefix character styled in the entry's
  level colour.
- Entry text coloured by level: blue (`#3b82f6`) for `info`, green (`#22c55e`) for
  `success`, amber (`#f59e0b`) for `warn`, red (`#ef4444`) for `error`.
- All entries displayed left-aligned in the existing monospace scrollable panel.

The `level` value SHALL be threaded end-to-end:
- `JobQueries.load_job_logs/1` SHALL return `[%{level: String.t(), message: String.t()}]`.
- `ScrapperLive` and `JobsLive` `handle_info` callbacks SHALL store `%{level, message}` maps
  in the socket assigns (not plain strings).
- `log_viewer/1` attr `log` SHALL be typed as a list of maps with `:level` and `:message` keys.

#### Scenario: info log entry rendered in blue
- **WHEN** a log entry with level `info` is displayed in the log viewer
- **THEN** the `›` marker and text are rendered in blue (`#3b82f6`)

#### Scenario: success log entry rendered in green
- **WHEN** a log entry with level `success` is displayed in the log viewer
- **THEN** the `›` marker and text are rendered in green (`#22c55e`)

#### Scenario: error log entry rendered in red
- **WHEN** a log entry with level `error` is displayed in the log viewer
- **THEN** the `›` marker and text are rendered in red (`#ef4444`)

#### Scenario: warn log entry rendered in amber
- **WHEN** a log entry with level `warn` is displayed in the log viewer
- **THEN** the `›` marker and text are rendered in amber (`#f59e0b`)

#### Scenario: Historical info entries render without error
- **WHEN** the log viewer displays a historical log entry with level `info` from before
  this change (which may be a completion message)
- **THEN** it renders in blue without error; no special case needed

#### Scenario: load_job_logs returns level with each message
- **WHEN** `JobQueries.load_job_logs/1` is called for a coordinator job
- **THEN** it returns a list of maps each containing both `:level` and `:message` keys

#### Scenario: Per-entry marker distinguishes entries from line wraps
- **WHEN** a log message is long enough to wrap in the log viewer
- **THEN** the wrapped continuation has no `›` prefix; only the first line of each entry
  starts with `›`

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

#### Scenario: Discard entry appears on coordinator-level jobs' own channel
- **WHEN** an Oban job in `discard` state has no `coordinator_job_id` in its args (i.e. it IS the coordinator)
- **THEN** `ObanJobNotifier` broadcasts the error log and `:discarded` state to the job's own PubSub channel (`"scrape:job:#{job.id}"`)
- **AND** the admin log viewer for that job displays the error entry
