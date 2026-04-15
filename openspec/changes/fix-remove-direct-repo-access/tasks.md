## 1. Catalog — new lookup functions

- [ ] 1.1 Add `Catalog.get_series!(id)` test cases (raises on miss, returns struct on hit)
- [ ] 1.2 Implement `Catalog.get_series!(id)` in `catalog.ex`
- [ ] 1.3 Add `Catalog.get_volume_by!(series_id, vol_number)` test cases
- [ ] 1.4 Implement `Catalog.get_volume_by!(series_id, vol_number)` in `catalog.ex`

## 2. LiveView — replace direct Repo calls

- [ ] 2.1 Replace `Repo.get!(Series, series_id)` in `PdfImportLive` with `Catalog.get_series!(series_id)`
- [ ] 2.2 Replace `Repo.get_by(Volume, ...)` in `PdfImportLive` with `Catalog.get_volume_by!(series.id, vol_number)`
- [ ] 2.3 Remove `alias RpdReader.Repo` from `PdfImportLive`
- [ ] 2.4 Replace `Repo.get!(Series, ...)` in `SeriesManagementLive` with `Catalog.get_series!(...)`
- [ ] 2.5 Remove `alias RpdReader.Repo` from `SeriesManagementLive`

## 3. Verification

- [ ] 3.1 Run `mix precommit` and confirm all tests pass with no Repo references in either LiveView
