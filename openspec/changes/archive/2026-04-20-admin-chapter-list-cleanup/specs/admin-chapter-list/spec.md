# Spec: Admin Chapter List

## Purpose

Defines the chapter management section on `SeriesAdminShowLive` and the cleanup of admin controls from `SeriesShowLive`.

## Requirements

### Requirement: Admin chapter list section shows chapters with delete controls and gap placeholders
The chapter list section in `SeriesAdminShowLive` SHALL use `Catalog.list_chapters_with_gaps/1`. Real chapter rows SHALL display a delete control. Placeholder rows (`missing: true`) SHALL display a "Missing" label with no delete control and no interactivity.

#### Scenario: Real chapter row has delete control
- **WHEN** an admin views the chapter list section on the admin detail page
- **THEN** each real chapter row shows a delete icon or button

#### Scenario: Placeholder row has no delete control
- **WHEN** the chapter list contains a placeholder for a missing chapter
- **THEN** the placeholder row has no delete button and is not clickable

#### Scenario: Chapters and placeholders appear in correct order
- **WHEN** chapters 1, 2, 4 exist (chapter 3 is missing)
- **THEN** the list shows: chapter 1, chapter 2, placeholder 3, chapter 4 — in that order

### Requirement: Delete chapter from admin section requires confirmation
The admin chapter list SHALL provide per-chapter delete with inline confirmation. Confirming SHALL delete the chapter from the database and refresh the list. Cancelling SHALL restore the row to normal.

#### Scenario: Delete requires confirmation
- **WHEN** admin clicks delete on a chapter
- **THEN** an inline confirmation prompt replaces the row, with Cancel and Confirm options

#### Scenario: Confirmed delete removes the chapter
- **WHEN** admin confirms deletion
- **THEN** the chapter is deleted and the list refreshes without that chapter

#### Scenario: Cancelled delete restores the row
- **WHEN** admin clicks Cancel on the confirmation
- **THEN** the row returns to its normal state

### Requirement: SeriesShowLive renders no admin delete controls
`SeriesShowLive` SHALL NOT render delete controls for any user, including admins. It SHALL use `Catalog.list_chapters_with_gaps/1` to display placeholder rows for all users.

#### Scenario: Admin sees no delete controls on reader page
- **WHEN** an admin user views a series page
- **THEN** no delete icon or button is visible on any chapter row

#### Scenario: Placeholder rows visible to non-admin
- **WHEN** a non-admin user views a series with missing chapters
- **THEN** placeholder rows are displayed without any admin controls
