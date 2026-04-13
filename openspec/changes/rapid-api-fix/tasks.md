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

## 6. Integration smoke test

- [ ] 6.1 Deploy to prod; trigger a scrape of `https://t87p34ahr7i09lm.live/series/2000-years-of-magic-history-in-my-head`; verify: jobs page shows the pipeline jobs; log lines appear exactly once; cover is fetched successfully; chapter store jobs are created for all `free_at <= now` chapters
- [ ] 6.2 Verify re-scraping the same series skips already-stored chapters (idempotency)
- [ ] 6.3 Run `mix precommit`; commit `tasks.md`
