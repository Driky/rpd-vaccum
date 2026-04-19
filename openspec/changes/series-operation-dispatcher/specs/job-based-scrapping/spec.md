## MODIFIED Requirements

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
