## Why

Two helpers are copy-pasted across multiple LiveView modules: `log_viewer/1` exists in both `PdfImportLive` and `ScrapperLive`, and `format_datetime/1` exists in both `InviteCodesLive` and `JobsLive`. Duplication makes future changes error-prone and violates the single-source-of-truth principle.

## What Changes

- Create `RpdReaderWeb.AdminComponents` — a shared module for admin UI helpers
- Move a unified `log_viewer/1` function component into `AdminComponents`; it accepts generic `log`, `status`, and `id` attrs so both call-sites can use it
- Move `format_datetime/1` into `AdminComponents` (or a sibling `RpdReaderWeb.Formatting` helper); the `JobsLive` version is the superset (handles `NaiveDateTime`) so it becomes canonical
- Update `PdfImportLive` and `ScrapperLive` to call the shared `log_viewer/1`
- Update `InviteCodesLive` and `JobsLive` to call the shared `format_datetime/1`
- Remove the four duplicated private definitions

## Capabilities

### New Capabilities

- `admin-components`: Shared module providing `log_viewer/1` function component and `format_datetime/1` helper for use across admin LiveViews

### Modified Capabilities

<!-- None — no spec-level behavior changes, only consolidation of existing behavior -->

## Impact

- New file: `lib/rpd_reader_web/components/admin_components.ex`
- Modified: `pdf_import_live.ex`, `scrapper_live.ex`, `invite_codes_live.ex`, `jobs_live.ex`
- No user-visible behavior changes
