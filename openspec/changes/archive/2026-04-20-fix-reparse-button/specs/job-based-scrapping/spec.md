## MODIFIED Requirements

### Requirement: SpawnChapterFetch determines which chapters need fetching
The system SHALL spawn `FetchChapterContent` jobs only for chapters where no
`scrape_raw_results` row exists for `(series_id, chapter_number)` with
`artifact_type = 'chapter_content'`. Chapters that already have a raw result SHALL be
skipped, regardless of whether they have been stored to the `chapters` catalog table.

> **Note**: The behaviour of skipping chapters with existing raw results (even if not yet
> stored to `chapters`) is intentional and unchanged. Recovery of such chapters is handled
> by the Re-parse action (see `reparse-missing-chapters` spec). A smarter routing strategy
> (raw-but-not-stored → reparse; stored → skip; neither → fetch) is deferred to the series
> management redesign.

#### Scenario: Chapter with existing raw result is skipped by SpawnChapterFetch
- **WHEN** `SpawnChapterFetch` runs for a series and chapter N already has a `scrape_raw_results` row
- **THEN** no `FetchChapterContent` job is enqueued for chapter N

#### Scenario: Chapter without raw result gets a fetch job
- **WHEN** `SpawnChapterFetch` runs for a series and chapter N has no `scrape_raw_results` row
- **THEN** a `FetchChapterContent` job is enqueued for chapter N
