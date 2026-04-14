## 1. Display bugs (quick wins)

- [x] 1.1 Write test: `JobsLive` lists jobs when Oban has `RpdReader.Scrapper.Workers.*` workers; fix `@scrape_worker_prefix` in `lib/rpd_reader_web/live/jobs_live.ex` from `"Elixir.RpdReader.Scrapper.Workers."` to `"RpdReader.Scrapper.Workers."`; commit tests then code
- [x] 1.2 Write test: submitting scrape form and push_patching to `?job_id=N` results in each log broadcast appearing exactly once; fix `scrapper_live.ex` by removing `Phoenix.PubSub.subscribe` from `handle_event("scrape", ...)`, `handle_event("rescrape", ...)`, and `handle_event("scrape_with_new_url", ...)`; commit tests then code
- [x] 1.3 Run `mix precommit`; commit

## 2. Cover URL pipeline fix

- [x] 2.1 Write test: `ScrapeSeriesPage` enqueues exactly two child jobs (`FetchSeriesMeta` and `FetchChapterList`) — no `FetchCover`; update `lib/rpd_reader/scrapper/workers/scrape_series_page.ex` to remove the `FetchCover` enqueue; commit tests then code
- [x] 2.2 Write test: `StoreSeriesMeta.perform/1` with `parsed_data: %{"cover_url" => "https://..."}` enqueues a `FetchCover` job with that URL and records lineage; implement in `lib/rpd_reader/scrapper/workers/store_series_meta.ex`; commit tests then code
- [x] 2.3 Write test: `StoreSeriesMeta.perform/1` with `parsed_data: %{}` (no cover_url) does NOT enqueue `FetchCover`; commit tests then code
- [x] 2.4 Run `mix precommit`; commit

## 3. RAPID adapter rewrite — series metadata

- [x] 3.1 Write tests for `Adapters.Rapid.fetch_series_meta/1`: assert direct GET to `/api/db/rest/v1/series?slug=eq.{slug}&select=*`; assert slug extracted from last URL path segment; assert `{:ok, json_body}` on 200
- [x] 3.2 Implement `fetch_series_meta/1` in `lib/rpd_reader/scrapper/adapters/rapid.ex`; commit tests then code
- [x] 3.3 Write tests for `Adapters.Rapid.parse_series_meta/1` from PostgREST JSON fixture: title from `name`, synopsis, absolute cover_url constructed from base URL + relative path, series_uuid from `id`; empty array returns `{:error, :series_not_found}`
- [x] 3.4 Implement `parse_series_meta/1`; commit tests then code
- [x] 3.5 Run `mix precommit`; commit

## 4. RAPID adapter rewrite — chapter list

- [x] 4.1 Write tests for `Adapters.Rapid.fetch_chapter_list/1`: assert first call resolves UUID via `/api/db/rest/v1/series?slug=eq.{slug}&select=id`; assert second call fetches `/api/db/rest/v1/chapters?series_id=eq.{uuid}&order=chapter_number.asc&select=*`; both use `:direct` backend
- [x] 4.2 Implement `fetch_chapter_list/1`; commit tests then code
- [x] 4.3 Write tests for `Adapters.Rapid.parse_chapter_list/1` from PostgREST chapters JSON fixture: chapters with `free_at <= now` included; chapters with `free_at > now` excluded; `access_type: "PREMIUM"` + `free_at <= now` included; chapter URL constructed as `{base_url}/series/{series_slug}/{chapter_slug}`; `content` present in returned map; result sorted ascending by chapter_number
- [x] 4.4 Implement `parse_chapter_list/1`; commit tests then code
- [x] 4.5 Write tests for `Adapters.Rapid.fetch_cover/1`: assert direct GET to absolute URL; `{:ok, binary, "png"}` on success; `{:error, {:http_error, 403}}` on failure
- [x] 4.6 Ensure `fetch_cover/1` uses `:direct` backend (already correct — verify no changes needed or adjust); commit
- [x] 4.7 Run `mix precommit`; commit

## 5. Pipeline: SpawnChapterFetch direct-store path

- [x] 5.1 Write test: `SpawnChapterFetch.perform/1` with chapter maps containing `content` key enqueues `StoreChapterContent` (not `FetchChapterContent`) and inserts a `scrape_raw_results` row with `artifact_type = 'chapter_content'` and `raw_data = content`
- [x] 5.2 Write test: `SpawnChapterFetch.perform/1` with chapter maps without `content` key still enqueues `FetchChapterContent` as before
- [x] 5.3 Implement the `content`-present branch in `lib/rpd_reader/scrapper/workers/spawn_chapter_fetch.ex`; commit tests then code
- [x] 5.4 Run `mix precommit`; commit

## 6. HttpClient: FlareSolverr header forwarding + RAPID adapter fix

- [x] 6.1 Write test: `HttpClient.get(:flaresolverr, url, req_options: [headers: [{"apikey", "tok"}]])` includes `"headers": {"apikey": "tok"}` in the FlareSolverr JSON payload; commit
- [x] 6.2 Implement: in `HttpClient.get(:flaresolverr, ...)`, extract `opts[:req_options][:headers]` and merge into `payload` as `"headers"` map when the list is non-empty; commit tests then code
- [x] 6.3 Write tests: `Adapters.Rapid.fetch_series_meta/1` posts to FlareSolverr (not `:direct`) and the request payload includes `"headers": {"apikey": "anon_placeholder"}`; same for `fetch_chapter_list/1`; commit
- [x] 6.4 Change `fetch_series_meta/1` and `fetch_chapter_list/1` in `Adapters.Rapid` to use `:flaresolverr` backend; update tests that assert `:direct` calls; commit tests then code
- [x] 6.5 Run `mix precommit`; commit

## 7. PDF extractor: Pdftotext + Dockerfile

- [x] 7.1 Add `poppler-utils` to the Dockerfile runtime `apt-get install -y --no-install-recommends` line; commit
- [x] 7.2 Write test: `PdfExtractor.Pdftotext.extract/1` calls `System.cmd("pdftotext", [path, "-"])` and returns `{:ok, text}` on success; returns `{:error, reason}` on non-zero exit code; uses `Application.get_env(:rpd_reader, :__pdftotext_cmd_runner__)` hook for test mocking (same pattern as `Pymupdf`); commit
- [x] 7.3 Implement `lib/rpd_reader/pdf_extractor/pdftotext.ex`; commit tests then code
- [x] 7.4 Update `reader/config/config.exs`: `pdf_extractor: RpdReader.PdfExtractor.Pdftotext`; commit
- [x] 7.5 Run `mix precommit`; commit

## 8. Workers.ImportPdfChapter

- [x] 8.1 Write test: job with args `%{"series_id" => id, "global_number" => n, "pdf_path" => path}` (flat series, chapter does not yet exist) calls `PdfImporter.import/2`, calls `Catalog.create_chapter/3` with `source: "pdf"`, emits three log messages via `WorkerHelper`, broadcasts `:completed`, and deletes the temp file; commit
- [x] 8.2 Write test: job with `"volume_id"` + `"volume_number"` (volumed series) passes the correct volume to `Catalog.create_chapter/3`; commit
- [x] 8.3 Write test: when a chapter with the same `global_number` (or `volume_id`+`volume_number`) already exists, job calls `Catalog.update_chapter/2` instead of `create_chapter/3`; commit
- [x] 8.4 Write test: when `PdfImporter.import/2` returns `{:error, reason}`, job logs the error, broadcasts `:discarded`, deletes the temp file, and returns `{:error, reason}`; commit
- [x] 8.5 Implement `lib/rpd_reader/scrapper/workers/import_pdf_chapter.ex`; commit tests then code
- [x] 8.6 Register `:pdf_import` queue in Oban config (`reader/config/config.exs`); commit
- [x] 8.7 Run `mix precommit`; commit

## 9. SeriesManagementLive: async PDF import + inline log

- [x] 9.1 Write test: `handle_event("process_upload", %{"upload" => params}, socket)` copies the LiveView temp file to a stable path via `File.cp/2`, enqueues `ImportPdfChapter` with `series_id`, chapter number args derived from `params`, and `pdf_path`; subscribes to `"scrape:job:<id>"`; assigns `pdf_job_id`, `pdf_log: []`, `pdf_status: :running`; commit
- [x] 9.2 Write test: `handle_info({:scrape_log, _id, %{message: msg}}, socket)` appends `msg` to `pdf_log`; commit
- [x] 9.3 Write test: `handle_info({:job_state, _id, :completed}, socket)` sets `pdf_status: {:done, :ok}` and calls `Catalog.list_series()` to refresh `series`; commit
- [x] 9.4 Write test: `handle_info({:job_state, _id, :discarded}, socket)` sets `pdf_status: {:done, :error}`; commit
- [x] 9.5 Remove the sync `process_upload`/`confirm_chapter` path from `SeriesManagementLive`; implement the job-based path + `handle_info` callbacks; add `pdf_job_id`, `pdf_log`, `pdf_status` assigns; commit tests then code
- [x] 9.6 Update the upload modal render: when `pdf_status == nil` show the upload form; when `pdf_status != nil` show the log viewer (running cursor while `:running`; done banner + enabled Close button when `{:done, _}`); auto-close and refresh on `{:done, :ok}` after a short delay or on Close click; commit
- [x] 9.7 Run `mix precommit`; commit

## 11. PDF formatting — pdftohtml + TSV extraction

- [x] 11.1 Write test: `PdfExtractor.Pdftohtml.extract/1` calls `pdftohtml -noframes -stdout path` (via `Application.get_env(:rpd_reader, :__pdf_html_cmd_runner__)` hook) and `pdftotext -tsv path -` (via `Application.get_env(:rpd_reader, :__pdf_tsv_cmd_runner__)` hook); returns `{:ok, %{html: html, tsv: tsv}}` when both succeed; returns `{:error, reason}` if either command exits non-zero; commit
- [x] 11.2 Implement `lib/rpd_reader/pdf_extractor/pdftohtml.ex`; update `PdfExtractor` behaviour `@callback` to `{:ok, term()} | {:error, term()}`; update `PdfImporter` typespec to accept `term()` from the extractor; commit tests then code
- [x] 11.3 Write tests for `PdfProcessor.HtmlAware.process/1` with `%{html: html_string, tsv: tsv_string}` input: title extracted from first `<b>...</b>` text; `<b>` spans in body converted to `**...**`; `<i>` spans converted to `*...*`; consecutive TSV lines where `y_next_min − y_prev_min > line_height` (col 9 of TSV) insert `\n\n` (paragraph break); consecutive lines with gap ≤ line_height join with a space; `<hr/>` stripped; `<a name=N>` anchors stripped; `\f` chars stripped; `•` bullet characters preserved; word count computed on final content; `{:error, :blank_input}` for empty or missing HTML; commit
- [x] 11.4 Implement `lib/rpd_reader/pdf_processor/html_aware.ex`; commit tests then code
- [x] 11.5 Update `reader/config/config.exs`: switch `pdf_extractor` to `RpdReader.PdfExtractor.Pdftohtml` and `pdf_processor` to `RpdReader.PdfProcessor.HtmlAware`; commit
- [x] 11.6 Run `mix precommit`; commit

## 12. PDF formatting — HTML entity decoding + head block stripping

- [x] 12.1 Write failing tests for `PdfProcessor.HtmlAware.process/1` with pdftohtml-realistic input containing `<!DOCTYPE html>`, a `<head>` block with `<style>` CSS, and `&#160;` entities in both title and body: assert title has no `&#160;` literals (decoded to space); assert content contains no CSS fragments and no DOCTYPE text; assert `&#160;`-joined words are split correctly (matching TSV); commit
- [x] 12.2 Fix `preprocess_html/1` in `lib/rpd_reader/pdf_processor/html_aware.ex`: replace `&#160;` and `&nbsp;` with space first; then strip `<!DOCTYPE[^>]*>`; then strip `<head>.*?<\/head>` (full block including CSS); then strip remaining `<style>.*?<\/style>` as safety net. Remove the dead `<head>.*?<\/head>` step from `split_title_and_body/1`; commit tests then code
- [x] 12.3 Run `mix precommit`; commit

## 13. PDF formatting — TSV column fix + `<br/>` strip + full entity decode

- [x] 13.1 Update `tsv_word/7` test helper to produce 12-column rows (add `block_num = 0` between `par_num` and `line_num`); write failing tests: `parse_tsv/1` with 12-column float-coordinate TSV produces correct line groups; `preprocess_html/1` strips `<br/>` tags; `&#34;`-prefixed bold span receives `**` formatting when matched by corrected TSV; commit
- [x] 13.2 Fix `parse_tsv/1` in `lib/rpd_reader/pdf_processor/html_aware.ex`: add `_blk` to the 12-column pattern, use `Float.parse` for `top`/`height`, filter to level `"5"` rows only; fix `preprocess_html/1`: add `String.replace(~r/<br\s*\/?>/, "")` after CSS strip; add `String.replace(~r/&#(\d+);/, ...)` general numeric entity decode after the `&#160;` → space step; commit tests then code
- [x] 13.3 Run `mix precommit`; commit

## 14. PDF formatting — notification block structure (Bug F)

- [x] 14.1 Fix existing `"preserves • bullet characters"` test: update TSV to use realistic tight spacing (`height=29.25`, gap ≤ height between bullet lines, matching real pdftotext output); add assertion that both bullets appear on separate paragraphs (currently the test only asserts `content =~ "•"`); commit
- [x] 14.2 Write failing unit tests for Phase 1: notification block with tight TSV spacing (gap ≤ height) containing `<b>Header</b>` + `• item1` + `• item2` → `content` contains `"**Header**\n\n• item1"` and `"item1\n\n• item2"`; also assert `split_bullet_lines` correctly handles a leading `•` with no preceding space; commit
- [x] 14.3 Implement `split_bullet_lines/1` in `lib/rpd_reader/pdf_processor/html_aware.ex`: `String.replace(content, ~r/ ?• /, "\n\n• ")`; call from `do_process/2` after `build_content`, before `String.trim()`; commit tests then code
- [x] 14.4 Write failing unit tests for Phase 2: HTML with `<i>voice line?</i><br/><b>Header</b>` and tight TSV spacing (gap ≤ height) → `content` contains `"*voice line?*\n\n**Header**"`; also test that italic spans NOT ending in sentence-terminal punctuation are NOT split from following bold; commit
- [x] 14.5 Implement `split_italic_notification_headers/1` in `lib/rpd_reader/pdf_processor/html_aware.ex`: `String.replace(content, ~r/(\*[^*\n]+[?!.]\*)\s+(\*\*)/, "\\1\n\n\\2")`; call from `do_process/2` after `split_bullet_lines`; commit tests then code
- [x] 14.6 Write fixture-based integration test using `reader/test/fixtures/chapter_34_pdftohtml.html` and `reader/test/fixtures/chapter_34_pdftotext.tsv`: assert `{:ok, result}` where `result.title == "Chapter 34"`, `result.content` contains `"**Realm Matriarch**\n\n• [Adept]"`, `result.content` contains `"*Why aren't you listening to me?*\n\n**Realm Matriarch**"`, `result.content` does not contain `"&#"` (no undecoded entities), and `result.word_count` is in the range 2000–2300; commit
- [x] 14.7 Run `mix precommit`; commit

## 10. Integration smoke test

- [ ] 10.1 Deploy to prod; trigger a scrape of `https://t87p34ahr7i09lm.live/series/2000-years-of-magic-history-in-my-head`; verify: FlareSolverr resolves the 403; jobs page shows the pipeline jobs; log lines appear exactly once; cover is fetched successfully; chapter store jobs are created for all `free_at <= now` chapters
- [ ] 10.2 Verify re-scraping the same series skips already-stored chapters (idempotency)
- [x] 10.3 Upload a PDF chapter for a series on the series management page; verify: job enqueued; log viewer appears in the modal; chapter appears in the series list when the modal closes
- [x] 10.4 Run `mix precommit`; commit `tasks.md`

## 15. Validation bug fixes (Round 7)

- [x] 15.1 Write failing test: `ScrapeRawResult` changeset with `raw_data: <<0x89, "PNG">>` is valid AND `Repo.insert` succeeds (currently fails with Postgrex encoding error); add migration `alter_raw_data_to_bytea` (`ALTER TABLE scrape_raw_results ALTER COLUMN raw_data TYPE BYTEA USING raw_data::bytea`); update `ScrapeRawResult` schema field from `:string` to `:binary`; run `mix ecto.migrate` in dev; commit tests then code

- [x] 15.2 Write failing tests: after `FetchSeriesMeta.perform/1` completes, a lineage row exists with `parent_job_id = fetch_series_meta_job_id, child_job_id = parse_series_meta_job_id`; same assertions for `FetchChapterList` → `ParseChapterList`, `ParseSeriesMeta` → `StoreSeriesMeta`, `ParseChapterList` → `SpawnChapterFetch`; add `record_lineage/2` calls in each of the four workers after `Oban.insert`; commit tests then code

- [x] 15.3 Write failing tests: `extract_slug/1` with `"https://example.com/series/my-series/"` returns `"my-series"` (not `""`); `extract_slug/1` with `"https://example.com/series/my-series"` (no trailing slash) still returns `"my-series"`; fix `extract_slug/1` in `scrapper_live.ex` to add `|> Enum.reject(&(&1 == ""))` before `List.last()`; commit tests then code

- [x] 15.4 Write failing test: `ScrapeSeriesPage.perform/1` with `args: %{"series_url" => "https://example.com/series/my-series/", "slug_override" => ""}` does not raise and calls `Catalog.upsert_series` with a non-blank slug derived from the URL; fix `ScrapeSeriesPage.perform/1`: treat `slug_override` as absent when it is `nil` or `""`; add `WorkerHelper.log(job_id, "info", "Starting scrape for #{series_url}", nil)` as the first statement in `perform/1`; commit tests then code

- [x] 15.5 Write failing test: `WorkerHelper.broadcast_state(job_id, :completed, coordinator_job_id)` with `coordinator_job_id != job_id` broadcasts `{:job_state, job_id, :completed}` to both `"scrape:job:<job_id>"` and `"scrape:job:<coordinator_job_id>"`; extend `broadcast_state/3` to accept optional `coordinator_job_id` and dual-broadcast when provided and different (matching the `log/4` pattern); commit tests then code

- [x] 15.6 Write failing tests: `FetchSeriesMeta.perform/1` broadcasts `{:job_state, job_id, :completed}` to the coordinator's topic on success and `{:job_state, job_id, :discarded}` on fetch error; same for `FetchChapterList`, `ParseSeriesMeta`, `ParseChapterList`, `StoreSeriesMeta`, `SpawnChapterFetch`, `StoreChapterContent`, `FetchCover`, `StoreCover`; add `broadcast_state(job_id, :completed/:discarded, coordinator_job_id)` calls at the return site of each worker's `perform/1`; commit tests then code

- [x] 15.7 Write failing tests: `pipeline_active?(coordinator_job_id)` returns `true` when a grandchild job (not a direct child) is in `executing` state; returns `false` when all descendants (including grandchildren) are in terminal states; update `pipeline_active?/1` in `scrapper_live.ex` to use the recursive CTE (same as `load_job_logs/1`) instead of a single-level join; add `pipeline_final_state/1` that queries all descendant states and returns `:ok` (all completed), `:partial` (some discarded), or `:error` (coordinator discarded); commit tests then code

- [x] 15.8 Write failing tests: `ScrapperLive.handle_info({:job_state, child_id, :completed}, socket)` when `pipeline_active?` returns false assigns `scrape_status: {:done, :ok, _}`; when any descendant is discarded assigns `{:done, :partial, _}`; when coordinator itself is discarded assigns `{:done, :error, _}`; update `handle_info/2` to re-check `pipeline_active?` on every incoming state event and call `pipeline_final_state/1` to determine the three-state terminal value; update the render clause to display partial state with an amber banner and error state with a red banner; commit tests then code

- [x] 15.9 Run `mix precommit`; commit `tasks.md`

## 16. Madara adapter fixes (Round 8)

- [ ] 16.1 Write test: `HttpClient.post(:direct, url, body, opts)` sends a POST request with `body` and the Chrome User-Agent; returns `{:ok, body}` on 200; returns `{:error, {:http_error, 403}}` on non-200; accepts `req_options: [plug: ...]` for test mocking (same pattern as `get/3`); commit
- [ ] 16.2 Implement `HttpClient.post(:direct, url, body, opts \\ [])` in `lib/rpd_reader/scrapper/http_client.ex`; commit tests then code
- [ ] 16.3 Write test: `Adapters.Madara.fetch_chapter_list/1` sends exactly one POST to `{series_url}ajax/chapters/` (no pagination, no `?t=N`, not GET); returns `{:ok, html_body}` on 200; returns `{:error, reason}` on HTTP error; commit
- [ ] 16.4 Replace `fetch_all_pages/3` in `lib/rpd_reader/scrapper/adapters/madara.ex` with a single `HttpClient.post(:direct, ajax_url, "")` call; remove `fetch_all_pages/3`; commit tests then code
- [ ] 16.5 Write failing test: `Adapters.Madara.parse_series_meta/1` with `<img data-src="https://real.jpg" src="https://placeholder.jpg">` returns `cover_url == "https://real.jpg"` (prefers `data-src` over `src`); existing test with only `src` still passes (falls back to `src`); commit
- [ ] 16.6 Fix `parse_series_meta/1`: try `Floki.attribute("data-src")` first, fall back to `Floki.attribute("src")`; commit tests then code
- [ ] 16.7 Write test: `ScrapeSeriesPage.perform/1` with a Madara URL (`webnoveltranslations.com`) inserts `FetchSeriesMeta` and `FetchChapterList` jobs with `queue: :madara_fetch`; with a RAPID URL inserts both with `queue: :rapid_fetch`; commit
- [ ] 16.8 Update `ScrapeSeriesPage.perform/1`: pass `queue: adapter_module.fetch_queue()` as the second argument to `FetchSeriesMeta.new/2` and `FetchChapterList.new/2`; commit tests then code
- [ ] 16.9 Run `mix precommit`; commit `tasks.md`
