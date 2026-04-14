## MODIFIED Requirements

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
