# Spec: Series Management

## Purpose

Defines the admin-only series management UI: access control, creating series and volumes, and adding chapters via PDF upload.

## Requirements

### Requirement: Series management is restricted to admin users
The `/series-management` route SHALL be moved to the `require_admin_user` live_session. Non-admin authenticated users SHALL be redirected when attempting to access it.

#### Scenario: Admin can access series management
- **WHEN** an admin user navigates to `/series-management`
- **THEN** the page loads successfully

#### Scenario: Non-admin is redirected
- **WHEN** a non-admin authenticated user navigates to `/series-management`
- **THEN** they are redirected (not shown the page)

### Requirement: Admin can create a new series
The series management page SHALL provide an "Add Series" action that accepts: `slug` (required, unique, kebab-case), `title` (required), `format` ("flat" or "volumed", required). On success, the new series appears in the list immediately.

#### Scenario: Create flat series
- **WHEN** an admin submits a valid slug, title, and format "flat"
- **THEN** a new series row is inserted and displayed in the management list

#### Scenario: Create volumed series
- **WHEN** an admin submits a valid slug, title, and format "volumed"
- **THEN** a new series row with `format = "volumed"` is inserted

#### Scenario: Duplicate slug rejected
- **WHEN** an admin submits a slug that already exists
- **THEN** an inline error is shown and no row is inserted

#### Scenario: Slug validation
- **WHEN** an admin submits an empty slug
- **THEN** an inline validation error is shown

### Requirement: Admin can create a volume for a volumed series
For series with `format = "volumed"`, the series management page SHALL provide an "Add Volume" action accepting: `number` (required, integer, unique within series), `title` (optional).

#### Scenario: Create volume
- **WHEN** an admin submits a valid volume number for a volumed series
- **THEN** a volume row is inserted and displayed under the series

#### Scenario: Volume action hidden for flat series
- **WHEN** a series has `format = "flat"`
- **THEN** no "Add Volume" action is shown for that series

#### Scenario: Duplicate volume number rejected
- **WHEN** an admin submits a volume number that already exists for the series
- **THEN** an inline error is shown and no row is inserted

### Requirement: Admin can add a chapter via PDF upload
The series management page SHALL provide an "Add Chapter" action per series (and per volume for volumed series). The action SHALL accept: a PDF file upload, a `global_number` (required, integer), and optionally a `volume_number` (for volumed series). See the `pdf-import` spec for upload and processing behaviour.

After the PDF is processed and the chapter number is known, the system SHALL check whether a chapter with the same number already exists for the series. If a duplicate is found, a visible warning SHALL be displayed in the preview step of the upload modal before the user confirms. On confirm, if a duplicate was detected, the system SHALL update (upsert) the existing chapter row with the newly extracted content, preserving the chapter's database ID.

#### Scenario: Chapter appears in series after import
- **WHEN** a PDF chapter is successfully imported
- **THEN** the chapter count for the series is updated and the chapter is accessible at `/serie/:slug/:global_number`

#### Scenario: Duplicate chapter number shows warning at preview
- **WHEN** the admin uploads a PDF whose chapter number already exists for the series
- **THEN** a warning is displayed in the preview modal indicating the chapter already exists and will be replaced

#### Scenario: Duplicate chapter is replaced on confirm
- **WHEN** the admin confirms an upload for a chapter number that already exists
- **THEN** the existing chapter row is updated with the new content (title, content, content_html, word_count, source) and the chapter ID is unchanged

#### Scenario: No warning when chapter number is new
- **WHEN** the admin uploads a PDF whose chapter number does not yet exist for the series
- **THEN** no warning is shown and the chapter is inserted as a new row on confirm

### Requirement: Admin can delete a chapter from the series page
When viewing a series page as an admin, the system SHALL display a delete control beside each chapter in the chapter list. The delete control SHALL require inline confirmation before executing. On confirmation, the chapter SHALL be permanently deleted from the database, and all associated reading progress SHALL be removed automatically via the existing FK cascade. The chapter list SHALL refresh immediately after deletion. Non-admin users SHALL NOT see any delete controls.

#### Scenario: Admin sees delete controls on series page
- **WHEN** an admin user views a series page
- **THEN** a trash icon (or delete button) is visible beside each chapter in the chapter list

#### Scenario: Non-admin sees no delete controls
- **WHEN** a non-admin authenticated user views a series page
- **THEN** no delete controls are visible in the chapter list

#### Scenario: Clicking delete shows inline confirmation
- **WHEN** an admin clicks the delete control for a chapter
- **THEN** that chapter row displays an inline confirmation prompt with a Cancel and a Confirm Delete option, and no other chapter rows are affected

#### Scenario: Cancel dismisses confirmation
- **WHEN** an admin clicks Cancel on the inline confirmation
- **THEN** the chapter row returns to its normal state and the chapter is not deleted

#### Scenario: Confirming delete removes the chapter
- **WHEN** an admin confirms the deletion of a chapter
- **THEN** the chapter is removed from the database, the chapter list refreshes without that chapter, and reading progress for that chapter is removed

#### Scenario: Reading progress cascade-deleted
- **WHEN** a chapter is deleted by an admin
- **THEN** all `read_chapters` rows referencing that chapter are removed automatically (via DB cascade) without any explicit application-level cleanup
