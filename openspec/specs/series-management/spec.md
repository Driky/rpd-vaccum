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

#### Scenario: Chapter appears in series after import
- **WHEN** a PDF chapter is successfully imported
- **THEN** the chapter count for the series is updated and the chapter is accessible at `/serie/:slug/:global_number`
