## MODIFIED Requirements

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
