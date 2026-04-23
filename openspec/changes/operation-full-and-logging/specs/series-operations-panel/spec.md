## MODIFIED Requirements

### Requirement: Operations panel renders all selectable dimensions
The panel SHALL display radio groups for: artifact (Chapter list / Series meta / Cover / Chapters), operation (Fetch / Parse / Full), and scope (All / Missing / Range). Invalid combinations SHALL render as disabled radio options (not hidden). The "Missing" scope label SHALL adapt based on the selected operation type.

Disabled combinations:
- `cover + parse`: cover has no parse step
- `cover + full`: cover has no parse step

#### Scenario: Cover disables Parse operation
- **WHEN** admin selects Cover as the artifact
- **THEN** the Parse operation radio button is disabled (Cover has no parse step)

#### Scenario: Cover disables Full operation
- **WHEN** admin selects Cover as the artifact
- **THEN** the Full operation radio button is disabled (Cover has no parse step)

#### Scenario: Parse disabled when no raw data for artifact
- **WHEN** admin selects an artifact that has no raw results in the database
- **THEN** the Parse operation radio button is disabled for that artifact

#### Scenario: Missing label adapts per operation
- **WHEN** admin selects Fetch + Chapters + Missing
- **THEN** the Missing scope label reads "chapters without raw data"

#### Scenario: Missing label for Parse
- **WHEN** admin selects Parse + Chapters + Missing
- **THEN** the Missing scope label reads "chapters not in catalog"

## ADDED Requirements

### Requirement: Log viewer section is always rendered and starts collapsed
The job log viewer SHALL be rendered on every series admin page load, regardless of whether any jobs exist. It SHALL default to a collapsed state (matching the collapsible pattern of other admin sections such as health and metadata). It SHALL auto-expand when a new job is dispatched. When no jobs have been run, it SHALL display an empty-state message such as "No jobs yet."

#### Scenario: Log viewer present with no jobs
- **WHEN** admin navigates to a series detail page with no job history
- **THEN** the log viewer section is rendered in a collapsed state with an empty-state message

#### Scenario: Log viewer auto-expands on dispatch
- **WHEN** admin submits the operations form and a job is dispatched
- **THEN** the log viewer section expands to show the new job

#### Scenario: Log viewer starts collapsed on page load with existing jobs
- **WHEN** admin navigates to a series detail page where jobs have previously run
- **THEN** the log viewer section is rendered collapsed (operator must expand to see prior job history)
