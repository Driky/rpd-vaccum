## Why

The Python scrapper is a second runtime (Python, pip, curl_cffi, BeautifulSoup4) that must live
alongside Elixir in the Docker image. It runs linearly inside a Port subprocess, which means:

- A failure midway through a 500-chapter series loses all progress — restart from scratch.
- If the LiveView process dies or the browser reloads, the in-progress scrape is gone.
- Only one series can be scraped at a time.
- Chapter content cannot be reprocessed without re-fetching from the site.
- There is no visibility into what jobs are queued, running, or failed.
- Adding a new site adapter requires Python knowledge and separate dependency management.

Porting the scrapper to Elixir eliminates the Python runtime entirely, unlocks OTP supervision,
and enables a job-based architecture where each scraping step is a persistent, observable,
retriable unit of work.

Migrating from SQLite to Postgres is a prerequisite: it enables Oban (the standard Elixir
background job library), unlocks concurrent writes from multiple job workers, and removes
the C extension dependency (`ecto_sqlite3`) from the Docker build.

## What Changes

### reader/

- **New**: `RpdReader.Scrapper` context — Oban workers, site adapter behaviour, pipeline
  resolution logic, HTTP client wrapper (direct vs. FlareSolverr).
- **New**: `RpdReader.Scrapper.Adapters.Rapid` and `RpdReader.Scrapper.Adapters.Madara` —
  Elixir reimplementations of the Python adapters, split into fetch and parse callbacks.
- **New**: Oban dependency and queue configuration:
  - `:rapid_fetch` (limit: 2) — FlareSolverr-backed HTTP, rate-sensitive
  - `:madara_fetch` (limit: 3) — direct HTTP with Chrome UA
  - `:discovery` (limit: 1) — whole-site series listing (opt-in per adapter)
  - `:parse` (limit: 20) — CPU-only, no network, freely parallelizable
  - `:store` (limit: 10) — DB writes and cover file writes
- **New**: `postgrex` dependency; `ecto_sqlite3` removed.
- **New DB tables** (Ecto migrations):
  - `scrape_raw_results` — raw HTTP response (bytes/text) per fetch job
  - `scrape_parsed_results` — structured output per parse job
  - `scrape_job_logs` — per-line logs for any Oban job, with retention policy
  - `genres` and `series_genres` — N:N genre relationship for series metadata
  - `series_pipeline_overrides` — per-(series, adapter) fetch backend + parse module config
- **New**: `JobsLive` — full-page jobs management view with real-time log streaming via
  PubSub, child job tree, retry info, and per-job detail drawer.
- **Modified**: `ScrapperLive` — Port-based subprocess model replaced by Oban job dispatch;
  log streaming switched from Port messages to PubSub; series cards gain "raw data health"
  indicator and "fetch missing raw" batch action.
- **Modified**: `config/runtime.exs` — `DATABASE_PATH` (SQLite) replaced by `DATABASE_URL`
  (Postgres connection string); `FLARESOLVERR_URL` now documented as required for RAPID.
- **New**: `priv/scripts/migrate_sqlite_to_postgres.exs` — one-shot migration script to
  copy series, chapters, series_sources, app_settings, and user account data from the
  existing SQLite DB to Postgres before the branch is deployed.

### scrapper/

- **Removed**: entire `scrapper/` directory — Python CLI, adapters, uv config, pyproject.toml.

### Dockerfile

- **Removed**: Python runtime layer (python3, pip, beautifulsoup4, curl_cffi, rich, click,
  pymupdf), scrapper COPY, and the `/usr/local/bin/scrapper` wrapper script.
- **Simplified**: runtime stage no longer needs any Python packages.

### deploy/

- **New**: `deploy/docker-compose.yml` — defines two services:
  - `postgres` — `postgres:16-alpine`, named volume `pgdata`, internal network only,
    healthcheck before app starts, `POSTGRES_PASSWORD` from env.
  - `app` — the GHCR image, depends on postgres healthcheck, `DATABASE_URL` constructed
    from Postgres service credentials, all existing env vars preserved.
- **Modified**: `deploy/rpd-vaccum.service` — switches from bare `docker run` to
  `docker compose up/down`; migrate step uses `docker compose run --rm app ./bin/rpd_reader
  eval "RpdReader.Release.migrate()"`.
- **Modified**: `deploy/HOWTO.md` — updated server setup (Postgres data volume, new env vars
  `DATABASE_URL`/`POSTGRES_PASSWORD`, removal of `DATABASE_PATH`), updated day-to-day ops
  (compose commands, Postgres backup/restore notes, removal of SQLite references).

### .github/workflows/

- **Modified**: `ci.yml` — remove Python/ruff job; add `services: postgres` to the Elixir
  job so `mix test` and `mix ecto.migrate` run against a real Postgres instance.
- **Modified**: `cd.yml` — deployment step uses `docker compose pull && docker compose up -d`
  instead of `docker stop / docker run`; migrate step updated to compose invocation.

## Capabilities

### New Capabilities

- `elixir-site-adapters`: `SiteAdapter` behaviour with fetch and parse callbacks;
  `HttpClient` wrapper with `:direct` and `:flaresolverr` backends; adapter resolution
  from URL domain.
- `job-based-scrapping`: Three-phase Oban pipeline (fetch → parse → store) for series
  metadata, chapter lists, chapter content, and covers; coordinator jobs that spawn
  child jobs on completion; per-(series, adapter) pipeline override resolution.
- `scrape-observability`: `JobsLive` full-page view with real-time PubSub log streaming,
  retry count and backoff display, child job tree, and manual retry/cancel actions.
- `series-genre-metadata`: Genres extracted from series metadata pages; N:N `series_genres`
  join table; genre display on series cards.
- `postgres-migration`: `migrate_sqlite_to_postgres.exs` one-shot script; updated runtime
  config; docker-compose Postgres service.

### Modified Capabilities

- `web-scraping`: Series card raw data health badge; "fetch missing raw" batch action;
  explicit disabled state for re-parse when no raw data exists.

### Removed Capabilities

- Python scrapper CLI and all its associated infrastructure.

## Missing Raw Data Behaviour

Chapters migrated from SQLite have content in the DB but no `scrape_raw_results` row.
The UI makes this explicit:

| Chapter state | Read | Re-fetch | Re-parse |
|---|---|---|---|
| Content + raw data | ✓ | ✓ | ✓ |
| Content, no raw data (migrated) | ✓ | ✓ | ✗ disabled, tooltip: "No raw data — re-fetch required" |
| No content, raw data fetched | ✗ | ✓ | ✓ |
| No content, no raw data | ✗ | ✓ | ✗ disabled |

Series overview shows: `"N chapters without raw data"` with a **Fetch missing raw** button
that queues `FetchChapterContent` jobs only for chapters missing raw data — no re-parse,
no overwrite of existing content.

## Infrastructure Notes

- **FlareSolverr**: Was optional (`FLARESOLVERR_URL` env var). Becomes required for the
  RAPID adapter. The Madara adapter defaults to `:direct`; if `webnoveltranslations.com`
  proves to block Erlang TLS fingerprints, it can be overridden to `:flaresolverr` via
  `series_pipeline_overrides` or adapter config. An early spike (before implementing the
  Madara fetch worker) should verify whether direct `Req` works.
- **Oban free tier**: No Pro features needed. Unique job deduplication (to avoid queuing
  duplicate chapter fetches) is handled via a DB unique constraint on
  `(series_id, chapter_number)` in `scrape_raw_results` combined with a pre-insert check.
- **Log retention**: A nightly Oban cron worker purges `scrape_job_logs` rows older than
  7 days where the associated job completed successfully. Logs for failed/discarded jobs
  are retained indefinitely until the job is manually dismissed or retried.

## Impact

- **reader/**: major additions; existing ScrapperLive and Catalog context modified; all
  existing reader features (reading, auth, backup) unchanged.
- **scrapper/**: deleted.
- **Dockerfile**: significantly simplified (smaller image, no Python layer).
- **deploy/**: docker-compose.yml added; service and HOWTO updated.
- **.github/workflows/**: CI Postgres service added; CD updated for compose.
- **No breaking changes** to existing reader routes, chapter content format, or cover
  file layout.
- **Data migration required**: `migrate_sqlite_to_postgres.exs` must be run once before
  the branch is deployed to production.
