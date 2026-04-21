## ADDED Requirements

### Requirement: Operations panel includes a secondary link to PDF chapter import
The operations panel SHALL render a secondary navigation link to the PDF import page (`/admin/series/:slug/import`) below the Run button. The link SHALL be visually subordinate to the Run button (smaller text, muted colour) and SHALL always be visible regardless of the selected artifact, operation, or scope.

#### Scenario: PDF import link is present on the operations panel
- **WHEN** an admin views the series detail page
- **THEN** a "Import chapter from PDF" link is visible within the operations panel section

#### Scenario: PDF import link navigates to the import page
- **WHEN** admin clicks the "Import chapter from PDF" link
- **THEN** the browser navigates to `/admin/series/:slug/import`
