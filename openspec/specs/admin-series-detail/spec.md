# Spec: Admin Series Detail

## Purpose

Defines the `/admin/series/:slug` per-series admin page: health indicators, metadata editing, volume management, series delete, series-scoped log viewer, and operations stub.

## Requirements

### Requirement: Health section displays series metrics
The page SHALL display a health section showing: stored chapter count, `missing_chapter_count`, `reparse_count`, and `missing_raw_count` as labeled indicators.

#### Scenario: Health metrics render correctly
- **WHEN** an admin views a series detail page
- **THEN** all four health metrics are displayed with correct values

#### Scenario: Zero values display as zero
- **WHEN** a series has no gaps and no missing raw data
- **THEN** the health section shows zeros for gap and missing-raw counts

### Requirement: Metadata section allows editing title and synopsis overrides
The page SHALL provide an inline form for `title_override` and `synopsis_override`. Saving a non-blank value SHALL set the override. Saving a blank value SHALL clear the override (reverting to the scraped value).

#### Scenario: Saving title override
- **WHEN** admin enters a title and saves
- **THEN** the override is stored and displayed

#### Scenario: Clearing title override
- **WHEN** admin submits a blank title
- **THEN** the override is removed from meta.json

### Requirement: Volumes section manages volumes for volumed series
For series with `format = "volumed"`, the page SHALL display volumes and chapters in a single unified collapsible section (see `admin-chapters-volumes-unified` spec). The section SHALL include an `[+ Add Volume]` action and per-volume delete controls with inline confirmation. For flat series, no volume controls SHALL be rendered.

#### Scenario: Volumes section hidden for flat series
- **WHEN** a flat series detail page is viewed
- **THEN** no volume controls (add, delete) are rendered

#### Scenario: Add volume creates a new volume
- **WHEN** admin submits a valid volume number in the unified section
- **THEN** a volume record is created and appears in the unified list

#### Scenario: Delete volume requires confirmation
- **WHEN** admin clicks the delete button for a volume
- **THEN** an inline confirmation is shown before the volume is removed

### Requirement: Delete series removes series and all associated data
A delete action SHALL require inline confirmation. On confirmation, the series record, all chapters, and all reading progress SHALL be deleted.

#### Scenario: Delete requires confirmation
- **WHEN** admin clicks delete without confirming
- **THEN** the series is not deleted

#### Scenario: Confirmed delete removes the series
- **WHEN** admin confirms deletion
- **THEN** the series is removed and admin is redirected to `/admin/series`

### Requirement: Series-scoped log viewer shows jobs and persists on discard
The log viewer SHALL be visible when any tracked Oban jobs are in the `active_jobs` list. A `<select>` SHALL list tracked jobs. Hidden when `active_jobs` is empty.

When a job is added to the log viewer (via form submit or on page load), the LiveView SHALL subscribe to the job's PubSub channel and immediately load any existing `scrape_job_logs` rows from the database. This ensures errors written before the subscription was established (race condition: job crashes before subscribe completes) are always displayed.

When a tracked job transitions to `:completed`, it SHALL be removed from `active_jobs` (log viewer hides if no jobs remain). When a tracked job transitions to `:discarded`, it SHALL remain in `active_jobs` with status `:discarded` so the error logs remain visible.

#### Scenario: Log viewer hidden when no jobs are tracked
- **WHEN** no jobs are in the active_jobs list
- **THEN** the log viewer is not rendered

#### Scenario: Log viewer visible when series job is active
- **WHEN** a scrape job for this series is active
- **THEN** the log viewer renders with the job in the selector

#### Scenario: Historical DB logs shown on subscribe
- **WHEN** a job crashes before the LiveView subscribes to its PubSub channel
- **THEN** the log viewer still shows the error because logs are loaded from DB on subscribe

#### Scenario: Log viewer stays open on discard
- **WHEN** a tracked job is discarded (job_state :discarded received)
- **THEN** the log viewer remains visible with the error logs so the admin can see what failed

### Requirement: Operations stub renders without error
The page SHALL render an operations placeholder section that does not produce an error.

#### Scenario: Operations stub renders
- **WHEN** an admin views the series detail page
- **THEN** the operations stub section is visible without error
