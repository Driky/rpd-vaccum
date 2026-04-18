## 1. Bug fix — coordinator chain propagation

- [x] 1.1 In `FetchChapterContent.perform/1`: pass `coordinator_job_id` in `ParseChapterContent.new/1` args and call `WorkerHelper.record_lineage/2` after enqueue
- [x] 1.2 In `ParseChapterContent.perform/1`: read `coordinator_job_id` from args; pass it in `StoreChapterContent.new/1` args and call `WorkerHelper.record_lineage/2` after enqueue
- [x] 1.3 Write tests: verify `ParseChapterContent` job args include `coordinator_job_id`, verify `StoreChapterContent` job args include `coordinator_job_id`, verify lineage rows exist at both handoffs

## 2. Level threading — data layer

- [ ] 2.1 Update `JobQueries.load_job_logs/1`: change SQL to `SELECT level, message` and return `[%{level: String.t(), message: String.t()}]`
- [ ] 2.2 Update `JobQueries.load_logs/1` (used by `JobsLive`): same change — select and return level+message maps
- [ ] 2.3 Write tests for updated query return shapes

## 3. Level threading — LiveView layer

- [ ] 3.1 Update `ScrapperLive`: change `scrape_log` assign to `[map()]`; update `handle_info {:scrape_log, …}` to store `%{level: l, message: m}`; update `append_log/2` accordingly
- [ ] 3.2 Update `JobsLive`: change `job_logs` assign to `[map()]`; update `handle_info {:scrape_log, …}` similarly
- [ ] 3.3 Update `AdminComponents.log_viewer/1`: change `log` attr type to list of maps; render `›` prefix + colour per entry; update `JobsLive.job_detail/1` to pass maps

## 4. Logging — series meta chain

- [ ] 4.1 `ParseSeriesMeta`: add `WorkerHelper.log(job_id, "success", "[Series meta] Parsed — \"#{title}\"", coordinator_job_id)`
- [ ] 4.2 `StoreSeriesMeta`: add `WorkerHelper.log(job_id, "success", "[Series meta] Stored to catalog", coordinator_job_id)` before broadcast
- [ ] 4.3 Update `FetchSeriesMeta` log messages to `[Series meta]` format
- [ ] 4.4 Write tests for new log entries in ParseSeriesMeta and StoreSeriesMeta

## 5. Logging — cover chain

- [ ] 5.1 Update `FetchCover`: change log messages to `[Cover]` format; include size in KB in "stored" message (`div(byte_size(bytes), 1024)` KB)
- [ ] 5.2 `StoreCover`: add `WorkerHelper.log(job_id, "success", "[Cover] Written to #{cover_path}", coordinator_job_id)` before broadcast
- [ ] 5.3 Write tests for new log entries

## 6. Logging — chapter list chain

- [ ] 6.1 Update `FetchChapterList`: change log messages to `[Chapter list]` format
- [ ] 6.2 `ParseChapterList`: add `WorkerHelper.log(job_id, "success", "[Chapter list] Parsed #{length(chapter_list)} chapters", coordinator_job_id)` after parsing
- [ ] 6.3 Write tests for new log entries

## 7. Logging — chapter spawn + inline store

- [ ] 7.1 `SpawnChapterFetch.perform/1`: add summary log `"[Chapters] #{length(missing)} new, #{length(existing_numbers)} already exist — spawning #{length(missing)} jobs"` at `info` level
- [ ] 7.2 `store_chapter_inline/5`: pass `coordinator_job_id` as a parameter (add to function signature); add log `"[Chapter #{chapter_number}] Stored inline (#{word_count} words)"` at `success` level after raw+parsed inserts; compute `word_count` from `chapter["content"]`
- [ ] 7.3 Update `SpawnChapterFetch.perform/1` call to `store_chapter_inline` to pass `coordinator_job_id`
- [ ] 7.4 Write tests for summary log and per-chapter inline log

## 8. Logging — chapter fetch/parse/store chain

- [x] 8.1 Update `FetchChapterContent`: change log messages to `[Chapter #{chapter_number}]` format
- [x] 8.2 `ParseChapterContent`: add `WorkerHelper.log(job_id, "success", "[Chapter #{chapter_number}] Parsed (#{word_count} words)", coordinator_job_id)` after parse; compute word_count from content
- [x] 8.3 `StoreChapterContent`: add `WorkerHelper.log(job_id, "success", "[Chapter #{chapter_number}] Saved to catalog", coordinator_job_id)` before broadcast
- [x] 8.4 Write tests for new log entries in ParseChapterContent and StoreChapterContent

## 9. Full integration check

- [ ] 9.1 Run `mix precommit` (compile + format + credo + test) and fix any failures
- [ ] 9.2 Manual smoke test: scrape a RAPID series, verify log viewer shows coloured entries with `›` markers and all pipeline steps
- [ ] 9.3 Manual smoke test: scrape a Madara series, verify UI stays `:running` until StoreChapterContent jobs complete (not just FetchChapterContent)
