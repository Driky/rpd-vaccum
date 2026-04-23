## 1. Dispatcher — "full" routes (failing tests first)

- [ ] 1.1 Write failing tests: `chapter_list + full` routes as `fetch` (enqueues FetchChapterList)
- [ ] 1.2 Write failing tests: `series_meta + full` routes as `fetch` (enqueues FetchSeriesMeta)
- [ ] 1.3 Write failing tests: `chapters + full + all` routes as `fetch + all`
- [ ] 1.4 Write failing tests: `chapters + full + range` routes as `fetch + range`
- [ ] 1.5 Write failing tests: `chapters + full + missing` — fetch pass enqueues FetchChapterContent for chapters with no raw
- [ ] 1.6 Write failing tests: `chapters + full + missing` — parse pass enqueues ParseChapterContent for chapters with raw but no catalog entry
- [ ] 1.7 Write failing test: `chapters + full + missing` — no overlap between fetch and parse pass targets
- [ ] 1.8 Implement `route/5` clauses for `"full"` in `OperationDispatcher` — make all tests green

## 2. Dispatcher — progress logging (failing tests first)

- [ ] 2.1 Write failing tests: start log emitted before child enqueue for each artifact/operation combination
- [ ] 2.2 Write failing tests: summary log with count emitted after enqueuing children
- [ ] 2.3 Write failing test: summary log uses level `info` and "nothing to do" message when 0 children enqueued
- [ ] 2.4 Write failing test: `chapters + full + missing` emits four log entries (fetch start, fetch summary, parse start, parse summary)
- [ ] 2.5 Add `WorkerHelper.log/4` start and summary calls to all existing route clauses — make all tests green

## 3. Admin UI — cover + full disabled

- [ ] 3.1 Write failing test: `cover + full` radio button is disabled
- [ ] 3.2 Add `cover + full` to the disabled combinations in `parse_disabled?/2` (or equivalent helper) — make test green

## 4. Admin UI — log viewer always rendered

- [ ] 4.1 Write failing test: log viewer section present on page load with no active jobs
- [ ] 4.2 Write failing test: log viewer section shows empty-state message when `active_jobs` is empty
- [ ] 4.3 Write failing test: log viewer section auto-expands when a job is dispatched
- [ ] 4.4 Remove `<%= if @active_jobs != [] do %>` guard in `SeriesAdminShowLive`; render `job_log_viewer` unconditionally with collapsed default and empty-state message — make all tests green

## 5. Regression check

- [ ] 5.1 Run full test suite (`mix precommit`) and fix any regressions
