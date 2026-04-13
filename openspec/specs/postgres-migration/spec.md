# Spec: Postgres Migration

## Purpose

Defines the migration from SQLite to Postgres. Covers runtime config changes (`DATABASE_URL`), dependency updates (postgrex, Oban), CI workflow updates, Docker Compose production setup with a Postgres sidecar, the systemd service update to use `docker compose`, and the one-time data migration script.

## Requirements

### Requirement: DATABASE_URL replaces DATABASE_PATH in runtime config
`config/runtime.exs` SHALL read `DATABASE_URL` instead of `DATABASE_PATH` in the `:prod`
environment. The Repo SHALL be configured with `url: database_url`. If `DATABASE_URL` is
not set in production, the application SHALL raise a clear error at startup. `DATABASE_PATH`
SHALL no longer be read or used.

#### Scenario: Missing DATABASE_URL raises at startup
- **WHEN** `DATABASE_URL` is not set and the application starts in prod
- **THEN** the application raises with a message referencing `DATABASE_URL`

#### Scenario: DATABASE_URL configures Repo
- **WHEN** `DATABASE_URL=ecto://user:pass@host/dbname` is set
- **THEN** the Repo connects to the specified Postgres database

### Requirement: ecto_sqlite3 removed; postgrex added
`mix.exs` SHALL list `{:postgrex, ">= 0.0.0"}` as a dependency and SHALL NOT list
`{:ecto_sqlite3, ...}`. Oban SHALL be listed as `{:oban, "~> 2.x"}`. All Ecto migrations
SHALL use Postgres-compatible column types (`bigserial`, `timestamptz`, `jsonb`, `text`
instead of SQLite types).

#### Scenario: Application starts without ecto_sqlite3
- **WHEN** the application is compiled and started with Postgres configured
- **THEN** no reference to `Ecto.Adapters.SQLite3` exists at runtime

### Requirement: CI workflow adds Postgres service for tests
The `ci.yml` GitHub Actions workflow SHALL declare a `services.postgres` block under the
Elixir job with image `postgres:16`, environment variables `POSTGRES_DB`, `POSTGRES_USER`,
`POSTGRES_PASSWORD`, and a healthcheck. The `DATABASE_URL` env var SHALL be set for test
steps to point at the CI Postgres service. The Python job (ruff check) SHALL be removed.

#### Scenario: Tests run against Postgres in CI
- **WHEN** the CI workflow runs on a pull request
- **THEN** `mix ecto.create && mix ecto.migrate && mix test` execute against the Postgres
  service container, not SQLite

#### Scenario: Python ruff job absent from CI
- **WHEN** the CI workflow runs
- **THEN** no `python` or `ruff` job is present

### Requirement: docker-compose.yml defines Postgres sidecar for production
`deploy/docker-compose.yml` SHALL define two services: `postgres` (image `postgres:16-alpine`,
named volume `pgdata`, no host port mapping, healthcheck via `pg_isready`) and `app` (GHCR
image, `depends_on: postgres: condition: service_healthy`, `DATABASE_URL` constructed from
compose service credentials). The app service SHALL preserve all existing env vars
(`SECRET_KEY_BASE`, `PHX_HOST`, `PORT`, `GHCR_*`, `FLARESOLVERR_URL`). The `data/` volume
mount (previously for SQLite) SHALL be removed.

#### Scenario: Postgres not exposed to host
- **WHEN** the compose stack is running
- **THEN** port 5432 is NOT bound on the host; Postgres is reachable only within the
  compose network under hostname `postgres`

#### Scenario: App waits for Postgres healthcheck
- **WHEN** the compose stack starts and Postgres is not yet ready
- **THEN** the app container does not start until the `pg_isready` healthcheck passes

#### Scenario: pgdata volume persists across restarts
- **WHEN** the compose stack is stopped and restarted
- **THEN** the `pgdata` named volume retains all Postgres data

### Requirement: rpd-vaccum.service uses docker compose up/down
`deploy/rpd-vaccum.service` SHALL replace all `docker run` and `docker stop` commands with
`docker compose -f /home/rpd-deploy/rpd-vaccum/docker-compose.yml up/down`. The
`ExecStartPre` migrate step SHALL use `docker compose run --rm app ./bin/rpd_reader eval
"RpdReader.Release.migrate()"`. The `ExecStartPre` docker pull step SHALL be replaced with
`docker compose pull`.

#### Scenario: Service starts both containers
- **WHEN** `systemctl start rpd-vaccum` is executed
- **THEN** both the `postgres` and `app` containers are started in the correct order

#### Scenario: Service stops both containers cleanly
- **WHEN** `systemctl stop rpd-vaccum` is executed
- **THEN** `docker compose down` stops and removes both containers

### Requirement: migrate_sqlite_to_postgres.exs copies all existing data
The file `priv/scripts/migrate_sqlite_to_postgres.exs` SHALL be a runnable Mix script that:
reads all rows from the SQLite database at the path given by `SQLITE_PATH` env var, and
upserts them into the Postgres database configured by `DATABASE_URL`. Tables to migrate:
`series`, `chapters`, `series_sources`, `app_settings`, `users`, `user_tokens`,
`user_passkeys`. All upserts SHALL be idempotent (safe to re-run). The script SHALL print
a row-count summary on completion.

#### Scenario: Script is idempotent
- **WHEN** the migration script is run twice against the same SQLite source
- **THEN** the second run produces no duplicate rows and exits successfully

#### Scenario: Row counts match after migration
- **WHEN** the migration script completes
- **THEN** the script prints matching counts for each table (e.g. "series: 12 SQLite → 12 Postgres")

#### Scenario: Missing SQLITE_PATH raises immediately
- **WHEN** `SQLITE_PATH` is not set
- **THEN** the script exits with a clear error before touching the Postgres database
