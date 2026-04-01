# rpd-vaccum

Personal webnovel reader with built-in chapter scraper — Phoenix LiveView reader app paired with a Python CLI that downloads chapters from RAPID.

## Features

- **Reader** — clean reading UI with 5 themes, 5 fonts, adjustable font size and line-height; per-series reading progress tracked in SQLite
- **Scraper UI** — trigger chapter downloads from the Settings page without leaving the browser
- **Passkeys / WebAuthn** — passwordless login via discoverable credentials (Wax library); email + password also supported
- **Google Drive backup** — one-click backup: DB + all chapters bundled into a `.tar.gz` and uploaded to Google Drive via OAuth 2.0

## Repository layout

| Directory | Technology | Purpose |
|-----------|------------|---------|
| `scrapper/` | Python 3.11, uv | CLI to scrape chapters from RAPID |
| `reader/` | Phoenix 1.8.5, LiveView 1.1.0 | Browser reader app |
| `chapters/` | Markdown files | Downloaded chapter content |
| `deploy/` | Shell, systemd | Server setup scripts and state docs |

## Quick start (development)

**Prerequisites:** Elixir 1.18+, Python 3.11+, [uv](https://docs.astral.sh/uv/)

```bash
git clone <repo>
cd rpd-vaccum
```

**Reader:**

```bash
cd reader
mix setup          # install deps, create + migrate DB, build assets
mix phx.server     # http://localhost:4000
```

**Scrapper:**

```bash
cd scrapper
uv run scrapper scrape <series-url>
```

Chapters land in `chapters/{series-slug}/`. The reader picks them up automatically.

## Running in Docker

```bash
docker run -d \
  --name rpd-vaccum \
  -p 4000:4000 \
  -v /path/to/data:/app/data \
  -v /path/to/chapters:/app/chapters \
  -e SECRET_KEY_BASE=<64-char-secret> \
  -e DATABASE_PATH=/app/data/rpd_reader.db \
  -e PHX_HOST=yourdomain.com \
  -e PHX_SERVER=true \
  ghcr.io/driky/rpd-vaccum:latest
```

See `deploy/HOWTO.md` for the full production setup with nginx, systemd, and GitHub Actions CD.

## Technical documentation

Detailed architecture, data flow, database schema, authentication, backup flow, and all environment variables:

**[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)**

## Work process

- Conventional commits: `feat:`, `fix:`, `refactor:`, `chore:`, `docs:`
- `scrapper/`: run `uv run ruff check src/` before committing
- `reader/`: run `mix precommit` (compile + format + credo + dialyzer + test) before committing
