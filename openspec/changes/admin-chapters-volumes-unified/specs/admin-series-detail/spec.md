## MODIFIED Requirements

### Requirement: Volumes section manages volumes for volumed series
For series with `format = "volumed"`, the page SHALL display volumes and chapters in a single unified collapsible section (see `admin-chapters-volumes-unified` spec). The section SHALL include an `[+ Add Volume]` action and per-volume delete controls with inline confirmation. For flat series, no volume controls SHALL be rendered.

#### Scenario: Volumes section hidden for flat series
- **WHEN** a flat series detail page is viewed
- **THEN** no volume controls (add, delete) are rendered

#### Scenario: Add volume creates a new volume
- **WHEN** admin submits a valid volume number in the unified section
- **THEN** a volume record is created and appears in the unified list

#### Scenario: Delete volume requires confirmation
- **WHEN** admin clicks the delete button for a volume
- **THEN** an inline confirmation is shown before the volume is removed
