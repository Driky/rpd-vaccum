## 0. Branch + Spike

- [x] 0.1 Create feature branch `feat/elixir-scrapper` from `main`
- [x] 0.2 Spike: write a one-off iex script that fetches a `webnoveltranslations.com` series page using `Req.get/2` with a Chrome User-Agent header; confirm HTML is returned (not a Cloudflare block/CAPTCHA page)
- [x] 0.3 Update design.md D6 with spike outcome (direct Req works / must route Madara through FlareSolverr)

## 1. Remove Python scrapper

- [x] 1.1 Delete the `scrapper/` directory entirely
- [x] 1.2 Remove the Python runtime layer from `Dockerfile` (python3, pip, beautifulsoup4, curl_cffi, click, rich, pymupdf, scrapper COPY, and the `/usr/local/bin/scrapper` wrapper); remove the `data/` volume reference (SQLite)
- [x] 1.3 Remove the `python` job (ruff check) from `.github/workflows/ci.yml`
- [x] 1.4 Verify no Elixir code references the `scrapper` binary or Port-based scraping; run `mix compile` to confirm

## 2. Postgres + Oban setup

- [x] 2.1 Add `{:postgrex, ">= 0.0.0"}` and `{:oban, "~> 2.18"}` to `reader/mix.exs`; remove `{:ecto_sqlite3, ...}`; run `mix deps.get`
- [x] 2.2 Update `config/dev.exs` and `config/test.exs` to use Postgres (hostname, database, pool settings); remove SQLite adapter config
- [x] 2.3 Update `config/runtime.exs`: replace `DATABASE_PATH` / `Ecto.Adapters.SQLite3` with `DATABASE_URL` / `Ecto.Adapters.Postgres`; raise clearly if `DATABASE_URL` is unset in prod
- [x] 2.4 Add Oban config to `config/config.exs`: queues `rapid_fetch: 2`, `madara_fetch: 3`, `discovery: 1`, `parse: 20`, `store: 10`; plugins `Oban.Plugins.Pruner` and `Oban.Plugins.Cron`
- [x] 2.5 Add `{Oban, oban_config()}` to `RpdReader.Application` supervision tree
- [x] 2.6 Add `services: postgres` block to `.github/workflows/ci.yml` (image `postgres:16`, env vars, healthcheck); set `DATABASE_URL` env for test steps
- [x] 2.7 Run `mix ecto.create && mix ecto.migrate` locally; run `mix precommit`; commit

## 3. DB migrations — scrapper tables

- [x] 3.1 Write and run migration: `scrape_raw_results` (id bigserial, oban_job_id bigint nullable, artifact_type text, series_id FK cascade, chapter_number int nullable, adapter_module text, url text, raw_data text, fetched_at timestamptz); unique index on `(series_id, chapter_number)` filtered to `artifact_type = 'chapter_content'`
- [x] 3.2 Write and run migration: `scrape_parsed_results` (id bigserial, oban_job_id bigint nullable, raw_result_id FK cascade, parsed_data jsonb, parsed_at timestamptz)
- [x] 3.3 Write and run migration: `scrape_job_logs` (id bigserial, oban_job_id bigint not null, level text, message text, logged_at timestamptz); index on `oban_job_id`
- [x] 3.4 Write and run migration: `scrape_job_lineage` (parent_job_id bigint, child_job_id bigint, inserted_at timestamptz, PK (parent_job_id, child_job_id))
- [x] 3.5 Write and run migration: `genres` (id bigserial, name text unique not null, slug text unique not null, timestamps); `series_genres` (series_id FK cascade, genre_id FK cascade, PK (series_id, genre_id))
- [x] 3.6 Write and run migration: `series_pipeline_overrides` (id bigserial, adapter_module text not null, series_id FK nullable cascade, fetch_backend text, parse_module text, opts jsonb, timestamps); unique index on `(adapter_module, series_id)`
- [x] 3.7 Run `mix precommit`; commit

## 4. SiteAdapter behaviour, HttpClient, AdapterRegistry, PipelineConfig

- [x] 4.1 Write tests for `HttpClient.get(:direct, url)`: assert Req called with Chrome User-Agent; assert `{:ok, body}` on 200; assert `{:error, _}` on failure
- [x] 4.2 Write tests for `HttpClient.get(:flaresolverr, url)`: assert POST to `FLARESOLVERR_URL <> "/v1"`; assert `solution.response` extracted from JSON; assert error on missing `solution`; assert clear error when `FLARESOLVERR_URL` env unset
- [x] 4.3 Implement `RpdReader.Scrapper.HttpClient` to make tests green; commit tests then code
- [x] 4.4 Define `RpdReader.Scrapper.SiteAdapter` behaviour with all required and optional callbacks
- [x] 4.5 Write tests for `AdapterRegistry.for_url/1`: RAPID domain → Rapid module; `webnoveltranslations.com` → Madara module; unknown domain → Rapid module
- [x] 4.6 Implement `RpdReader.Scrapper.AdapterRegistry` with domain-map configurable via application config; commit tests then code
- [x] 4.7 Write tests for `PipelineConfig.resolve/2`: series+site row wins; site-default used when no series override; adapter defaults as fallback; fields resolved independently (nil at one level falls through)
- [x] 4.8 Implement `RpdReader.Scrapper.PipelineConfig.resolve/2`; commit tests then code
- [x] 4.9 Run `mix precommit`; commit

## 5. RAPID adapter

- [x] 5.1 Write tests for `Adapters.Rapid.parse_series_meta/1` from HTML fixture: title, synopsis, cover_url extracted from OG meta tags; missing cover returns `nil`
- [x] 5.2 Implement `Adapters.Rapid.parse_series_meta/1`; commit tests then code
- [x] 5.3 Write tests for `Adapters.Rapid.parse_chapter_list/1` from JSON fixture: sorted list of `%{chapter_number, title, url, access_type: "FREE"}`; premium chapters filtered out
- [x] 5.4 Implement `Adapters.Rapid.parse_chapter_list/1`; commit tests then code
- [x] 5.5 Write tests for `Adapters.Rapid.parse_chapter_content/1` from HTML fixture: paragraphs joined by `\n\n`; `<em>` → `*text*`; `<strong>` → `**text**`; empty paragraphs omitted
- [x] 5.6 Implement `Adapters.Rapid.parse_chapter_content/1`; commit tests then code
- [x] 5.7 Implement `Adapters.Rapid` fetch callbacks (`fetch_series_meta`, `fetch_chapter_list`, `fetch_chapter_content`, `fetch_cover`) using `HttpClient.get(:flaresolverr, url)`; `fetch_queue/0` returns `:rapid_fetch`
- [x] 5.8 Run `mix precommit`; commit

## 6. Madara adapter

- [x] 6.1 Write tests for `Adapters.Madara.parse_series_meta/1` from HTML fixture: title from `.post-title h1`; synopsis; cover_url from `.summary_image img`; missing cover returns `nil`; genres from `.genres-content a` elements
- [x] 6.2 Implement `Adapters.Madara.parse_series_meta/1`; commit tests then code
- [x] 6.3 Write tests for `Adapters.Madara.parse_chapter_list/1`: bare `/chapter-N/`; slug `/chapter-N-title/`; version-suffix `/chapter-Nv2/` number extraction; paginated response fetches subsequent pages; result sorted ascending
- [x] 6.4 Implement `Adapters.Madara.parse_chapter_list/1`; commit tests then code
- [x] 6.5 Write tests for `Adapters.Madara.parse_chapter_content/1`: paragraphs joined; `<em>` / `<strong>` converted; `<CharacterName>` → `&lt;CharacterName&gt;`; empty paragraphs omitted
- [x] 6.6 Implement `Adapters.Madara.parse_chapter_content/1`; commit tests then code
- [x] 6.7 Implement `Adapters.Madara` fetch callbacks using backend from spike result (`:direct` or `:flaresolverr`); `fetch_chapter_list` POSTs to `{series_url}ajax/chapters/?t=1`; `fetch_queue/0` returns `:madara_fetch`
- [x] 6.8 Run `mix precommit`; commit

## 7. Oban workers — series metadata pipeline

- [x] 7.1 Write tests for `Workers.FetchSeriesMeta`: inserts `scrape_raw_results` row; writes to `scrape_job_logs`; broadcasts PubSub log event; enqueues `ParseSeriesMeta` on success
- [x] 7.2 Implement `Workers.FetchSeriesMeta`; commit tests then code
- [x] 7.3 Write tests for `Workers.ParseSeriesMeta`: reads raw row; calls adapter's `parse_series_meta`; inserts `scrape_parsed_results` row; enqueues `StoreSeriesMeta`
- [x] 7.4 Implement `Workers.ParseSeriesMeta`; commit tests then code
- [x] 7.5 Write tests for `Workers.StoreSeriesMeta`: calls `Catalog.upsert_series/1`; upserts genres; reconciles `series_genres` (adds new, removes stale); does not delete genre rows used by other series
- [x] 7.6 Implement `Workers.StoreSeriesMeta`; commit tests then code
- [x] 7.7 Run `mix precommit`; commit

## 8. Oban workers — chapter list pipeline

- [x] 8.1 Write tests for `Workers.FetchChapterList`: inserts raw row for `artifact_type = 'chapter_list'`; enqueues `ParseChapterList`
- [x] 8.2 Implement `Workers.FetchChapterList`; commit tests then code
- [x] 8.3 Write tests for `Workers.ParseChapterList`: reads raw row; calls `parse_chapter_list`; inserts parsed row; enqueues `SpawnChapterFetch`
- [x] 8.4 Implement `Workers.ParseChapterList`; commit tests then code
- [x] 8.5 Write tests for `Workers.SpawnChapterFetch`: enqueues `FetchChapterContent` for chapters without `scrape_raw_results`; skips chapters that already have raw data; records lineage
- [x] 8.6 Implement `Workers.SpawnChapterFetch`; commit tests then code
- [x] 8.7 Run `mix precommit`; commit

## 9. Oban workers — chapter content pipeline

- [x] 9.1 Write tests for `Workers.FetchChapterContent`: inserts raw row; enqueues `ParseChapterContent`; configured with `max_attempts: 5`
- [x] 9.2 Implement `Workers.FetchChapterContent`; commit tests then code
- [x] 9.3 Write tests for `Workers.ParseChapterContent`: reads raw row; calls `parse_chapter_content`; inserts parsed row; enqueues `StoreChapterContent`; configured with `max_attempts: 1`
- [x] 9.4 Implement `Workers.ParseChapterContent`; commit tests then code
- [x] 9.5 Write tests for `Workers.StoreChapterContent`: calls `Catalog.upsert_scraped_chapter/2`; configured with `max_attempts: 1`
- [x] 9.6 Implement `Workers.StoreChapterContent`; commit tests then code
- [x] 9.7 Run `mix precommit`; commit

## 10. Oban workers — cover pipeline + coordinator + log retention

- [x] 10.1 Write tests for `Workers.FetchCover`: downloads cover bytes; inserts raw row with `artifact_type = 'cover'`; enqueues `StoreCover`
- [x] 10.2 Implement `Workers.FetchCover`; commit tests then code
- [x] 10.3 Write tests for `Workers.StoreCover`: writes cover file to chapters dir; calls `Catalog.upsert_series/1` with `cover_filename`
- [x] 10.4 Implement `Workers.StoreCover`; commit tests then code
- [x] 10.5 Write tests for `Workers.ScrapeSeriesPage` coordinator: enqueues `FetchSeriesMeta`, `FetchCover`, `FetchChapterList` in the correct queues; inserts three lineage rows; transitions to completed immediately (does not wait for children)
- [x] 10.6 Implement `Workers.ScrapeSeriesPage`; commit tests then code
- [x] 10.7 Implement `Workers.LogRetention` Oban periodic worker (via `Oban.Plugins.Cron`): deletes `scrape_job_logs` rows older than 7 days for `completed` Oban jobs; leaves `discarded` job logs untouched
- [x] 10.8 Run `mix precommit`; commit

## 11. ScrapperLive — Port removal and job dispatch

- [x] 11.1 Write tests: scrape form submit inserts a `ScrapeSeriesPage` Oban job; no `Port.open` is called
- [x] 11.2 Remove all Port-based code from `ScrapperLive`: `Port.open`, JSONL parsing, `handle_info({port, {:data, ...}})`, `handle_info({port, {:exit_status, ...}})`, `scrapper_executable/0`
- [x] 11.3 Implement job dispatch in `ScrapperLive`: on submit, insert `ScrapeSeriesPage` job; store coordinator job id; subscribe to `"scrape:job:#{id}"` PubSub topic; commit tests then code
- [x] 11.4 Write tests for PubSub handling: `{:scrape_log, _, %{message: m}}` appends to scrape_log; `{:job_state, _, :completed}` updates scrape_status
- [x] 11.5 Implement `handle_info` clauses for PubSub log and state events; commit tests then code
- [x] 11.6 Write tests for mount rehydration: when URL params include an active job id, existing `scrape_job_logs` rows are loaded; PubSub subscription is established
- [x] 11.7 Implement log rehydration on mount; commit tests then code
- [x] 11.8 Write tests for raw data health: series card shows count of chapters without raw data; "Fetch missing raw" button enqueues `FetchChapterContent` only for missing chapters
- [x] 11.9 Implement raw data health count and "Fetch missing raw" button in series card template; commit tests then code
- [x] 11.10 Add active Oban job count to series cards (executing + available jobs for the series)
- [x] 11.11 Implement re-parse disabled state in series card controls: re-parse control disabled with tooltip when no raw data row exists
- [x] 11.12 Run `mix precommit`; commit

## 12. JobsLive — jobs management page

- [x] 12.1 Add `/jobs` route to `router.ex` (inside `require_authenticated_user` pipeline); add nav link
- [x] 12.2 Write tests for `JobsLive` mount: lists Oban jobs with worker type (short name), state badge, attempt count, inserted_at; sorted by inserted_at desc
- [x] 12.3 Implement `JobsLive` list view; commit tests then code
- [x] 12.4 Write tests for job detail view: existing `scrape_job_logs` rows loaded on mount; child jobs from `scrape_job_lineage` listed with state; Oban errors shown per attempt
- [x] 12.5 Implement `JobsLive` detail view; subscribe to `"scrape:job:#{id}"` on mount; commit tests then code
- [x] 12.6 Write tests for live log streaming in detail view: `{:scrape_log, ...}` PubSub event appends to log; `{:job_state, ...}` updates state badge
- [x] 12.7 Implement live log streaming and state update in detail view; commit tests then code
- [x] 12.8 Write tests for manual retry: "Retry" button visible only for `discarded` jobs; clicking it re-inserts the job with `attempt: 0`
- [x] 12.9 Implement manual retry; commit tests then code
- [x] 12.10 Run `mix precommit`; commit

## 13. Genre tags on series cards

- [x] 13.1 Write tests for `Catalog.list_series/0` including `genres` field: genres preloaded via `series_genres` join; empty list for series with no genres
- [x] 13.2 Update `Catalog.list_series/0` and `series_info` typespec to include `genres: [%{id, name, slug}]`; run `mix precommit`; commit tests then code
- [x] 13.3 Add genre tags to `ScrapperLive` series card template (shown when genres non-empty)
- [x] 13.4 Add genre tags to `SeriesLive` series list template
- [x] 13.5 Run `mix precommit`; commit

## 14. SQLite → Postgres migration script

- [x] 14.1 Create `priv/scripts/migrate_sqlite_to_postgres.exs`; read `SQLITE_PATH` env var; raise immediately if missing; open SQLite connection via `:ecto_sqlite3` (added as test-only dep for this script) or raw `:esqlite3`
- [x] 14.2 Implement idempotent upserts for: `series`, `chapters`, `series_sources`, `app_settings`
- [x] 14.3 Implement idempotent upserts for: `users`, `user_tokens`, `user_passkeys`
- [x] 14.4 Print row-count summary for each table (SQLite count vs Postgres count after migration)
- [x] 14.5 Test locally against a copy of production SQLite data; verify all counts match; fix any issues
- [x] 14.6 Run `mix precommit`; commit

## 16. Post-deploy bug fixes (found during prod smoke test)

- [x] 16.1 Write test: `fetch_missing_raw` event on a series whose chapters have no parsed chapter list shows an error flash (not "No chapters missing raw data") and enqueues no jobs
- [x] 16.2 Fix `find_missing_raw_chapters/1` to return `{:no_chapter_list, count}` when chapters are missing raws but no `scrape_parsed_results` chapter_list row exists; update event handler to show clear error
- [x] 16.3 Add targeted `priv/scripts/backfill_read_chapters.exs`; idempotent upsert on `(user_id, chapter_id)`; note: `exqlite` is `:dev`-only so run locally via SSH tunnel to prod Postgres
- [x] 16.4 Ran via SQL pipe: `cat backfill_read_chapters.sql | ssh ... docker exec -i postgres psql ...`; verified 168/168 rows in prod Postgres (Ecto tunnel approach hit pool exhaustion from running app)
- [x] 16.5 Run `mix precommit`; commit tasks.md

## 17. Scrapper log visibility (found during prod smoke test)

- [x] 17.1 Fix `Oban.Plugins.Pruner` max_age from default 60 s to 24 h so jobs are visible on the jobs page
- [x] 17.2 Update `WorkerHelper.log/3` to accept optional `coordinator_job_id`; when set and different from `job_id`, also broadcast on `"scrape:job:#{coordinator_job_id}"`; add tests
- [x] 17.3 Update `ScrapeSeriesPage` to pass `"coordinator_job_id" => job_id` to all direct children; add test
- [x] 17.4 Update each pipeline worker to read and forward `coordinator_job_id` through every `.new(%{...})` spawn call and every `WorkerHelper.log` call (FetchSeriesMeta, ParseSeriesMeta, FetchCover, FetchChapterList, ParseChapterList, SpawnChapterFetch, FetchChapterContent); add/update tests per worker
- [x] 17.5 Run `mix precommit`; commit

## 18. Post-deploy bug fixes round 2 (scrapper still not working)

- [x] 18.1 Add `{:castore, ">= 0.0.0"}` dep — `FetchCover` was crashing with "CA trust store not available" on direct HTTPS downloads
- [x] 18.2 Fix `ScrapperLive.handle_params` stuck "Scraping…" UI: query `oban_jobs` + `scrape_job_lineage` to check if coordinator/children are still active; set `:idle` (not `:running`) when job is gone or completed; add test
- [x] 18.3 Run `mix precommit`; commit

## 19. Scrapper log display and pipeline correctness (round 3)

Root causes found by prod smoke test (job_id=13, series 2000-years-of-magic-history-in-my-head):

**Display bugs (logs never appear in real-time or on reload):**

Bug A — `handle_info` silently drops all child worker logs.
File: `lib/rpd_reader_web/live/scrapper_live.ex`
The clause is:
```elixir
def handle_info(
  {:scrape_log, job_id, %{message: message}},
  %{assigns: %{coordinator_job_id: job_id}} = socket
)
```
Elixir's variable pinning means `job_id` in the second argument must equal `job_id` bound in the first. Child workers broadcast `{:scrape_log, child_job_id, ...}` on the coordinator's channel, but `child_job_id ≠ coordinator_job_id`, so every child log falls through to `handle_info(_msg, socket), do: {:noreply, socket}` and is silently dropped.
Fix: rename the first binding so there is no pin — `_job_id` or a separate variable — so the clause matches any `{:scrape_log, _, %{message: message}}` received on the subscribed channel.
Same issue exists in the `{:job_state, job_id, state}` clause — fix it the same way.

Bug B — `load_job_logs/1` always returns empty for coordinator-started jobs.
File: `lib/rpd_reader_web/live/scrapper_live.ex`
Current implementation queries `WHERE oban_job_id = ^coordinator_job_id`. `ScrapeSeriesPage` (the coordinator) never calls `WorkerHelper.log`, so this always returns `[]`. All actual logs belong to child/grandchild job IDs.
Fix: replace with a recursive CTE that walks `scrape_job_lineage` to collect all descendant job IDs, then fetches logs for all of them ordered by `logged_at`. Use `Repo.query/2` (raw SQL) since Ecto does not support `WITH RECURSIVE`:
```sql
WITH RECURSIVE all_jobs AS (
  SELECT $1::bigint AS job_id
  UNION ALL
  SELECT l.child_job_id
  FROM scrape_job_lineage l
  JOIN all_jobs a ON l.parent_job_id = a.job_id
)
SELECT message FROM scrape_job_logs
WHERE oban_job_id IN (SELECT job_id FROM all_jobs)
ORDER BY logged_at
```

**Pipeline correctness bugs:**

Bug C — `StoreSeriesMeta` crashes on nil title.
File: `lib/rpd_reader/scrapper/workers/store_series_meta.ex`
`parse_series_meta` extracts `og:title` via Floki; returns nil when the tag is absent. The worker passes `title: nil` to `Catalog.upsert_series/1`, which calls `Series.changeset` with `validate_required([:title])` → changeset error → `MatchError` crash.
Fix: in `StoreSeriesMeta.perform/1`, fall back to the series' existing title when the parsed title is nil or blank:
`effective_title = if title && title != "", do: title, else: series.title`
Pass `effective_title` to `upsert_series`.

Bug D — `Adapters.Rapid.parse_chapter_list/1` crashes on HTML input.
File: `lib/rpd_reader/scrapper/adapters/rapid.ex`
Current code: `def parse_chapter_list(json) do with {:ok, chapters} <- Jason.decode(json) do ... end end`
`fetch_chapter_list/1` fetches the series HTML page via FlareSolverr. The page contains a JSON island:
`<script type="application/json" id="chapters-list-data">{"allChaptersJson":"[...]",...}</script>`
However `allChaptersJson` is `"[]"` (empty string of JSON array) because the RAPID site populates chapters via client-side Supabase calls that FlareSolverr does not execute. When `parse_chapter_list` receives this HTML it calls `Jason.decode("<html...")` which returns `{:error, %Jason.DecodeError{}}` and the `with` propagates the error, crashing `ParseChapterList.perform` with `MatchError`.
Fix: update `parse_chapter_list/1` to detect HTML input (check if binary starts with `<`), then use Floki to find `script#chapters-list-data`, decode the outer JSON, extract the `"allChaptersJson"` field (itself a JSON-encoded string), decode it, and map through the existing filter/map pipeline. Return `{:ok, []}` when `allChaptersJson` is missing or empty — that is correct behaviour for a site that requires JS auth; a follow-up task will find the actual API endpoint. Floki is already a project dependency.

### Tasks

- [x] 19.1 Write test: sending `{:scrape_log, child_id, ...}` (child_id ≠ coordinator_id) to ScrapperLive after a scrape is started appends the message to the log panel; fix `handle_info({:scrape_log, ...})` and `handle_info({:job_state, ...})` in `lib/rpd_reader_web/live/scrapper_live.ex` to remove the implicit pin so any message received on the subscribed channel is accepted regardless of the embedded job_id. Test file: `test/rpd_reader_web/live/scrapper_live_test.exs`.
- [x] 19.2 Write test: navigating to `/scrapper?job_id=N` where N has a child job (insert a row into `scrape_job_lineage` linking N→child, and a `scrape_job_logs` row for the child) renders the child's log message; fix `load_job_logs/1` in `lib/rpd_reader_web/live/scrapper_live.ex` to use the recursive CTE described above via `Repo.query/2`. Test file: `test/rpd_reader_web/live/scrapper_live_test.exs`.
- [x] 19.3 Write test: `StoreSeriesMeta.perform` with `parsed_data: %{"title" => nil, "synopsis" => nil}` does NOT crash and the series retains its pre-existing title; fix `lib/rpd_reader/scrapper/workers/store_series_meta.ex` to fall back to `series.title` when parsed title is nil or blank. Test file: `test/rpd_reader/scrapper/workers/store_series_meta_test.exs`.
- [x] 19.4 Write test: `Adapters.Rapid.parse_chapter_list/1` called with a raw HTML string (containing `<script type="application/json" id="chapters-list-data">{"allChaptersJson":"[]",...}</script>`) returns `{:ok, []}` instead of crashing; fix `lib/rpd_reader/scrapper/adapters/rapid.ex` `parse_chapter_list/1` to detect HTML, extract the JSON island via Floki, decode `allChaptersJson`, and map through the existing filter/sort pipeline. Test file: `test/rpd_reader/scrapper/adapters/rapid_test.exs`.
- [x] 19.5 Run `mix precommit`; commit

## 15. Deploy infrastructure

- [x] 15.1 Write `deploy/docker-compose.yml`: `postgres` service (image `postgres:16-alpine`, `pgdata` named volume, no host port mapping, healthcheck via `pg_isready`); `app` service (GHCR image, `depends_on: {postgres: {condition: service_healthy}}`, `DATABASE_URL` from compose env)
- [x] 15.2 Update `deploy/rpd-vaccum.service`: replace `docker run`/`docker stop` with `docker compose up`/`docker compose down`; update migrate `ExecStartPre` to `docker compose run --rm app ...`; replace `docker pull` with `docker compose pull`; add compose file path `-f /home/rpd-deploy/rpd-vaccum/docker-compose.yml` to all compose invocations
- [x] 15.3 Update `deploy/HOWTO.md`: add `POSTGRES_PASSWORD` to env vars; replace `DATABASE_PATH` with `DATABASE_URL`; document `pgdata` named volume; update all ops commands to use compose; add Postgres backup (`pg_dump`) and restore section; add cutover steps for the SQLite → Postgres migration; remove all Python scrapper references
- [x] 15.4 Update `.github/workflows/cd.yml`: replace `docker stop`/`docker run` deploy step with `docker compose pull && docker compose up -d`; update migrate step to compose invocation
- [x] 15.5 Run `mix precommit`; commit
- [x] 15.6 Pre-merge smoke test on server: start Postgres container alone; run migration script against production SQLite copy; verify row counts match; start full compose stack; confirm reader loads and chapters are readable
