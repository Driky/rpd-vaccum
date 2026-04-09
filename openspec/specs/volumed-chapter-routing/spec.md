# Spec: Volumed Chapter Routing

## Purpose

Define how chapters belonging to volumed series are addressed, navigated, uploaded, tracked, and listed — distinct from flat series which use a single global chapter number.

## Requirements

### Requirement: Volumed chapters use semantic volume/chapter URLs
Volumed series chapters SHALL be accessible at `/serie/:slug/volume/:vol/chapter/:ch`, where `:vol` is the volume number and `:ch` is the chapter number within that volume. The global chapter number SHALL NOT appear in the URL.

#### Scenario: Volumed chapter URL resolves correctly
- **WHEN** a user navigates to `/serie/quest-academy/volume/7/chapter/32`
- **THEN** the chapter content for volume 7, chapter 32 of Quest Academy is displayed

#### Scenario: Flat chapter URL is unchanged
- **WHEN** a user navigates to `/serie/some-flat-series/47`
- **THEN** the chapter content for global chapter 47 is displayed as before

### Requirement: PDF upload for volumed series does not require global number
When uploading a chapter PDF for a volumed series, the system SHALL require only the chapter number within the volume. The global chapter number field SHALL NOT be shown.

#### Scenario: Upload form for volumed series omits global_number field
- **WHEN** a user is uploading a chapter PDF for a volumed series
- **THEN** the form shows only the chapter-within-volume number field, not a global number field

#### Scenario: Upload form for flat series still shows global_number field
- **WHEN** a user is uploading a chapter PDF for a flat series
- **THEN** the form shows the global number field as before

### Requirement: Adjacent chapter navigation works across volume boundaries
The system SHALL navigate to the correct previous and next chapter even when the boundary falls between volumes.

#### Scenario: Next chapter crosses volume boundary
- **WHEN** a user is reading the last chapter of volume 6 and navigates next
- **THEN** the system navigates to chapter 1 of volume 7

#### Scenario: Previous chapter crosses volume boundary
- **WHEN** a user is reading chapter 1 of volume 7 and navigates previous
- **THEN** the system navigates to the last chapter of volume 6

#### Scenario: First chapter of series has no previous
- **WHEN** a user is reading the first chapter of a volumed series
- **THEN** the previous button is disabled

#### Scenario: Last chapter of series has no next
- **WHEN** a user is reading the last chapter of a volumed series
- **THEN** the next button is disabled

### Requirement: Read-progress tracking uses chapter_id
The `read_chapters` table SHALL use `chapter_id` (FK to `chapters.id`) as the unique chapter identifier, replacing the previous `(series_id, global_number)` composite key.

#### Scenario: Marking a volumed chapter read
- **WHEN** a user scrolls past 75% of a volumed chapter
- **THEN** the chapter is marked read using its chapter_id

#### Scenario: Marking a flat chapter read is unchanged
- **WHEN** a user scrolls past 75% of a flat series chapter
- **THEN** the chapter is marked read (behavior unchanged, now uses chapter_id internally)

#### Scenario: Existing flat-series read progress is preserved after migration
- **WHEN** the database migration runs on a system with existing flat-series read records
- **THEN** all previously read chapters remain marked as read

### Requirement: "Continue reading" resolves to the correct URL for volumed series
`Reading.next_to_read/2` SHALL return enough information to construct a valid chapter URL for both flat and volumed series.

#### Scenario: next_to_read for volumed series returns volume and chapter number
- **WHEN** `Reading.next_to_read/2` is called for a volumed series
- **THEN** it returns `%{volume: vol_number, number: chapter_number}` for the next unread chapter

#### Scenario: next_to_read for flat series returns number only
- **WHEN** `Reading.next_to_read/2` is called for a flat series
- **THEN** it returns `%{volume: nil, number: global_number}` for the next unread chapter

#### Scenario: next_to_read default when no chapters read
- **WHEN** `Reading.next_to_read/2` is called and the user has no read history for the series
- **THEN** it returns the address of the first chapter in the series

### Requirement: Chapter list shows read status for volumed chapters
The series chapter list SHALL correctly highlight read chapters for volumed series using chapter_id-based tracking.

#### Scenario: Read chapters are visually marked in volumed series list
- **WHEN** a user views the chapter list for a volumed series they have read chapters in
- **THEN** each read chapter is visually marked as read

#### Scenario: Toggle read/unread works for volumed chapters
- **WHEN** a user clicks the read toggle for a volumed chapter in the list
- **THEN** the chapter's read state is toggled and the UI updates immediately
