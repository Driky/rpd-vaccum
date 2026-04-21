## ADDED Requirements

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
