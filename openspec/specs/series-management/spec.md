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
When viewing a series detail page **in the admin section** (`SeriesAdminShowLive`), the system SHALL display a delete control beside each real chapter in the admin chapter list section. The delete control SHALL require inline confirmation before executing. On confirmation, the chapter SHALL be permanently deleted from the database, and all associated reading progress SHALL be removed automatically via the existing FK cascade. The chapter list SHALL refresh immediately after deletion. The reader-facing `SeriesShowLive` SHALL NOT display any delete controls for any user.

#### Scenario: Admin sees delete controls on admin detail page
- **WHEN** an admin user views the chapter list section on `/admin/series/:slug`
- **THEN** a delete control is visible beside each real chapter row

#### Scenario: No delete controls on reader series page
- **WHEN** any user (admin or not) views the reader series page at `/serie/:series`
- **THEN** no delete controls are visible in the chapter list

#### Scenario: Clicking delete shows inline confirmation
- **WHEN** an admin clicks the delete control for a chapter on the admin page
- **THEN** that chapter row displays an inline confirmation prompt and no other rows are affected

#### Scenario: Cancel dismisses confirmation
- **WHEN** an admin clicks Cancel on the inline confirmation
- **THEN** the row returns to its normal state and the chapter is not deleted

#### Scenario: Confirming delete removes the chapter
- **WHEN** an admin confirms deletion on the admin page
- **THEN** the chapter is removed, the list refreshes, and reading progress is cascade-deleted
