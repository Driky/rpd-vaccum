## MODIFIED Requirements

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
