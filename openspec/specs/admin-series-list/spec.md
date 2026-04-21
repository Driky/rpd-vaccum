# Spec: Admin Series List

## Purpose

Defines the `/admin/series` list page: series cards with health indicators, navigation to the detail page, new-series modal, and multi-job log viewer.

## Requirements

### Requirement: Series cards display health indicators
Each series card SHALL display: chapter count, and badges for `missing_chapter_count` (red, when > 0), `missing_raw_count` (yellow, when > 0), and `reparse_count` (orange, when > 0). Badges SHALL be hidden when the count is zero.

#### Scenario: Red badge shown for chapter gaps
- **WHEN** a series has `missing_chapter_count > 0`
- **THEN** the card displays a red badge with the count

#### Scenario: No red badge when no gaps
- **WHEN** a series has `missing_chapter_count == 0`
- **THEN** no red badge is rendered on the card

#### Scenario: Multiple badges shown simultaneously
- **WHEN** a series has both `missing_raw_count > 0` and `missing_chapter_count > 0`
- **THEN** both yellow and red badges are visible on the card

### Requirement: Series cards navigate to the detail page
Clicking a series card SHALL navigate the admin to `/admin/series/:slug`.

#### Scenario: Card click navigates to detail
- **WHEN** an admin clicks a series card
- **THEN** the browser navigates to `/admin/series/:slug` for that series

### Requirement: [+ New series] modal triggers a scrape job
The `[+ New series]` button SHALL open a modal with a URL input. Submitting a valid URL SHALL dispatch a `ScrapeSeriesPage` Oban job, subscribe to its PubSub channel, and add the job to the active_jobs list. Submitting a blank URL SHALL show a validation error.

#### Scenario: Valid URL starts a scrape job
- **WHEN** an admin submits a valid series URL in the new-series modal
- **THEN** a `ScrapeSeriesPage` job is enqueued and appears in the log viewer selector

#### Scenario: Blank URL shows error
- **WHEN** an admin submits a blank URL
- **THEN** a validation error is shown and no job is enqueued

### Requirement: Multi-job log viewer with job selector
The log viewer SHALL be visible at the top of the page when `active_jobs` is non-empty. A `<select>` element SHALL list active jobs by label. Selecting a job SHALL display its streamed log entries. When all jobs complete, the log viewer SHALL be hidden (or remain visible with the last completed log — implementation decision).

#### Scenario: Log viewer hidden with no active jobs
- **WHEN** no scrape jobs are active
- **THEN** the log viewer is not rendered

#### Scenario: Log viewer visible when job is active
- **WHEN** a scrape job is active
- **THEN** the log viewer is rendered and shows log entries for the selected job

#### Scenario: Selector switches log view
- **WHEN** two jobs are active and admin selects the second in the dropdown
- **THEN** the log viewer shows log entries for the second job
