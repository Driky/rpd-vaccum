## MODIFIED Requirements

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
