# Spec: Admin Components

## Purpose

Defines shared LiveView function components and helper functions in
`RpdReaderWeb.AdminComponents` used across admin and scrapper UI pages.
Covers reusable rendering primitives (log viewer) and formatting helpers
(datetime/date formatting) that are extracted to avoid duplication between
LiveView modules.

## Requirements

### Requirement: AdminComponents provides a shared log_viewer component
`RpdReaderWeb.AdminComponents` SHALL expose a `log_viewer/1` function component accepting attrs: `log` (list of strings), `status` (`:running` or `{:done, :ok | :error}`), and `id` (string). It SHALL render a scrollable monospace log div. While `status == :running` it SHALL show a blinking cursor. It SHALL include a `phx-hook` for auto-scrolling to the bottom on update.

#### Scenario: Running cursor shown while in progress
- **WHEN** `log_viewer` is rendered with `status={:running}`
- **THEN** a blinking cursor element is visible at the bottom of the log

#### Scenario: No cursor shown when done
- **WHEN** `log_viewer` is rendered with `status={{:done, :ok}}`
- **THEN** no blinking cursor is present

#### Scenario: Log lines rendered
- **WHEN** `log` contains `["Line 1", "Line 2"]`
- **THEN** both lines appear in the rendered output

### Requirement: AdminComponents provides format_datetime/1 and format_date/1 helpers
`RpdReaderWeb.AdminComponents` SHALL expose:
- `format_datetime/1` — formats a `DateTime`, `NaiveDateTime`, or `nil` as `"YYYY-MM-DD HH:MM:SS"` (or `"—"` for nil)
- `format_date/1` — formats a `DateTime` or `nil` as `"YYYY-MM-DD"` (or `"—"` for nil)

#### Scenario: format_datetime with DateTime
- **WHEN** `format_datetime(%DateTime{})` is called
- **THEN** it returns a string in `"YYYY-MM-DD HH:MM:SS"` format

#### Scenario: format_datetime with NaiveDateTime
- **WHEN** `format_datetime(%NaiveDateTime{})` is called
- **THEN** it returns a string in `"YYYY-MM-DD HH:MM:SS"` format

#### Scenario: format_datetime with nil
- **WHEN** `format_datetime(nil)` is called
- **THEN** it returns `"—"`

#### Scenario: format_date with DateTime
- **WHEN** `format_date(%DateTime{})` is called
- **THEN** it returns a string in `"YYYY-MM-DD"` format

#### Scenario: format_date with nil
- **WHEN** `format_date(nil)` is called
- **THEN** it returns `"—"`
