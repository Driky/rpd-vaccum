## REMOVED Requirements

### Requirement: Admin can create a new series
**Reason**: Series creation via UI is replaced by the new-series scrape modal in `admin-series-list`. The `Catalog.create_series/1` function remains; only the `SeriesManagementLive` UI form is removed.
**Migration**: Use the `[+ New series]` modal on `/admin/series` to add a series via URL scrape. Direct DB creation is still available for edge cases.

### Requirement: Admin can create a volume for a volumed series
**Reason**: Volume management moves to `SeriesAdminShowLive` (see `admin-series-detail` spec).
**Migration**: Use `/admin/series/:slug` to manage volumes.

### Requirement: SeriesManagementLive upload modal uses async Oban job
**Reason**: PDF import moves to `/admin/series/:slug/import` (PdfImportLive route updated). The `PdfImportLive` module and its logic are unchanged; only the route path changes.
**Migration**: Access PDF import via `/admin/series/:slug/import`.
