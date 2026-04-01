# Technical Architecture

## System overview

```
                         ┌─────────────────────────────────────────────┐
                         │              Browser (user)                  │
                         └──────────────────┬──────────────────────────┘
                                            │ HTTPS
                         ┌──────────────────▼──────────────────────────┐
                         │        Phoenix / LiveView (reader/)          │
                         │                                              │
                         │  ┌──────────────┐  ┌──────────────────────┐ │
                         │  │   Catalog    │  │   Ecto + SQLite3      │ │
                         │  │ (filesystem) │  │ (users, progress,     │ │
                         │  └──────┬───────┘  │  settings)           │ │
                         │         │           └──────────────────────┘ │
                         │         │  ┌──────────────────────────────┐  │
                         │         │  │  Backup GenServer            │  │
                         │         │  │  (tar.gz → Google Drive)     │  │
                         │         │  └──────────────────────────────┘  │
                         └─────────┼────────────────────────────────────┘
                                   │ reads .md files
           ┌───────────────────────▼──────────────────────┐
           │              chapters/  (disk)                │
           │   {series-slug}/chapter-{nnnn}.md             │
           └───────────────────────▲──────────────────────┘
                                   │ writes .md files
                         ┌─────────┴────────────┐
                         │   scrapper/ (Python)  │
                         │   uv run scrapper … │
                         └──────────────────────┘
```

## Components

### Reader app

| Item | Value |
|------|-------|
| Language | Elixir 1.18 / OTP 27 |
| Framework | Phoenix 1.8.5 |
| Real-time UI | Phoenix LiveView 1.1.0 |
| Database | SQLite via `ecto_sqlite3` |
| HTTP server | Bandit |
| Markdown | Earmark 1.4+ |
| Auth (passkeys) | Wax 0.7 |
| HTTP client | Req 0.5 |
| CSS | Tailwind v4 (no config.js), custom properties |
| JS | Vanilla + LiveView hooks |

### Scrapper CLI

| Item | Value |
|------|-------|
| Language | Python 3.11 |
| Package manager | uv |
| HTTP | curl-cffi (Chrome impersonation) |
| CLI | Click |
| Output | Rich (progress bar, tables) |

### Chapter storage

Chapters are plain Markdown files at `chapters/{series-slug}/chapter-{nnnn}.md`. The reader reads them directly from disk at request time — no import step, no database copy.

Series metadata (title, synopsis, cover URL, chapter count) lives in `chapters/{series-slug}/meta.json`. Cover images are stored as `chapters/{series-slug}/cover.{ext}`.

---

## Reader internals

### Catalog (`lib/rpd_reader/catalog.ex`)

Reads the `chapters/` directory on every request. Converts Markdown to HTML via Earmark. Exposes:

```elixir
Catalog.list_series()          # → [%{slug, title, chapter_count}]
Catalog.list_chapters(slug)    # → [%{number, title}]
Catalog.get_chapter(slug, n)   # → %{number, title, html} | nil
```

The chapters directory is configured via `Application.get_env(:rpd_reader, :chapters_dir)`.

### Reading context (`lib/rpd_reader/reading_context.ex`)

Tracks which chapters a user has read. Backed by the `read_chapters` table.

### AppSettings (`lib/rpd_reader/app_settings.ex`)

Key-value store in SQLite (`app_settings` table). Currently used to persist the Google Drive refresh token (`"gdrive_refresh_token"` key).

### Backup GenServer (`lib/rpd_reader/backup.ex`)

Runs on demand (triggered from the Settings LiveView). Steps:

1. Vacuum the SQLite database (`VACUUM INTO <tmpfile>`)
2. Bundle the vacuumed DB + all chapter files into a `.tar.gz`
3. Obtain a short-lived Google Drive access token via `GoogleAuth`
4. Upload the archive using the Google Drive resumable upload API

### GoogleAuth (`lib/rpd_reader/google_auth.ex`)

Handles the OAuth 2.0 authorization code flow:

- Builds the consent URL (redirect to Google)
- Exchanges the authorization code for tokens
- Stores the refresh token in `AppSettings`
- Returns a fresh access token on demand (refreshes automatically)

---

## Database schema

Five tables managed by Ecto migrations in `reader/priv/repo/migrations/`.

### `users`

| Column | Type | Notes |
|--------|------|-------|
| `id` | integer | PK |
| `email` | string | unique, case-insensitive |
| `hashed_password` | string | bcrypt, nullable (passkey-only users) |
| `confirmed_at` | utc_datetime | |
| `is_admin` | boolean | default false |
| `inserted_at` / `updated_at` | utc_datetime | |

### `users_tokens`

| Column | Type | Notes |
|--------|------|-------|
| `id` | integer | PK |
| `user_id` | integer | FK → users (cascade delete) |
| `token` | binary(32) | |
| `context` | string | e.g. `"session"` |
| `sent_to` | string | email address for magic-link tokens |
| `authenticated_at` | utc_datetime | |
| `inserted_at` | utc_datetime | |

### `user_passkeys`

| Column | Type | Notes |
|--------|------|-------|
| `id` | integer | PK |
| `user_id` | integer | FK → users (cascade delete) |
| `credential_id` | binary | unique |
| `public_key` | binary | CBOR-encoded COSE key |
| `sign_count` | integer | replay-attack counter |
| `label` | string | default `"Passkey"` |
| `inserted_at` / `updated_at` | utc_datetime | |

### `read_chapters`

| Column | Type | Notes |
|--------|------|-------|
| `id` | integer | PK |
| `user_id` | integer | FK → users (cascade delete) |
| `series_slug` | string | |
| `chapter_number` | integer | |
| `read_at` | utc_datetime | |
| `inserted_at` / `updated_at` | utc_datetime | |

Unique index on `(user_id, series_slug, chapter_number)`.

### `app_settings`

| Column | Type | Notes |
|--------|------|-------|
| `key` | string | PK |
| `value` | string | |

---

## Authentication

### Email + password

Standard bcrypt flow. `Accounts.register_user/1` hashes the password with `bcrypt_elixir`. Login via `POST /users/log-in` (form), session token stored in `users_tokens`.

### Passkeys / WebAuthn

Implemented with the [Wax](https://hexdocs.pm/wax_/readme.html) library.

- **Registration** (`SettingsLive`) — user already logged in; adds a credential to `user_passkeys`
- **Authentication** (`PasskeyLoginLive` + `UserSessionController`) — discoverable credential flow; browser returns an assertion, Wax verifies it against the stored public key and sign count

`config :wax_, origin: "https://#{host}", rp_id: host` is set from `PHX_HOST` at runtime.

### Bootstrap

The `RequireBootstrap` plug (in the browser pipeline) checks whether any users exist. If the `users` table is empty, every request redirects to `/setup` where the first admin account is created. The `/setup` route is excluded from the `redirect_if_authenticated` check.

---

## Google Drive backup flow

1. User clicks **Connect Google Drive** in Settings → app redirects browser to Google's OAuth consent screen (scopes: `drive.file`)
2. Google redirects to `GET /oauth/gdrive/callback?code=…`
3. `OAuthController.gdrive_callback/2` exchanges the code via `GoogleAuth.exchange_code/2`
4. Refresh token stored in `app_settings` (key: `"gdrive_refresh_token"`) via `GoogleAuth.store_refresh_token/1`
5. On backup trigger, `Backup.run/0` calls `GoogleAuth.get_access_token/0` which POSTs to `https://oauth2.googleapis.com/token` with the stored refresh token to get a short-lived access token
6. Archive is uploaded with a resumable upload POST to `https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable`

The refresh token is never in env vars — it lives only in the `app_settings` SQLite table.

**Google Cloud setup requirements:**
- OAuth 2.0 Web Application credentials
- Authorized redirect URI: `https://<PHX_HOST>/oauth/gdrive/callback`
- Required env vars: `GDRIVE_OAUTH_CLIENT_ID`, `GDRIVE_OAUTH_CLIENT_SECRET`, `GDRIVE_FOLDER_ID`

---

## Reader UI patterns

### `handle_params/3` navigation

Chapter data is loaded in `handle_params/3`, not `mount/3`. `push_patch` navigation keeps the LiveView process alive across chapter changes, so UI state (settings panel open/closed, scroll position) is preserved without a full remount.

### `assign_async` preloading

Adjacent chapters are preloaded in parallel after each navigation:

```elixir
socket
|> assign_async(:prev_chapter, fn -> {:ok, %{prev_chapter: Catalog.get_chapter(series, n-1)}} end)
|> assign_async(:next_chapter, fn -> {:ok, %{next_chapter: Catalog.get_chapter(series, n+1)}} end)
```

Stale results from the previous chapter are discarded when `handle_params` resets assigns.

### Client-side reader settings

Theme, font, size, and line-height are stored in `localStorage` only — no server state. Buttons dispatch a `CustomEvent`; the `ReaderPrefs` hook in `assets/js/app.js` handles it entirely in JS, updating `localStorage` and applying `data-theme` / `data-font` attributes to `<html>`.

```heex
<button phx-click={JS.dispatch("reader:update-pref", detail: %{key: "theme", value: "sepia"})}>
```

### Theme flash prevention

An inline `<script>` in `root.html.heex` runs before CSS loads and applies saved `data-theme` and `data-font` attributes to `<html>`, preventing the default theme from flashing on page load.

### CSS theming

`[data-theme="light|dark|sepia|forest|ocean"]` on `<html>` sets reader CSS custom properties (`--reader-bg`, `--reader-fg`, etc.).

`[data-font="literata|merriweather|inter|open-sans|jetbrains"]` on `<html>` sets `--reader-font`.

---

## Scrapper internals

### RapidClient (`scrapper/src/scrapper/client.py`)

Uses `curl-cffi` with Chrome browser impersonation to bypass Cloudflare. Optionally delegates to a [FlareSolverr](https://github.com/FlareSolverr/FlareSolverr) instance for the initial cookie challenge when `FLARESOLVERR_URL` is set.

### CLI commands

| Command | Description |
|---------|-------------|
| `scrapper scrape <url>` | Download all free chapters of a series |
| `scrapper list <url>` | List chapters without downloading |

`scrape` supports `--out-dir` and `--delay` options. Resume is automatic: already-downloaded chapters are skipped.

### Output format

Each chapter is written as `chapters/{slug}/chapter-{nnnn}.md` with a YAML-like front matter block. Cover images and series metadata are saved alongside.

---

## Configuration reference

### Reader (`reader/config/runtime.exs`)

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `SECRET_KEY_BASE` | Prod only | — | Cookie/session signing key — generate with `mix phx.gen.secret` |
| `DATABASE_PATH` | Prod only | — | Absolute path to the SQLite database file |
| `PHX_HOST` | Prod only | `example.com` | Public hostname — used for URL generation and WebAuthn RP ID |
| `PORT` | No | `4000` | HTTP port the Phoenix server binds to |
| `PHX_SERVER` | No | — | Set to `true` to start the HTTP server in a Mix release |
| `GDRIVE_OAUTH_CLIENT_ID` | No* | — | Google OAuth 2.0 client ID |
| `GDRIVE_OAUTH_CLIENT_SECRET` | No* | — | Google OAuth 2.0 client secret |
| `GDRIVE_FOLDER_ID` | No* | — | Google Drive folder ID where backups are uploaded |
| `DNS_CLUSTER_QUERY` | No | — | DNS cluster query for distributed Erlang (multi-node setups) |

\* Required only when using the Google Drive backup feature.

### Scrapper

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `FLARESOLVERR_URL` | No | — | FlareSolverr base URL (e.g. `http://localhost:8191`) for Cloudflare bypass |

### Production server (deploy `.env`)

In addition to the reader vars above, the server `.env` also contains:

| Variable | Description |
|----------|-------------|
| `HOST_PORT` | Host port Docker maps to the container (documentation only — hardcoded in the systemd unit) |
| `GHCR_USER` | GitHub username for GHCR image pull |
| `GHCR_TOKEN` | Classic PAT with `read:packages` scope |

---

## CI/CD pipeline

### CI (`.github/workflows/ci.yml`)

Triggered on every push to `main` and on pull requests.

**Elixir job** (`reader/`):

1. `mix deps.get`
2. `mix format --check-formatted`
3. `mix credo --strict`
4. `mix compile --warnings-as-errors`
5. `mix dialyzer`
6. `mix ecto.create && mix ecto.migrate`
7. `mix test`

**Python job** (`scrapper/`):

1. `uv run ruff check src/`

### CD (`.github/workflows/cd.yml`)

Triggered when CI completes successfully on `main`.

1. Build Docker image from repo root `Dockerfile`
2. Push to GHCR: `ghcr.io/driky/rpd-vaccum:latest` + SHA tag
3. SSH to server → `sudo systemctl restart rpd-vaccum`
4. Verify container is running (`docker inspect`)

---

## Production deployment

See [`deploy/HOWTO.md`](../deploy/HOWTO.md) for step-by-step server setup (nginx, Let's Encrypt, systemd, deploy user, GitHub Actions secrets).

Current server state (hosts, ports, volumes, env keys): [`deploy/SERVER_STATE.md`](../deploy/SERVER_STATE.md).
