## Context

Four LiveView files each define private helpers that are duplicated across the admin layer:

- `log_viewer/1` in `PdfImportLive` uses assigns `@pdf_log` / `@pdf_status`; it renders a styled log div with success/error banners below it.
- `log_viewer/1` in `ScrapperLive` uses `@scrape_log` / `@scrape_status`; it conditionally renders with a `phx-hook=".ScrollBottom"` for auto-scroll and an inline colocated hook script.
- `format_datetime/1` in `InviteCodesLive` formats `DateTime` as `%Y-%m-%d` (date-only).
- `format_datetime/1` in `JobsLive` formats `DateTime | NaiveDateTime` as `%Y-%m-%d %H:%M:%S` (full timestamp).

These must be consolidated without changing any visible output.

## Goals / Non-Goals

**Goals:**
- Single definition for each helper — no more copy-paste drift
- No visible behavior changes for any existing UI

**Non-Goals:**
- Redesigning the log viewer UI
- Changing date/time formatting for existing views
- Consolidating non-duplicated helpers

## Decisions

**New module: `RpdReaderWeb.AdminComponents`**
Extending `CoreComponents` would mix admin-specific concerns into a general shared module. A dedicated `AdminComponents` module scopes these helpers to admin LiveViews. Each admin LiveView gains `use RpdReaderWeb, :admin_components` or a direct `import`.

**`log_viewer/1` uses generic attrs (`log`, `status`, `id`)**
The two existing implementations differ only in assign names and a scroll hook. Using generic attrs (`log`, `status`, `id`) lets both call-sites adapt trivially. The scroll hook from `ScrapperLive` is included in the shared component — it is benign for `PdfImportLive`. The success/error banners from `PdfImportLive` are NOT part of the shared component; they are specific to PDF import and stay in `PdfImportLive`.

**`format_date/1` and `format_datetime/1` are two separate functions**
`InviteCodesLive` uses date-only format (`%Y-%m-%d`); `JobsLive` uses full timestamp. Merging them into one function would require changing the invite codes display — a visible behavior change out of scope. Two distinct functions (`format_date/1` and `format_datetime/1`) preserve each call-site's behavior exactly.

**Module placement: `lib/rpd_reader_web/components/admin_components.ex`**
Follows the existing `components/` directory where `core_components.ex` lives.

## Risks / Trade-offs

[Call-site updates] Four files need updating. Each change is mechanical (rename attr, adjust import). → Mitigated by running `mix precommit` after each file to catch any mismatches early.

[Scroll hook difference] `ScrapperLive`'s log viewer uses a colocated hook; `PdfImportLive`'s does not. Including the hook in the shared component adds it to `PdfImportLive` — functionally harmless but slightly changes the generated HTML. → Acceptable: auto-scroll on a log viewer is universally useful.
