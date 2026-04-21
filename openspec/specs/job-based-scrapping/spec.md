# Spec: Job-Based Scrapping

## Purpose

Defines the Oban job pipeline that drives scraping. Covers the raw and parsed result persistence tables, the per-job log table with retention policy, the `ScrapeSeriesPage` coordinator worker, the chapter fetch/parse/store worker chain, retry configuration, and the `scrape_job_lineage` table for tracking parent–child job relationships.

## Requirements

### Requirement: scrape_raw_results persists raw HTTP responses
The system SHALL maintain a `scrape_raw_results` table with columns: `id`, `oban_job_id`
(bigint, nullable FK to oban_jobs), `artifact_type` (text: `series_meta | chapter_list |
chapter_content | cover`), `series_id` (FK → series, cascade delete), `chapter_number`
(integer, nullable — set only for `chapter_content`), `adapter_module` (text), `url` (text),
`raw_data` (text/bytea), `fetched_at` (timestamptz). A unique index SHALL be enforced on
`(series_id, chapter_number)` for rows where `artifact_type = 'chapter_content'`.

#### Scenario: Fetch worker writes raw result row
- **WHEN** a `FetchChapterContent` Oban worker completes successfully
- **THEN** a `scrape_raw_results` row exists with `artifact_type = 'chapter_content'`,
  the series_id, chapter_number, and the raw HTML bytes

#### Scenario: Duplicate chapter fetch is skipped
- **WHEN** a `FetchChapterContent` job is about to be enqueued for a (series_id, chapter_number)
  that already has a `scrape_raw_results` row
- **THEN** the job is NOT enqueued; the existing raw data is used instead

### Requirement: scrape_parsed_results persists structured parse output
The system SHALL maintain a `scrape_parsed_results` table with columns: `id`, `oban_job_id`
(bigint, nullable), `raw_result_id` (FK → scrape_raw_results, cascade delete), `parsed_data`
(jsonb), `parsed_at` (timestamptz). Each parsed result is linked to the raw result it was
derived from.

#### Scenario: Parse worker writes parsed result row
- **WHEN** a `ParseChapterContent` Oban worker completes
- **THEN** a `scrape_parsed_results` row exists linked to the `raw_result_id` with
  `parsed_data` containing the formatted markdown string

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

### Requirement: ScrapeSeriesPage coordinator fans out to parallel child jobs
The system SHALL provide a `ScrapeSeriesPage` Oban worker that accepts a series URL and
an optional slug override. On execution it SHALL: resolve the adapter from the URL, resolve
or create the series record, enqueue `FetchSeriesMeta` and `FetchChapterList` jobs in
parallel, record parent–child relationships in `scrape_job_lineage`, and immediately mark
itself completed. It SHALL NOT enqueue `FetchCover` — cover fetching is triggered by
`StoreSeriesMeta` after the cover URL is known from parsed metadata. It SHALL NOT wait for
child jobs to finish.

#### Scenario: Coordinator enqueues two child jobs (not three)
- **WHEN** `ScrapeSeriesPage` executes for a valid series URL
- **THEN** exactly two Oban jobs are inserted: one `FetchSeriesMeta` and one `FetchChapterList`
  — both with the coordinator's job id recorded as parent; no `FetchCover` is enqueued

#### Scenario: Coordinator completes without waiting for children
- **WHEN** `ScrapeSeriesPage` completes
- **THEN** its Oban state transitions to `completed` regardless of child job states

#### Scenario: Slug override passed to all child jobs
- **WHEN** `ScrapeSeriesPage` is called with `slug_override: "my-series"`
- **THEN** all enqueued child jobs include the slug override in their args

### Requirement: StoreSeriesMeta enqueues FetchCover after meta is persisted
After `StoreSeriesMeta` persists the series title, synopsis, and genres, it SHALL enqueue
a `FetchCover` job using the `cover_url` extracted from the parsed series metadata (an
absolute URL). It SHALL record the `StoreSeriesMeta` job as parent and the new `FetchCover`
job as child in `scrape_job_lineage`.

#### Scenario: FetchCover enqueued with absolute cover URL
- **WHEN** `StoreSeriesMeta` completes and parsed data contains a `cover_url`
- **THEN** a `FetchCover` job is enqueued with the absolute cover URL in its args

#### Scenario: FetchCover lineage recorded
- **WHEN** `StoreSeriesMeta` enqueues `FetchCover`
- **THEN** a row is inserted into `scrape_job_lineage` with `parent_job_id` = StoreSeriesMeta job id

#### Scenario: No FetchCover when cover_url is nil
- **WHEN** `StoreSeriesMeta` completes and parsed data has no `cover_url`
- **THEN** no `FetchCover` job is enqueued

### Requirement: SpawnChapterFetch stores content directly when present in chapter map
When `SpawnChapterFetch` processes a chapter map that includes a `content` key, it SHALL
enqueue `StoreChapterContent` directly — skipping `FetchChapterContent` and
`ParseChapterContent`. It SHALL still write a `scrape_raw_results` row with
`artifact_type = 'chapter_content'` and `raw_data = content` to preserve skip-on-re-scrape
idempotency. When `content` is absent from the chapter map, the existing behaviour applies:
enqueue `FetchChapterContent`.

#### Scenario: Chapter with content goes directly to StoreChapterContent
- **WHEN** `SpawnChapterFetch` processes a chapter map with a `content` key
- **THEN** `StoreChapterContent` is enqueued; `FetchChapterContent` is NOT enqueued

#### Scenario: Chapter without content enqueues FetchChapterContent
- **WHEN** `SpawnChapterFetch` processes a chapter map without a `content` key
- **THEN** `FetchChapterContent` is enqueued as before

#### Scenario: Raw result row written even for inline content
- **WHEN** `SpawnChapterFetch` uses the direct-store path
- **THEN** a `scrape_raw_results` row is inserted with `artifact_type = 'chapter_content'`
  and `raw_data = content` so re-scraping skips already-stored chapters

### Requirement: FetchChapterList spawns FetchChapterContent jobs after parsing
After `FetchChapterList` stores its raw result and `ParseChapterList` produces the chapter
list, a `SpawnChapterFetch` worker (or equivalent inline logic) SHALL enqueue one
`FetchChapterContent` job per chapter — skipping any chapters whose `(series_id,
chapter_number)` already has a `scrape_raw_results` row. Jobs SHALL be enqueued in the
adapter's `fetch_queue`.

#### Scenario: Chapter list of 50 produces up to 50 fetch jobs
- **WHEN** `ParseChapterList` completes and no chapters have raw data
- **THEN** 50 `FetchChapterContent` jobs are enqueued

#### Scenario: Already-fetched chapters are skipped
- **WHEN** 30 of 50 chapters already have `scrape_raw_results` rows
- **THEN** only 20 `FetchChapterContent` jobs are enqueued

### Requirement: SpawnChapterFetch determines which chapters need fetching
The system SHALL use three-way routing when determining what to do for each chapter in the parsed chapter list:
1. Chapter already has a row in the `chapters` catalog table → **skip** (no job enqueued)
2. Chapter has a `scrape_raw_results` row (`artifact_type = 'chapter_content'`) but no `chapters` row → **enqueue `ParseChapterContent`** (re-parse from existing raw)
3. Chapter has neither a raw result nor a catalog row → **enqueue `FetchChapterContent`**

This replaces the previous behavior of checking only `scrape_raw_results` and treating raw-result presence as "done".

#### Scenario: Chapter already in catalog is skipped
- **WHEN** `SpawnChapterFetch` runs and chapter N has a row in the `chapters` table
- **THEN** no job is enqueued for chapter N

#### Scenario: Chapter with raw but not stored gets re-parsed
- **WHEN** `SpawnChapterFetch` runs and chapter N has a `scrape_raw_results` row but no `chapters` row
- **THEN** a `ParseChapterContent` job is enqueued for chapter N (not FetchChapterContent)

#### Scenario: Chapter with neither gets fetched
- **WHEN** `SpawnChapterFetch` runs and chapter N has no raw result and no catalog row
- **THEN** a `FetchChapterContent` job is enqueued for chapter N

### Requirement: Fetch workers retry with exponential backoff up to a maximum
All fetch workers (any worker whose Oban queue is a `*_fetch` or `discovery` queue) SHALL be
configured with `max_attempts: 5`. Oban's default exponential backoff SHALL apply between
attempts. After all attempts are exhausted the job SHALL transition to `discarded`. The
`oban_jobs.errors` column SHALL record each attempt's error and timestamp.

#### Scenario: Transient network failure retried automatically
- **WHEN** a `FetchChapterContent` job fails with a network error on attempt 1
- **THEN** Oban re-schedules it for a later attempt (attempt 2) without user intervention

#### Scenario: Job discarded after max attempts
- **WHEN** a `FetchChapterContent` job fails 5 consecutive times
- **THEN** its Oban state transitions to `discarded` and no further retries occur

#### Scenario: Error detail stored per attempt
- **WHEN** a fetch job fails on attempt 3
- **THEN** `oban_jobs.errors` contains an entry for attempt 3 with the error message and
  timestamp

### Requirement: Parse and store workers do not retry on parser errors
Workers in the `:parse` or `:store` queues SHALL be configured with `max_attempts: 1`.
A parse or store failure indicates a code bug or bad data — retrying will not help. The
job SHALL transition directly to `discarded` on failure so the issue is visible to the user.

#### Scenario: Parse failure goes straight to discarded
- **WHEN** a `ParseChapterContent` worker raises an exception
- **THEN** its Oban state transitions to `discarded` on the first attempt; no retry occurs

### Requirement: scrape_job_lineage tracks parent–child job relationships
The system SHALL maintain a `scrape_job_lineage` table with columns: `parent_job_id`
(bigint), `child_job_id` (bigint), `inserted_at` (timestamptz). Primary key is
`(parent_job_id, child_job_id)`. This table enables the `JobsLive` UI to display a job
tree.

#### Scenario: Child jobs linked to coordinator
- **WHEN** `ScrapeSeriesPage` enqueues `FetchSeriesMeta` and `FetchChapterList`
- **THEN** two rows exist in `scrape_job_lineage` with `parent_job_id` = coordinator job id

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

### Requirement: OperationDispatcher resolves adapter_module from source_url when absent
When `OperationDispatcher` receives job args without `adapter_module` (or with `adapter_module: nil`),
it SHALL derive the adapter by calling `RpdReader.Scrapper.AdapterRegistry.for_url(source_url)`
and convert the result to a string via `to_string/1`. This resolved value SHALL be stored in
`opts.adapter_module` and passed to all enqueued child jobs. If `source_url` is also nil,
`AdapterRegistry.for_url/1` SHALL still be called (returning the default adapter) and no error
is raised at the dispatcher level.

#### Scenario: chapter_list + fetch without adapter_module resolves from URL
- **WHEN** `OperationDispatcher` receives a `chapter_list + fetch` job with `source_url` set and no `adapter_module`
- **THEN** a `FetchChapterList` job is enqueued with the correct `adapter_module` string derived from the URL

#### Scenario: chapter_list + fetch with adapter_module already set uses it as-is
- **WHEN** `OperationDispatcher` receives a `chapter_list + fetch` job with both `source_url` and `adapter_module` set
- **THEN** the provided `adapter_module` value is used unchanged (no re-resolution)

### Requirement: Fetch workers validate adapter_module before use
Each fetch worker (`FetchChapterList`, `FetchSeriesMeta`, `FetchCover`, `FetchChapterContent`)
SHALL check that `args["adapter_module"]` is a non-nil binary at the start of `perform/1`.
If the value is nil or missing, the worker SHALL:
1. Call `WorkerHelper.log(job_id, "error", "[<Tag>] Missing adapter_module — cannot fetch", coordinator_job_id)`
2. Call `WorkerHelper.broadcast_state(job_id, :discarded, coordinator_job_id)`
3. Return `{:error, "missing adapter_module"}`

The worker SHALL NOT call `String.to_existing_atom/1` on a nil value.

The `<Tag>` values are: `"Chapter list"`, `"Series meta"`, `"Cover"`, `"Chapter <number>"`.

#### Scenario: FetchChapterList with nil adapter_module logs error and returns error tuple
- **WHEN** `FetchChapterList.perform/1` is called with `adapter_module: nil` in job args
- **THEN** it returns `{:error, "missing adapter_module"}`
- **AND** a `scrape_job_logs` row with level `"error"` is inserted for the job
- **AND** `{:job_state, job_id, :discarded}` is broadcast to the coordinator channel

#### Scenario: FetchSeriesMeta with nil adapter_module logs error and returns error tuple
- **WHEN** `FetchSeriesMeta.perform/1` is called with `adapter_module: nil` in job args
- **THEN** it returns `{:error, "missing adapter_module"}`
- **AND** a `scrape_job_logs` row with level `"error"` is inserted for the job

#### Scenario: FetchCover with nil adapter_module logs error and returns error tuple
- **WHEN** `FetchCover.perform/1` is called with `adapter_module: nil` in job args
- **THEN** it returns `{:error, "missing adapter_module"}`
- **AND** a `scrape_job_logs` row with level `"error"` is inserted for the job

#### Scenario: FetchChapterContent with nil adapter_module logs error and returns error tuple
- **WHEN** `FetchChapterContent.perform/1` is called with `adapter_module: nil` in job args
- **THEN** it returns `{:error, "missing adapter_module"}`
- **AND** a `scrape_job_logs` row with level `"error"` is inserted for the job
