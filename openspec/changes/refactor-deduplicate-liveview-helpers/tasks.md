## 1. AdminComponents module

- [x] 1.1 Create `lib/rpd_reader_web/components/admin_components.ex` with `use RpdReaderWeb, :html`
- [x] 1.2 Add `format_datetime/1` tests (DateTime, NaiveDateTime, nil)
- [x] 1.3 Implement `format_datetime/1` (superset from JobsLive: handles DateTime + NaiveDateTime)
- [x] 1.4 Add `format_date/1` tests (DateTime, nil)
- [x] 1.5 Implement `format_date/1` (date-only format from InviteCodesLive)
- [x] 1.6 Add `log_viewer/1` component tests (running cursor shown, cursor absent when done, log lines rendered)
- [x] 1.7 Implement `log_viewer/1` component with generic `log`, `status`, `id` attrs and scroll hook

## 2. Update call-sites — log_viewer

- [x] 2.1 Add `import RpdReaderWeb.AdminComponents` (or alias) to `PdfImportLive`
- [x] 2.2 Replace private `log_viewer/1` in `PdfImportLive` with call to `AdminComponents.log_viewer/1`; update attr names (`pdf_log` → `log`, `pdf_status` → `status`)
- [x] 2.3 Add `import RpdReaderWeb.AdminComponents` to `ScrapperLive`
- [x] 2.4 Replace private `log_viewer/1` in `ScrapperLive` with call to `AdminComponents.log_viewer/1`; update attr names (`scrape_log` → `log`, `scrape_status` → `status`)

## 3. Update call-sites — format_datetime

- [x] 3.1 Add `import RpdReaderWeb.AdminComponents` to `JobsLive`
- [x] 3.2 Replace private `format_datetime/1` in `JobsLive` with call to `AdminComponents.format_datetime/1`
- [ ] 3.3 Add `import RpdReaderWeb.AdminComponents` to `InviteCodesLive`
- [ ] 3.4 Replace private `format_datetime/1` in `InviteCodesLive` with call to `AdminComponents.format_date/1`

## 4. Verification

- [ ] 4.1 Run `mix precommit` and confirm all tests pass with no duplicate helper definitions remaining
