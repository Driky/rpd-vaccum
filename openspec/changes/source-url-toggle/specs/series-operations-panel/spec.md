## MODIFIED Requirements

### Requirement: Source URL selector shown only for Fetch and Full operations
For `fetch` and `full` operations, the panel SHALL render a source URL section. When the operation is `parse`, the source URL section SHALL be hidden entirely.

When the series has saved source URLs:
- A toggle SHALL be shown with two modes: "Use saved URL" and "Enter new URL".
- In "Use saved URL" mode, a `<select>` populated with the series' saved URLs SHALL be shown.
- In "Enter new URL" mode, a text input SHALL be shown (initially empty).

When the series has no saved source URLs:
- No toggle is shown.
- A note "No URL saved for this series." SHALL be displayed.
- A text input SHALL be shown for the operator to enter a URL.

The active source URL (from select or text input) SHALL be tracked as `op_source_url`. The current mode SHALL be tracked as `op_url_mode` (`"saved"` or `"new"`).

#### Scenario: Source URL hidden for Parse
- **WHEN** admin selects Parse as the operation
- **THEN** the source URL section is not visible

#### Scenario: Toggle shown when saved URLs exist
- **WHEN** admin selects Fetch and the series has at least one saved source URL
- **THEN** a toggle with "Use saved URL" and "Enter new URL" options is visible

#### Scenario: Saved URL mode shows dropdown
- **WHEN** the toggle is set to "Use saved URL"
- **THEN** a `<select>` with the series' saved URLs is shown and the text input is hidden

#### Scenario: New URL mode shows text input
- **WHEN** the toggle is set to "Enter new URL"
- **THEN** a text input is shown and the `<select>` is hidden

#### Scenario: No toggle when no saved URLs
- **WHEN** admin selects Fetch and the series has no saved source URLs
- **THEN** no toggle is shown, a note "No URL saved for this series." is displayed, and a text input is shown

#### Scenario: Source URL shown for Fetch (saved URL pre-selected)
- **WHEN** admin selects Fetch and the series has saved source URLs and mode is "Use saved URL"
- **THEN** the `<select>` is visible and the first saved URL is pre-selected

## ADDED Requirements

### Requirement: Run button disabled when no effective source URL for fetch/full
For `fetch` and `full` operations, the Run button SHALL be disabled when `op_source_url` is `nil` or empty. A red hint message SHALL appear below the Run button explaining the reason.

#### Scenario: Run disabled with no saved URLs and empty input
- **WHEN** operation is Fetch, series has no saved URLs, and the text input is empty
- **THEN** the Run button is disabled and a red hint "A source URL is required." is shown below it

#### Scenario: Run disabled in new URL mode with empty input
- **WHEN** operation is Fetch, toggle is set to "Enter new URL", and the text input is empty
- **THEN** the Run button is disabled and a red hint "A source URL is required." is shown below it

#### Scenario: Run enabled when saved URL is selected
- **WHEN** operation is Fetch and a saved URL is selected in the dropdown
- **THEN** the Run button is enabled and no hint is shown

#### Scenario: Run enabled when custom URL is entered
- **WHEN** operation is Fetch, toggle is "Enter new URL", and the text input is non-empty
- **THEN** the Run button is enabled and no hint is shown

#### Scenario: Run always enabled for Parse (URL not required)
- **WHEN** operation is Parse and other conditions are valid
- **THEN** the Run button is enabled regardless of source URL state
