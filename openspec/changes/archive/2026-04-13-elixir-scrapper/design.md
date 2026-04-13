## Context

The Python scrapper runs as an `os.Port` subprocess inside `ScrapperLive`. It streams JSONL to
the LiveView, which writes chapters to SQLite. The entire session is held in a single LiveView
process: if the browser navigates away or the process crashes, the in-progress scrape is
unrecoverable. Scraping is strictly sequential — one series, one chapter at a time.

The reader currently uses SQLite via `ecto_sqlite3` (a C NIF). The `scrapper/` directory
contains a separate Python runtime with its own dependency tree (curl_cffi, BeautifulSoup4,
Click, Rich) that must be installed in the Docker image alongside Elixir.

This design replaces both the Python scrapper and the SQLite database. All scraping behaviour
moves into the Elixir application as Oban workers under the `RpdReader.Scrapper` context.

Constraints: personal project, single-server deployment, SQLite data must be preserved.

## Goals / Non-Goals

**Goals:**
- Retire the Python scrapper and its Docker layer entirely
- Persist every scraping step as an Oban job (crash-safe, observable, retriable)
- Store raw HTTP responses so any phase can be re-run without re-fetching
- Provide live log streaming to the UI that survives page reloads
- Migrate from SQLite to Postgres (prerequisite for Oban)
- Update the Docker deployment to run Postgres as a sidecar via Compose
- Add genre metadata (N:N) scraped alongside series metadata

**Non-Goals:**
- Whole-site discovery implemented for both adapters in this change (infrastructure is
  designed for it; implementation is opt-in per adapter and can be added later)
- Scheduled / automatic scraping (cron-triggered jobs)
- Multi-user or team scraping workflows
- Any change to the reader experience (chapter display, theming, auth)

## Decisions

### D1: Scrapper lives inside `reader/` — no separate Elixir app

All scraper modules go into `lib/rpd_reader/scrapper/`. They share `Repo`, `PubSub`,
the Phoenix application supervisor, and Oban with the rest of the reader.

**Alternative considered**: Umbrella app with a separate `scrapper` application.
**Rejected**: adds `mix.exs` split, inter-app dependency wiring, and release complexity
for no benefit in a personal single-server project. The scrapper has no reason to be
independently deployable.

### D2: Oban (free tier) for job persistence

Every scraping step is an Oban worker. Jobs survive application crashes because Oban
persists state in Postgres before executing. On restart, Oban re-queues any job that
was `executing` at crash time.

**Alternative considered**: Custom Ecto-based job queue.
**Rejected**: Oban provides battle-tested retry with exponential backoff, per-queue
concurrency limits, worker supervision, and a clean job lifecycle
(`available → executing → completed | retryable | discarded`). Re-implementing this
reliably is non-trivial.

**Free tier limitations**: No built-in unique-job deduplication (Pro feature). Handled
instead via a pre-insert guard: before enqueuing a `FetchChapterContent` job, check
whether a `scrape_raw_results` row already exists for `(series_id, chapter_number)`.
If so, skip enqueue. This keeps the queue clean without Oban Pro.

**Queue layout** — each domain gets its own fetch queue so concurrency is per-site:

```
:rapid_fetch    limit: 2    FlareSolverr-backed; Cloudflare-sensitive
:madara_fetch   limit: 3    direct Req; Chrome UA header
:discovery      limit: 1    whole-site series listing (opt-in per adapter)
:parse          limit: 20   CPU-only, no network — freely parallelizable
:store          limit: 10   DB writes, cover file I/O
```

New site adapters get a new named fetch queue. Parse and store queues are shared across
all adapters.

### D3: Three-phase pipeline per artifact (fetch → parse → store)

Each artifact type (chapter content, series metadata, chapter list, cover) follows the
same pattern: one fetch worker, one parse worker, one store worker. Each writes its
output before spawning the next job.

```
FetchChapterContent   → scrape_raw_results row  → spawns ParseChapterContent
ParseChapterContent   → scrape_parsed_results row → spawns StoreChapterContent
StoreChapterContent   → chapters row updated
```

**Why three phases instead of one combined worker**:
- Re-parse without re-fetching: fix a parser bug, create a batch of `ParseChapterContent`
  jobs pointing at existing raw rows. No HTTP, no rate limiting.
- Re-store without re-parsing: if chapter storage format changes, replay `StoreChapterContent`
  jobs from existing parsed rows.
- Parsers are pure functions testable with fixture HTML — no network mocking required.

**Alternative considered**: Single worker per artifact type (fetch + parse + store combined).
**Rejected**: couples network I/O with transformation with side effects; impossible to
replay individual phases.

### D4: `SiteAdapter` behaviour with split fetch and parse callbacks

```elixir
defmodule RpdReader.Scrapper.SiteAdapter do
  @doc "Return the Oban queue atom for fetch jobs on this adapter."
  @callback fetch_queue() :: atom()

  @doc "HTTP fetch: return raw bytes/string or error."
  @callback fetch_series_meta(url :: String.t()) :: {:ok, binary()} | {:error, term()}
  @callback fetch_chapter_list(series_url :: String.t()) :: {:ok, binary()} | {:error, term()}
  @callback fetch_chapter_content(chapter_url :: String.t()) :: {:ok, binary()} | {:error, term()}
  @callback fetch_cover(cover_url :: String.t()) :: {:ok, binary(), ext :: String.t()} | {:error, term()}

  @doc "Parse: transform raw bytes into structured data."
  @callback parse_series_meta(raw :: binary()) :: {:ok, map()} | {:error, term()}
  @callback parse_chapter_list(raw :: binary()) :: {:ok, [map()]} | {:error, term()}
  @callback parse_chapter_content(raw :: binary()) :: {:ok, String.t()} | {:error, term()}

  @doc "Optional: list all series on a site (whole-site discovery)."
  @callback list_site_series(site_url :: String.t()) ::
              {:ok, [{url :: String.t(), slug :: String.t()}]} | {:error, term()}
  @optional_callbacks [list_site_series: 1]
end
```

Fetch and parse are separate callbacks so they can be independently overridden via
pipeline config (D5).

**Alternative considered**: Single `scrape_chapter/1` callback returning formatted content.
**Rejected**: conflates HTTP with transformation; prevents phase replaying and per-series
parser overrides.

### D5: Per-(series, adapter_module) pipeline overrides in DB

```sql
series_pipeline_overrides
  id              bigserial primary key
  adapter_module  text not null          -- module atom as string, always required
  series_id       bigint references series(id) on delete cascade, nullable
  fetch_backend   text                   -- 'direct' | 'flaresolverr', nullable = use adapter default
  parse_module    text                   -- module atom as string, nullable = use adapter default
  opts            jsonb                  -- extra options passed to parse_module
  inserted_at     timestamptz not null
  updated_at      timestamptz not null

  unique (adapter_module, series_id)     -- one config per (site, series) pair
```

Resolution at job run time (most specific wins, each field resolved independently):

```
1. (adapter_module = Y, series_id = X)    → series+site override
2. (adapter_module = Y, series_id = null) → site-wide default
3. adapter module's built-in defaults
```

`fetch_backend` and `parse_module` each fall through to the next level if null.
A series can have a custom parser but inherit the site default fetch backend.

**Alternative considered**: Convention-based module resolution
(`Scrapper.Adapters.Madara.Override.world-after-the-fall`).
**Rejected**: naming breaks down when the same series slug exists on multiple sites with
different formatting. DB config handles the (series, site) key naturally and is editable
without a code deploy.

### D6: FlareSolverr mandatory for RAPID; Madara requires an early spike

RAPID is Cloudflare-protected with JS challenges. FlareSolverr was already used
(optionally via env var). In Elixir it becomes required: `Req` uses Erlang's TLS stack
whose fingerprint Cloudflare detects. FlareSolverr handles the JS challenge and returns
a `cf_clearance` cookie + matching user-agent.

For Madara (webnoveltranslations.com): the Python adapter used `curl_cffi` with Chrome
TLS impersonation. Elixir has no equivalent. The risk is that the site's bot detection
catches the Erlang TLS fingerprint even without a JS challenge.

**Spike result (2026-04-12)**: `Req.get/2` with a Chrome User-Agent header against
`https://webnoveltranslations.com/novel/the-reincarnated-assassin-is-a-genius-swordsman/`
returned HTTP 200 with 178 KB of HTML — no Cloudflare challenge, no CAPTCHA. **Direct
`Req` works for Madara.** The `:madara_fetch` queue uses `:direct` backend as planned.

The `HttpClient` module abstracts the two backends:

```elixir
defmodule RpdReader.Scrapper.HttpClient do
  def get(:direct, url, opts \\ []), do: Req.get(url, opts)
  def get(:flaresolverr, url, _opts) do
    # POST to FLARESOLVERR_URL, extract solution.response
  end
end
```

Adapters call `HttpClient.get(backend, url)` where `backend` comes from the resolved
pipeline config (D5).

### D7: PubSub for live log streaming; `scrape_job_logs` for persistence

When an Oban worker appends a log line, it:
1. Inserts a row into `scrape_job_logs {oban_job_id, message, level, logged_at}`.
2. Broadcasts `{:scrape_log, job_id, %{message, level, logged_at}}` on the
   `"scrape:job:#{job_id}"` PubSub topic.

`JobsLive` subscribes to `"scrape:job:#{id}"` when a user opens a job detail view.
On mount (or reconnect after reload), it loads existing logs from DB then subscribes —
no log line is missed because DB write precedes broadcast.

Job status changes (`executing`, `completed`, `discarded`) are also broadcast on
`"scrape:job:#{id}"` so the UI badge updates in real time without polling.

**Log retention**: a nightly Oban periodic job (`Oban.Plugins.Cron`) purges
`scrape_job_logs` rows older than 7 days for jobs with `state = 'completed'`. Rows for
`discarded` (permanently failed) jobs are kept indefinitely.

**Alternative considered**: JSONB `logs` column on `oban_jobs`.
**Rejected**: Oban's `meta` column has no built-in streaming mechanism; reading back a
large JSON array per page load is worse than a simple `WHERE oban_job_id = ?` query on
the log table.

### D8: Coordinator jobs spawn child jobs; no explicit dependency graph

Coordinator jobs (`ScrapeSeriesPage`) fan out to parallel child jobs and then complete
immediately. They do not wait for children:

```
ScrapeSeriesPage(series_url)
  → inserts FetchSeriesMeta, FetchCover, FetchChapterList jobs
  → marks itself completed

FetchChapterList → ParseChapterList → for each chapter: FetchChapterContent job
```

Parent–child relationship is tracked via `scrape_jobs_lineage {parent_job_id, child_job_id}`
for UI display (tree view in `JobsLive`). No job waits on a sibling; each phase chain is
independent.

**Alternative considered**: Saga/workflow orchestration with explicit dependency tracking.
**Rejected**: over-engineering for this use case. Each phase chain (fetch→parse→store) is
a natural linear sequence; parallelism across artifacts (meta, cover, chapter list) is
achieved by independent Oban queues, not orchestration.

### D9: Docker Compose for Postgres sidecar

A new `deploy/docker-compose.yml` runs two services on a shared internal network:

```yaml
services:
  postgres:
    image: postgres:16-alpine
    restart: unless-stopped
    environment:
      POSTGRES_DB: rpd_reader
      POSTGRES_USER: rpd_reader
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
    volumes:
      - pgdata:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U rpd_reader"]
      interval: 5s
      timeout: 3s
      retries: 10

  app:
    image: ghcr.io/driky/rpd-vaccum:latest
    restart: unless-stopped
    depends_on:
      postgres:
        condition: service_healthy
    env_file: .env
    environment:
      DATABASE_URL: "ecto://rpd_reader:${POSTGRES_PASSWORD}@postgres/rpd_reader"
    ports:
      - "${HOST_PORT:-4001}:4000"
    volumes:
      - /home/rpd-deploy/chapters:/app/chapters

volumes:
  pgdata:
```

**Postgres is not exposed to the host.** No `ports:` mapping is defined for the `postgres`
service — it is reachable only within the Compose-managed Docker network under the hostname
`postgres`. The app container connects to `ecto://rpd_reader:...@postgres/rpd_reader`
internally. Host port 5432 is never touched, so no conflict with any existing Postgres
instance on the server. Admin access to Postgres (e.g. for `psql` debugging) goes through
`docker compose exec postgres psql -U rpd_reader`, not via a host port.

The systemd unit switches from bare `docker run` to `docker compose up/down`:
```
ExecStart=docker compose -f /home/rpd-deploy/rpd-vaccum/docker-compose.yml up
ExecStop=docker compose -f /home/rpd-deploy/rpd-vaccum/docker-compose.yml down
```

The migrate step becomes:
```
ExecStartPre=docker compose run --rm app ./bin/rpd_reader eval "RpdReader.Release.migrate()"
```

**Alternative considered**: Managed Postgres (e.g. Supabase free tier).
**Rejected**: adds an external dependency for a self-hosted personal project; sidecar
Postgres is simpler and free.

**Alternative considered**: Postgres installed directly on the host.
**Rejected**: harder to version, update, and backup as a unit with the app.

### D10: Missing raw data — explicit disabled state, no silent auto-fetch

Chapters migrated from SQLite have content in the `chapters` table but no
`scrape_raw_results` row. The UI expresses this as a disabled state, not an error:

| State | Read | Re-fetch | Re-parse |
|---|---|---|---|
| Content + raw | ✓ | ✓ | ✓ |
| Content, no raw (migrated) | ✓ | ✓ | ✗ (tooltip: "Re-fetch required") |
| Raw only, no content | ✗ | ✓ | ✓ |
| Neither | ✗ | ✓ | ✗ |

Series cards show a "raw data health" count: `"44 chapters without raw data [Fetch missing]"`.
The button queues only `FetchChapterContent` jobs for chapters missing raw data — it does
not re-parse or overwrite existing content.

**Alternative considered**: Auto-queue a re-fetch when re-parse is requested without raw data.
**Rejected**: implicit side effect; user should explicitly choose to re-fetch. Explicit
behaviour over unexpected side effects.

## Risks / Trade-offs

**Madara TLS fingerprinting** → run the spike before writing the Madara fetch worker.
If `webnoveltranslations.com` blocks Erlang TLS, route Madara through FlareSolverr too
(adapter config change, not an architecture change).

**Oban job table growth** → `Oban.Plugins.Pruner` trims `oban_jobs` to keep only the
last N completed jobs. Configure with `max_age: 7 * 24 * 3600` for completed jobs,
indefinite for discarded. `scrape_raw_results` grows without bound (by design — raw data
kept forever). Monitor disk usage; add a manual bulk-delete UI later if needed.

**Compose restart semantics** → `depends_on: service_healthy` ensures the app doesn't start
until Postgres is ready. On host reboot, systemd starts the compose stack. If Postgres
takes >30s to start (e.g. recovery after crash), the app container will fail its healthcheck
and compose will restart it — correct behaviour, but may produce a short outage on reboot.
Mitigation: Postgres data corruption on a personal server is low-probability.

**One-shot migration script** → `migrate_sqlite_to_postgres.exs` copies data in a single
pass. It is not transactional across both DBs (SQLite and Postgres). If it fails midway,
re-run is safe: all Postgres upserts are idempotent (on-conflict do update). Worst case:
re-run the full script.

**scrape_raw_results binary storage** → chapter HTML is stored as `text` in Postgres.
A 500-chapter series at 30 KB/chapter = 15 MB of raw data. Tens of thousands of chapters
across dozens of series ≈ low hundreds of MB. Well within Postgres's comfort zone for
this workload.

**Oban queue starvation** → if many fetch jobs are queued simultaneously, parse and store
jobs may wait. Acceptable for a personal project with low concurrency. If this becomes an
issue, adjust queue `limit` values or introduce priority.

## Migration Plan

1. **Branch**: all work on `feat/elixir-scrapper`. Do not merge to `main` until the
   migration script has been tested locally with a copy of production SQLite data.

2. **Implementation order** (see tasks.md):
   - Spike: verify Madara `Req` direct access
   - Postgres config + Oban setup (CI first — Postgres service in `ci.yml`)
   - DB schema migrations (all new tables)
   - Site adapter behaviour + RAPID adapter
   - Madara adapter (with outcome of spike)
   - Oban workers (fetch → parse → store for each artifact type)
   - `ScrapperLive` port removal + job-dispatch replacement
   - `JobsLive` new page
   - Migration script + manual test against prod SQLite copy
   - Deploy infra: `docker-compose.yml`, updated service file, updated HOWTO

3. **Production cutover**:
   a. Ensure the branch builds and all tests pass against Postgres in CI.
   b. On the server: `docker compose up -d postgres` (start Postgres alone).
   c. Run migration script: `docker run --rm --env-file .env ... eval "RpdReader.Release.run_sqlite_migration()"`.
   d. Verify row counts match between SQLite and Postgres.
   e. Deploy new image via the normal CD pipeline (`git push` to `main` after merge).
   f. Confirm service starts, covers load, chapters readable.
   g. Keep SQLite file on disk for 30 days as a backup; then delete.

4. **Rollback**: if the new deployment fails before step (e), the old image still expects
   `DATABASE_PATH` (SQLite). The service file has not yet been updated. Revert the merge,
   redeploy old image. After step (e) (Postgres live), rollback requires restoring from
   `pg_dump` backup taken at step (d).

## Open Questions

- **Madara TLS spike result**: determines whether `:madara_fetch` can use direct `Req` or
  must route through FlareSolverr. Answer needed before writing the Madara fetch worker.

- **`series_pipeline_overrides` UI**: the table is designed and queryable, but no UI for
  creating/editing overrides is defined in this change. For now, overrides are inserted
  manually via `iex` or a future admin page. Acceptable for a personal project.

- **Cover storage for Postgres migration**: covers remain as files in `/app/chapters/`.
  The migration script does not move them — they are already on the host volume. No action
  needed.
