## ADDED Requirements

### Requirement: OperationDispatcher logs start and summary for every route
`OperationDispatcher` SHALL emit at least two log entries per `perform/1` execution: one at the start of each route (before enqueuing children) and one summary at the end of each route (after enqueuing). For `chapters + full + missing`, which performs two passes, four log entries SHALL be emitted: start and summary for the fetch pass, start and summary for the parse pass.

Summary entries SHALL report the count of child jobs enqueued. When zero children are enqueued, the summary log SHALL use level `info` and indicate that there was nothing to do. When at least one child is enqueued, the summary SHALL use level `success`.

All log calls SHALL pass `coordinator_job_id` as the fourth argument so entries propagate to the coordinator's PubSub channel.

#### Scenario: Route start log emitted for chapter_list fetch
- **WHEN** OperationDispatcher processes artifact=chapter_list, operation=fetch
- **THEN** a log entry at level info is written before FetchChapterList is enqueued, identifying the operation

#### Scenario: Route summary log emitted after enqueuing
- **WHEN** OperationDispatcher enqueues 3 FetchChapterContent jobs
- **THEN** a summary log entry at level success is written indicating 3 jobs were dispatched

#### Scenario: Nothing-to-do log emitted at info level
- **WHEN** OperationDispatcher routes chapters+parse+missing and all chapters with raw data are already in the catalog
- **THEN** a log entry at level info is written indicating nothing to do, and no child jobs are enqueued

#### Scenario: Dual-pass full missing emits four log entries
- **WHEN** OperationDispatcher routes chapters+full+missing with 2 chapters missing raw and 1 chapter missing catalog entry
- **THEN** four log entries are emitted: fetch-pass start, fetch-pass summary (2 jobs), parse-pass start, parse-pass summary (1 job)

#### Scenario: Log entries appear on coordinator PubSub channel
- **WHEN** OperationDispatcher is run as a coordinator (coordinator_job_id = its own job_id) and emits start/summary logs
- **THEN** the log entries are visible in the admin log viewer for that job
