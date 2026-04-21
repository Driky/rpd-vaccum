# Spec: Series Management

## Purpose

Defines the admin-only series management UI: access control, chapter deletion, and series health badges.

## Requirements

### Requirement: Series management is restricted to admin users
The `/series-management` route SHALL be moved to the `require_admin_user` live_session. Non-admin authenticated users SHALL be redirected when attempting to access it.

#### Scenario: Admin can access series management
- **WHEN** an admin user navigates to `/series-management`
- **THEN** the page loads successfully

#### Scenario: Non-admin is redirected
- **WHEN** a non-admin authenticated user navigates to `/series-management`
- **THEN** they are redirected (not shown the page)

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
