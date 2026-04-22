# Spec: Admin Chapters / Volumes Unified Section

## Purpose

Defines the unified collapsible chapter and volume section on the `/admin/series/:slug` admin detail page, replacing the separate chapter list and volumes components.

## Requirements

### Requirement: Section is collapsible and collapsed by default
The unified section SHALL be rendered as an HTML `<details>` element. It SHALL be collapsed on initial page load (no `open` attribute). The `<summary>` SHALL be the only visible element when collapsed.

#### Scenario: Section renders collapsed on load
- **WHEN** an admin loads the series detail page
- **THEN** the chapters/volumes section is collapsed and only its summary line is visible

#### Scenario: Admin can expand the section
- **WHEN** an admin clicks the summary
- **THEN** the section expands to reveal its contents

### Requirement: Flat series shows a collapsible chapter list with gap markers
For series with `format = "flat"`, the section summary SHALL read `"N Chapters"` where N is the count of real chapters (excluding gap placeholders). The body SHALL render the same per-chapter rows as the previous chapter list: number, title, delete control, and gap placeholder rows for missing chapters.

#### Scenario: Summary shows chapter count
- **WHEN** a flat series has 50 stored chapters
- **THEN** the summary reads "50 Chapters"

#### Scenario: Gap placeholders render in flat list
- **WHEN** a flat series has a gap between chapter 3 and chapter 5
- **THEN** a "Missing" placeholder row appears between them

### Requirement: Volumed series shows nested collapsible volumes
For series with `format = "volumed"`, the outer `<details>` summary SHALL read `"N Volumes (M chapters)"` where N is the number of volumes and M is the total stored chapter count. Each volume SHALL be rendered as an inner `<details>` element, also collapsed by default, with a summary reading `"Vol. N — Title (K chapters)"` (title omitted if blank). The body of each volume `<details>` SHALL list that volume's chapters with delete controls.

#### Scenario: Outer summary shows volume and chapter counts
- **WHEN** a volumed series has 3 volumes and 36 total chapters
- **THEN** the outer summary reads "3 Volumes (36 chapters)"

#### Scenario: Per-volume summary shows volume label and chapter count
- **WHEN** Volume 2 is titled "The Journey" and has 12 chapters
- **THEN** its summary reads "Vol. 2 — The Journey (12 chapters)"

#### Scenario: Per-volume summary omits title when blank
- **WHEN** Volume 1 has no title and has 10 chapters
- **THEN** its summary reads "Vol. 1 (10 chapters)"

#### Scenario: Each volume's chapters are listed in its body
- **WHEN** admin expands a volume
- **THEN** only that volume's chapters are shown, each with a delete control

### Requirement: Volume delete requires inline confirmation
Each volume in a volumed series SHALL render a delete control at the bottom of its `<details>` body. Clicking delete SHALL trigger an inline confirmation (mirroring the chapter delete pattern). Confirming SHALL delete the volume and all its chapters. Cancelling SHALL restore the normal view.

#### Scenario: Delete control is present per volume
- **WHEN** admin expands a volume's details
- **THEN** a delete volume button is visible at the bottom of that volume's content

#### Scenario: Confirmation step appears before delete
- **WHEN** admin clicks the delete button for a volume
- **THEN** a confirmation row appears asking the admin to confirm; the volume is not yet deleted

#### Scenario: Confirmed delete removes the volume
- **WHEN** admin confirms deletion
- **THEN** the volume and its chapters are removed; a success flash is shown

#### Scenario: Cancel restores normal view
- **WHEN** admin cancels the deletion
- **THEN** the volume remains and the normal view is restored

### Requirement: Add volume form is accessible within the unified section
For volumed series, an `[+ Add Volume]` button SHALL appear at the bottom of the outer section's body. Clicking it SHALL reveal an inline form with number and optional title fields. Submitting a valid form SHALL create the volume. Cancelling SHALL hide the form.

#### Scenario: Add Volume button is present
- **WHEN** admin expands the unified section for a volumed series
- **THEN** an "Add Volume" button is visible at the bottom

#### Scenario: Inline form appears on click
- **WHEN** admin clicks "Add Volume"
- **THEN** an inline form with volume number and title fields is shown

#### Scenario: Valid submission creates a volume
- **WHEN** admin submits a unique volume number
- **THEN** the new volume appears in the list and a success flash is shown

#### Scenario: Duplicate number is rejected
- **WHEN** admin submits a volume number that already exists
- **THEN** a validation error is shown and no volume is created

### Requirement: Flat series does not show volume controls
For series with `format = "flat"`, no volume-related UI (add, delete, volume summaries) SHALL be rendered.

#### Scenario: No volume UI for flat series
- **WHEN** an admin views a flat series
- **THEN** no "Add Volume" button and no per-volume sections are rendered
