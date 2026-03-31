# Server State — driky.lol

Current state of the production server as of first deployment.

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

## rclone Setup (one-time)

rclone is installed in the Docker image. Its config file must exist on the host and be
mounted into the container via the existing `/app/data` volume.

**Steps (run once on the server as `rpd-deploy`):**

```bash
# 1. Open a shell inside the running container
docker exec -it rpd-vaccum /bin/bash

# 2. Configure the Proton Drive remote interactively
rclone config
#    → New remote → name: proton → type: protondrive
#    → Follow prompts (username, password, 2FA if enabled)
#    → This writes /root/.config/rclone/rclone.conf inside the container.
#      Copy it out before the container stops:

# 3. Copy the config to the host-mounted data volume
cp /root/.config/rclone/rclone.conf /app/data/rclone.conf
exit

# The config is now at /home/rpd-deploy/data/rclone.conf on the host.
```

After this, add the env vars below to `.env` so the app picks up the config on next start.

## Proton Drive Layout

```
proton:rpd-vaccum/
└── rpd_vaccum_backup.tar.gz   ← single archive (chapters + DB), overwritten on each backup
```

## .env Additions (backup)

Add these to `/home/rpd-deploy/rpd-vaccum/.env`:

| Key | Value | Description |
|-----|-------|-------------|
| `RCLONE_REMOTE` | `proton` | Name of the rclone remote to sync to |
| `RCLONE_CONFIG` | `/app/data/rclone.conf` | Path to rclone config inside the container |
