# Spec: Reparse Missing Chapters

## Purpose

Defines the capability to trigger re-parsing of chapters that have raw scrape data in
`scrape_raw_results` but no corresponding row in the `chapters` catalog table. Exposed
through the Scrapper UI as the "Re-parse from raw data" button.

## Requirements

### Requirement: ScrapperLive exposes re-parse action for series with parseable chapters
The system SHALL render the "Re-parse from raw data" button as a live, clickable control
(not dead HTML) whenever a series has at least one chapter with raw data but no catalog
entry. Clicking it SHALL enqueue one `ParseChapterContent` Oban job per such chapter and
display a flash message with the count of jobs enqueued.

#### Scenario: Button triggers re-parse jobs
- **WHEN** an admin clicks "Re-parse from raw data" for a series with `reparse_count > 0`
- **THEN** one `ParseChapterContent` job is enqueued per chapter with raw data but no catalog entry
- **THEN** a flash info message shows the number of jobs enqueued

#### Scenario: Button is disabled when nothing to reparse
- **WHEN** a series has `reparse_count = 0` (all raw-data chapters are already stored)
- **THEN** the Re-parse button is rendered disabled

#### Scenario: Button is disabled during an active scrape
- **WHEN** `scrape_status == :running`
- **THEN** the Re-parse button is rendered disabled regardless of `reparse_count`

### Requirement: JobQueries exposes find_chapters_needing_reparse/1
The system SHALL provide `JobQueries.find_chapters_needing_reparse/1` that accepts a
`series_id` and returns a list of maps, each containing: `raw_result_id`, `chapter_number`,
`chapter_title` (from latest chapter list parse, or `"Chapter N"` fallback), `series_id`,
`adapter_module`. Only chapters with `artifact_type = "chapter_content"` in
`scrape_raw_results` and no matching row in `chapters` (matched on `series_id` +
`global_number`) SHALL be returned.

#### Scenario: Returns only chapters missing from catalog
- **WHEN** a series has 5 raw results and 3 matching chapters rows
- **THEN** `find_chapters_needing_reparse/1` returns 2 maps (one per missing chapter)

#### Scenario: Returns empty list when all chapters are stored
- **WHEN** every chapter in `scrape_raw_results` has a matching row in `chapters`
- **THEN** `find_chapters_needing_reparse/1` returns `[]`

### Requirement: series_info carries reparse_count
The `series_info` map returned by `Catalog.list_series/0` and `Catalog.get_series_meta/1`
SHALL include a `reparse_count` field (non-negative integer) reflecting the number of
chapters with raw data but no catalog entry for that series.

#### Scenario: reparse_count reflects actual gap
- **WHEN** a series has 10 raw chapter results and 8 chapters in the catalog
- **THEN** `series_info.reparse_count` equals 2

#### Scenario: reparse_count is zero when all raw chapters are stored
- **WHEN** all raw chapter results have matching catalog entries
- **THEN** `series_info.reparse_count` equals 0
