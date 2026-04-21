# Spec: Series Operations Panel

## Purpose

Defines the configurable operations form on `SeriesAdminShowLive`, replacing the operations stub. Covers artifact selection, operation type, scope, range input, and dispatch.

## Requirements

### Requirement: Operations panel renders all selectable dimensions
The panel SHALL display radio groups for: artifact (Chapter list / Series meta / Cover / Chapters), operation (Fetch / Parse / Full), and scope (All / Missing / Range). Invalid combinations SHALL render as disabled radio options (not hidden). The "Missing" scope label SHALL adapt based on the selected operation type.

#### Scenario: Cover disables Parse operation
- **WHEN** admin selects Cover as the artifact
- **THEN** the Parse operation radio button is disabled (Cover has no parse step)

#### Scenario: Parse disabled when no raw data for artifact
- **WHEN** admin selects an artifact that has no raw results in the database
- **THEN** the Parse operation radio button is disabled for that artifact

#### Scenario: Missing label adapts per operation
- **WHEN** admin selects Fetch + Chapters + Missing
- **THEN** the Missing scope label reads "chapters without raw data"

#### Scenario: Missing label for Parse
- **WHEN** admin selects Parse + Chapters + Missing
- **THEN** the Missing scope label reads "chapters not in catalog"

### Requirement: Range input validates and blocks submission on error
When Scope = Range is selected, a text input SHALL appear. On blur, the input SHALL be validated via `ChapterRange.parse/2` with `max: series.last_chapter`. Valid input SHALL show "N chapters" feedback. Invalid input SHALL show the error message. The Run button SHALL be disabled when `range_error` is set.

#### Scenario: Valid range shows chapter count
- **WHEN** admin enters "1-4, 6" and the input loses focus
- **THEN** feedback shows "6 chapters" and Run is enabled

#### Scenario: Invalid range shows error and disables Run
- **WHEN** admin enters "abc" and the input loses focus
- **THEN** an error message is shown and the Run button is disabled

#### Scenario: Number exceeding cap shows error
- **WHEN** admin enters a chapter number greater than `series.last_chapter`
- **THEN** an error message mentions the exceeded cap and Run is disabled

### Requirement: Submitting the form dispatches an OperationDispatcher job
A valid form submission SHALL enqueue an `OperationDispatcher` Oban job with the selected config, and add the job to the series-scoped log viewer selector.

#### Scenario: Valid submission enqueues OperationDispatcher
- **WHEN** admin submits the operations form with valid selections
- **THEN** an OperationDispatcher job is inserted with the correct artifact, operation, scope, and chapter_numbers args

#### Scenario: Job appears in log viewer after submit
- **WHEN** admin submits the form
- **THEN** the new job appears in the series-scoped log viewer selector immediately

### Requirement: Source URL selector shown only for Fetch and Full operations
The source URL `<select>` SHALL be visible when operation is Fetch or Full. It SHALL be hidden when operation is Parse.

#### Scenario: Source URL hidden for Parse
- **WHEN** admin selects Parse as the operation
- **THEN** the source URL selector is not visible

#### Scenario: Source URL shown for Fetch
- **WHEN** admin selects Fetch as the operation
- **THEN** the source URL selector is visible with the series' saved URLs

### Requirement: Operations panel includes a secondary link to PDF chapter import
The operations panel SHALL render a secondary navigation link to the PDF import page (`/admin/series/:slug/import`) below the Run button. The link SHALL be visually subordinate to the Run button (smaller text, muted colour) and SHALL always be visible regardless of the selected artifact, operation, or scope.

#### Scenario: PDF import link is present on the operations panel
- **WHEN** an admin views the series detail page
- **THEN** a "Import chapter from PDF" link is visible within the operations panel section

#### Scenario: PDF import link navigates to the import page
- **WHEN** admin clicks the "Import chapter from PDF" link
- **THEN** the browser navigates to `/admin/series/:slug/import`
