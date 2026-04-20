## 1. Operations Panel Component

- [x] 1.1 Use `/frontend-design:frontend-design` to design the 3-dimension operations panel (Artifact × Operation × Scope)
- [x] 1.2 Implement radio group for Artifact: Chapter list / Series meta / Cover / Chapters
- [x] 1.3 Implement radio group for Operation: Fetch / Parse / Full
- [x] 1.4 Implement radio group for Scope: All / Missing / Range
- [x] 1.5 Disable Parse radio for Cover artifact (no parse step)
- [x] 1.6 Disable Parse radio when selected artifact has no raw results in DB
- [x] 1.7 Adapt "Missing" scope label based on operation (Fetch → "without raw data"; Parse → "not in catalog")

## 2. Range Input with Live Validation

- [x] 2.1 Show range text input only when Scope = Range is selected
- [x] 2.2 On blur, call `ChapterRange.parse/2` with `max: series.last_chapter`
- [x] 2.3 Show "N chapters" feedback for valid input
- [x] 2.4 Show error message for invalid input
- [x] 2.5 Set `range_error` assign; disable Run button when `range_error` is non-nil

## 3. Source URL Selector

- [x] 3.1 Show `<select>` for source URL when operation is Fetch or Full
- [x] 3.2 Hide source URL selector when operation is Parse
- [x] 3.3 Populate selector with series' saved source URLs

## 4. Event Handler and Dispatch

- [x] 4.1 Handle `"run_operation"` event in `SeriesAdminShowLive`
- [x] 4.2 Build `OperationDispatcher` Oban job args from form assigns
- [x] 4.3 Insert job via `Oban.insert/1`
- [x] 4.4 Add inserted job to `active_jobs` list for the series-scoped log viewer
- [x] 4.5 Show flash confirmation after successful dispatch

## 5. Tests

- [x] 5.1 Test panel renders all radio groups
- [x] 5.2 Test Parse disabled for Cover artifact
- [x] 5.3 Test range input appears only for Scope = Range
- [x] 5.4 Test valid range shows chapter count and enables Run
- [x] 5.5 Test invalid range shows error and disables Run
- [x] 5.6 Test source URL selector visible for Fetch, hidden for Parse
- [x] 5.7 Test form submission inserts OperationDispatcher job
- [x] 5.8 Test submitted job appears in log viewer selector
