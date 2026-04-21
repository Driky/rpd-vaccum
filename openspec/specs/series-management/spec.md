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
For series with `format = "volumed"`, the series management page SHALL provide an "Add Volume" action accepting: `number` (required, integer, unique within series), `title` (optional). The LiveView SHALL load the series via `Catalog.get_series!/1` rather than accessing `Repo` directly.

#### Scenario: Create volume
- **WHEN** an admin submits a valid volume number for a volumed series
- **THEN** a volume row is inserted and displayed under the series

#### Scenario: Volume action hidden for flat series
- **WHEN** a series has `format = "flat"`
- **THEN** no "Add Volume" action is shown for that series

#### Scenario: Duplicate volume number rejected
- **WHEN** an admin submits a volume number that already exists for the series
- **THEN** an inline error is shown and no row is inserted

### Requirement: SeriesManagementLive upload modal uses async Oban job

The PDF upload modal in `SeriesManagementLive` SHALL operate in two steps:

**Step 1 — form**: user selects a PDF file and enters the chapter number (and volume number
for volumed series), then submits. On submit, the LiveView SHALL:
1. Copy the Phoenix temp file to a stable path (via `File.cp/2`) within
   `consume_uploaded_entries`
2. Enqueue an `ImportPdfChapter` Oban job with `series_id`, chapter number args, and
   the copied file path
3. Subscribe to the `"scrape:job:<job_id>"` PubSub topic
4. Assign `pdf_job_id`, `pdf_log: []`, and `pdf_status: :running`

**Step 2 — log view**: the modal transitions to show streaming job logs. The LiveView SHALL
handle PubSub messages:
- `{:scrape_log, _, %{message: msg}}` — append `msg` to `pdf_log`
- `{:job_state, _, :completed}` — set `pdf_status: {:done, :ok}`, refresh `series` list
- `{:job_state, _, :discarded}` — set `pdf_status: {:done, :error}`

The modal SHALL show a running cursor animation while `pdf_status == :running`, a success
banner when `{:done, :ok}`, and an error banner when `{:done, :error}`. The Close button
SHALL be enabled only when `pdf_status` is `{:done, _}`.

The synchronous `process_upload` / `confirm_chapter` path (with preview step) SHALL be
removed. Batch upload is out of scope; `allow_upload` remains limited to one file entry.

#### Scenario: submit enqueues job and subscribes
- **WHEN** user submits the upload form with a valid PDF and chapter number
- **THEN** `ImportPdfChapter` is enqueued, LiveView subscribes to the job's PubSub channel,
  and `pdf_status` is set to `:running`

#### Scenario: log messages stream to modal
- **WHEN** the job broadcasts `{:scrape_log, _, %{message: "Extracting PDF…"}}`
- **THEN** the message appears in the modal log viewer

#### Scenario: success closes and refreshes
- **WHEN** the job broadcasts `{:job_state, _, :completed}`
- **THEN** `pdf_status` becomes `{:done, :ok}`, the series list is refreshed, and the
  Close button becomes enabled

#### Scenario: failure shows error banner
- **WHEN** the job broadcasts `{:job_state, _, :discarded}`
- **THEN** `pdf_status` becomes `{:done, :error}` and an error banner is shown with the
  log visible for diagnosis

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

### Requirement: Series management card displays missing chapter count badge
When a series has `missing_chapter_count > 0`, the series management card SHALL render a
red-backed badge showing "X missing chapter(s)" alongside the existing yellow "X chapters
without raw data" badge. The badge SHALL not be shown when `missing_chapter_count == 0`.

#### Scenario: Badge shown when gaps exist
- **WHEN** a series has `missing_chapter_count > 0`
- **THEN** the series management card displays a red-backed "X missing chapter(s)" badge

#### Scenario: Badge hidden when no gaps
- **WHEN** a series has `missing_chapter_count == 0`
- **THEN** no red missing-chapter badge is rendered on the management card

#### Scenario: Both badges can appear simultaneously
- **WHEN** a series has both `missing_raw_count > 0` and `missing_chapter_count > 0`
- **THEN** both the yellow raw badge and the red missing-chapter badge are shown
