## ADDED Requirements

### Requirement: OperationDispatcher routes "full" operation for chapter_list and series_meta
For `artifact: "chapter_list", operation: "full"` and `artifact: "series_meta", operation: "full"`, the system SHALL route identically to `operation: "fetch"` for the same artifact. Since fetch workers already auto-chain their parse worker on success, no additional steps are needed.

#### Scenario: chapter_list full routes as fetch
- **WHEN** OperationDispatcher runs with artifact=chapter_list, operation=full
- **THEN** a FetchChapterList job is enqueued (identical to artifact=chapter_list, operation=fetch)

#### Scenario: series_meta full routes as fetch
- **WHEN** OperationDispatcher runs with artifact=series_meta, operation=full
- **THEN** a FetchSeriesMeta job is enqueued (identical to artifact=series_meta, operation=fetch)

### Requirement: OperationDispatcher routes "full" for chapters with scope all or range
For `artifact: "chapters", operation: "full", scope: "all"` and `scope: "range"`, the system SHALL route identically to `operation: "fetch"` with the same scope. Fetch workers auto-chain parse, so no additional dispatch is needed.

#### Scenario: chapters full all routes as fetch all
- **WHEN** OperationDispatcher runs with artifact=chapters, operation=full, scope=all
- **THEN** FetchChapterContent jobs are enqueued for every chapter in the latest parsed chapter list (identical to operation=fetch, scope=all)

#### Scenario: chapters full range routes as fetch range
- **WHEN** OperationDispatcher runs with artifact=chapters, operation=full, scope=range, chapter_numbers=[1,2,3]
- **THEN** FetchChapterContent jobs are enqueued for chapters 1, 2, and 3 (identical to operation=fetch, scope=range)

### Requirement: OperationDispatcher routes "full" for chapters with scope missing as dual dispatch
For `artifact: "chapters", operation: "full", scope: "missing"`, the system SHALL perform two passes in a single dispatcher run: a fetch pass (identical to `fetch + missing`) targeting chapters with no raw result, and a parse pass (identical to `parse + missing`) targeting chapters with raw but no catalog entry. The passes are independent and non-overlapping — chapters being fetched have no raw yet and will not be selected by the parse pass.

#### Scenario: full missing enqueues fetch pass for chapters without raw
- **WHEN** OperationDispatcher runs with artifact=chapters, operation=full, scope=missing, and 5 chapters have no raw result
- **THEN** 5 FetchChapterContent jobs are enqueued for those chapters

#### Scenario: full missing enqueues parse pass for chapters with raw but no catalog entry
- **WHEN** OperationDispatcher runs with artifact=chapters, operation=full, scope=missing, and 3 chapters have raw results but no catalog row
- **THEN** 3 ParseChapterContent jobs are enqueued for those chapters

#### Scenario: full missing passes do not overlap
- **WHEN** OperationDispatcher runs with artifact=chapters, operation=full, scope=missing
- **THEN** no chapter receives both a FetchChapterContent and a ParseChapterContent job from the same dispatcher run (the fetch pass targets chapters with no raw; the parse pass targets chapters with raw)

#### Scenario: full missing with nothing to do completes cleanly
- **WHEN** OperationDispatcher runs with artifact=chapters, operation=full, scope=missing, and all chapters have both raw results and catalog entries
- **THEN** zero jobs are enqueued and the dispatcher completes successfully

### Requirement: OperationDispatcher logs a start message and a summary for every route
Every route clause in OperationDispatcher SHALL emit a structured log line at the start of the operation and a summary log line upon completion. The start log SHALL describe the artifact, operation, and scope being processed. The summary log SHALL state the number of child jobs enqueued or "nothing to do" if zero jobs were enqueued.

All log calls SHALL pass `coordinator_job_id` as the fourth argument.

#### Scenario: Start log emitted before enqueuing children
- **WHEN** OperationDispatcher routes any artifact/operation/scope combination
- **THEN** a log entry is written before any child jobs are enqueued, describing the route being executed

#### Scenario: Summary log with count when children are enqueued
- **WHEN** OperationDispatcher enqueues 5 FetchChapterContent jobs
- **THEN** a summary log entry is written after enqueuing, indicating 5 jobs were dispatched

#### Scenario: Summary log indicates nothing to do when zero children enqueued
- **WHEN** OperationDispatcher routes chapters+fetch+missing and all chapters already have raw results
- **THEN** a log entry with level info is written indicating "nothing to do" or equivalent

#### Scenario: chapters full missing emits two summary lines
- **WHEN** OperationDispatcher routes chapters+full+missing and enqueues 2 fetch jobs and 3 parse jobs
- **THEN** two summary log lines are written: one for the fetch pass (2 jobs) and one for the parse pass (3 jobs)
