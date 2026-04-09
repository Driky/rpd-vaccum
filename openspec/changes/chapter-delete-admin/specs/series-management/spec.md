## ADDED Requirements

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
