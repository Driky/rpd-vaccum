## Why

`PdfImportLive` and `SeriesManagementLive` bypass the `Catalog` context and call `Repo.get!` / `Repo.get_by` directly. This couples LiveViews to Ecto internals, breaks the context boundary that `Catalog` is meant to enforce, and makes the data access layer harder to reason about or test in isolation.

## What Changes

- Add `Catalog.get_series!(id)` — raises if not found
- Add `Catalog.get_volume_by!(attrs)` — looks up a volume by series_id + vol_number, raises if not found
- Replace all direct `Repo` calls in `PdfImportLive` with the new `Catalog` functions
- Replace the direct `Repo` call in `SeriesManagementLive` with `Catalog.get_series!`
- Remove `alias RpdReader.Repo` from both LiveViews

## Capabilities

### New Capabilities

- `catalog-series-lookup`: `Catalog.get_series!(id)` — fetch a series by primary key, raise on miss
- `catalog-volume-lookup`: `Catalog.get_volume_by!(series_id, vol_number)` — fetch a volume by composite key, raise on miss

### Modified Capabilities

- `series-management`: LiveView mount no longer accesses Repo directly; series is loaded via `Catalog.get_series!`
- `pdf-import`: LiveView mount/event handlers no longer access Repo directly; series and volume are loaded via Catalog functions

## Impact

- `lib/rpd_reader/catalog.ex` — two new public functions
- `lib/rpd_reader_web/live/pdf_import_live.ex` — Repo alias removed, calls replaced
- `lib/rpd_reader_web/live/series_management_live.ex` — Repo alias removed, call replaced
- No database schema changes; no API surface changes visible to end users
