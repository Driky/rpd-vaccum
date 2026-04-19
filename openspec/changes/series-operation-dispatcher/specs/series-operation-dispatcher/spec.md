# Spec: Series Operation Dispatcher

## Purpose

Defines `OperationDispatcher` — an Oban worker that routes targeted scrape/parse operations to the correct pipeline workers based on artifact type, operation, and scope.

## Requirements

### Requirement: OperationDispatcher routes chapter fetch operations by scope
For `artifact: "chapters", operation: "fetch"`, the system SHALL enqueue `FetchChapterContent` jobs according to scope: `all` → all chapters in the latest parsed chapter list; `missing` → chapters with no `scrape_raw_results` row; `range` → chapter numbers from `chapter_numbers` arg.

#### Scenario: Fetch all enqueues for every chapter in list
- **WHEN** OperationDispatcher runs with artifact=chapters, operation=fetch, scope=all
- **THEN** a FetchChapterContent job is enqueued for every chapter in the latest parsed chapter list

#### Scenario: Fetch missing enqueues only chapters without raw results
- **WHEN** OperationDispatcher runs with scope=missing and 3 of 10 chapters have no raw result
- **THEN** exactly 3 FetchChapterContent jobs are enqueued

#### Scenario: Fetch range enqueues only specified chapters
- **WHEN** OperationDispatcher runs with scope=range, chapter_numbers=[1,2,3]
- **THEN** FetchChapterContent jobs are enqueued for chapters 1, 2, and 3 only

### Requirement: OperationDispatcher routes chapter parse operations by scope
For `artifact: "chapters", operation: "parse"`, the system SHALL enqueue `ParseChapterContent` jobs for chapters that have raw results. Scope: `all` → all with raw results; `missing` → chapters with raw results but no `chapters` catalog row; `range` → specified numbers that have raw results.

#### Scenario: Parse missing enqueues chapters with raw but not stored
- **WHEN** OperationDispatcher runs with artifact=chapters, operation=parse, scope=missing
- **THEN** ParseChapterContent jobs are enqueued for chapters with scrape_raw_results but no chapters row

#### Scenario: Parse range skips chapters without raw results
- **WHEN** OperationDispatcher runs with scope=range and chapter 5 in the range has no raw result
- **THEN** chapter 5 is skipped (logged as warning) and no job enqueued for it

### Requirement: OperationDispatcher routes artifact-level operations
For non-chapter artifacts, the system SHALL enqueue the appropriate worker: `chapter_list` + `fetch` → `FetchChapterList`; `series_meta` + `fetch` → `FetchSeriesMeta`; `series_meta` + `parse` → `ParseSeriesMeta` (using latest raw meta result); `cover` + `fetch` → `FetchCover` (using cover_url from latest parsed meta). `cover` + `parse` SHALL be rejected as unsupported.

#### Scenario: Chapter list fetch enqueues FetchChapterList
- **WHEN** OperationDispatcher runs with artifact=chapter_list, operation=fetch
- **THEN** a FetchChapterList job is enqueued

#### Scenario: Series meta fetch enqueues FetchSeriesMeta
- **WHEN** OperationDispatcher runs with artifact=series_meta, operation=fetch
- **THEN** a FetchSeriesMeta job is enqueued

#### Scenario: Cover parse rejected
- **WHEN** OperationDispatcher receives artifact=cover, operation=parse
- **THEN** the job fails with an error message indicating this combination is unsupported
