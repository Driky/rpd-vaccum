# Server State — driky.lol

Current state of the production server. Last updated: 2026-04-08.

## Host

| Key | Value |
|-----|-------|
| SSH address | `driky.lol -p 7777` |
| Admin user | `ubuntu` |
| Deploy user | `rpd-deploy` (UID 1004) |

## Deploy User

| Item | Detail |
|------|--------|
| Username | `rpd-deploy` |
| UID / GID | 1004 / 1004 |
| Groups | `rpd-deploy`, `docker` |
| Home | `/home/rpd-deploy/` |
| Sudoers file | `/etc/sudoers.d/rpd-deploy` |

Allowed `sudo` commands (NOPASSWD):
- `systemctl start/stop/restart/status rpd-vaccum`
- `systemctl daemon-reload`
- `systemctl enable rpd-vaccum`
- `cp /tmp/rpd-vaccum.service /etc/systemd/system/rpd-vaccum.service`
- `tee /etc/systemd/system/rpd-vaccum.service`

## Directory Layout

```
/home/rpd-deploy/
├── .ssh/
│   └── authorized_keys       ← deploy public key (~/.ssh/rpd_vaccum_deploy.pub)
├── rpd-vaccum/
│   └── .env                  ← runtime secrets (mode 0600, owned by rpd-deploy)
├── data/                     ← SQLite database volume (owned by UID 1001 = container user)
└── chapters/                 ← chapter markdown files volume (owned by UID 1001)
```

## .env Keys

File: `/home/rpd-deploy/rpd-vaccum/.env` (mode 0600)

| Key | Description |
|-----|-------------|
| `SECRET_KEY_BASE` | Phoenix secret key base (64-char base64) |
| `DATABASE_PATH` | `/app/data/rpd_reader.db` — SQLite path inside container |
| `PHX_HOST` | `homere.driky.lol` — public hostname for endpoint/cookie |
| `PORT` | `4000` — port the Phoenix server listens on inside container |
| `HOST_PORT` | `4001` — host port Docker maps to container port 4000 |
| `GHCR_USER` | `driky` — GitHub username for GHCR pull |
| `GHCR_TOKEN` | Classic PAT with `read:packages` scope |
| `FLARESOLVERR_URL` | `http://172.17.0.1:8191` — Docker bridge gateway to host FlareSolverr container |
| `GDRIVE_OAUTH_CLIENT_ID` | Google OAuth 2.0 client ID (backup feature) |
| `GDRIVE_OAUTH_CLIENT_SECRET` | Google OAuth 2.0 client secret |
| `GDRIVE_FOLDER_ID` | Google Drive folder ID where backups are uploaded |

> `HOST_PORT` is in the env for documentation; the actual Docker port binding
> is hardcoded to `4001:4000` in the systemd unit (systemd 249 does not expand
> EnvironmentFile variables in ExecStart lines).

## Systemd Unit

| Item | Detail |
|------|--------|
| File | `/etc/systemd/system/rpd-vaccum.service` |
| Status | `enabled` (starts on boot) |
| Source | `deploy/rpd-vaccum.service` in repo |

## Container

| Item | Detail |
|------|--------|
| Name | `rpd-vaccum` |
| Image | `ghcr.io/driky/rpd-vaccum:latest` |
| Host port | `4001` → container port `4000` |
| Container user | `rpd-reader` (UID 1001) |
| Volume: data | `/home/rpd-deploy/data` → `/app/data` |
| Volume: chapters | `/home/rpd-deploy/chapters` → `/app/chapters` |

## Reverse Proxy

| Item | Detail |
|------|--------|
| nginx site | `/etc/nginx/sites-available/homere` (symlinked into `sites-enabled`) |
| Domain | `homere.driky.lol` → `http://127.0.0.1:4001` |
| SSL cert | `/etc/letsencrypt/live/homere.driky.lol/` (Let's Encrypt, auto-renews) |
| SSL params | `include snippets/ssl-params.conf` (server-wide TLS hardening) |
| HTTP redirect | `server { return 301 https://... }` |

`PHX_HOST=homere.driky.lol` is set in `.env`. The `force_ssl` config in
`prod.exs` rewrites `X-Forwarded-Proto` and excludes `localhost`.

## Deploy Key

| Item | Detail |
|------|--------|
| Local private key | `~/.ssh/rpd_vaccum_deploy` (Ed25519) |
| Server location | `/home/rpd-deploy/.ssh/authorized_keys` |
| Passphrase | none (required for unattended CD) |
| GitHub secret | `DEPLOY_SSH_KEY` |

## GitHub Actions Secrets

| Secret | Purpose |
|--------|---------|
| `DEPLOY_SSH_KEY` | Private deploy key |
| `DEPLOY_HOST_KEY` | Server host key (from `ssh-keyscan`) |
| `DEPLOY_USER` | `rpd-deploy` |
| `DEPLOY_HOST` | `driky.lol` |
| `DEPLOY_PORT` | `7777` |

## Google Drive Setup (one-time)

The backup feature uses in-app OAuth 2.0 — no rclone or host-side config required.

**Steps:**

1. Create a Google Cloud project and add the **Google Drive API**.
2. Create **OAuth 2.0 credentials** (type: Web application).
3. Add an authorized redirect URI: `https://homere.driky.lol/oauth/gdrive/callback`
4. Add these three vars to `/home/rpd-deploy/rpd-vaccum/.env`:
   ```
   GDRIVE_OAUTH_CLIENT_ID=<client-id>
   GDRIVE_OAUTH_CLIENT_SECRET=<client-secret>
   GDRIVE_FOLDER_ID=<target-drive-folder-id>
   ```
5. Restart the service: `sudo systemctl restart rpd-vaccum`
6. Open the app → **Settings** → click **Connect Google Drive** → complete the OAuth consent screen.

The refresh token is stored automatically in the `app_settings` SQLite table. No further host-side steps are needed.

## Google Drive Backup Layout

```
<configured Drive folder>/
└── rpd_vaccum_backup_{timestamp}.tar.gz   ← chapters + vacuumed DB, one file per run
```
