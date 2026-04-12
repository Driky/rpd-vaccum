# Deployment Runbook

## Prerequisites

Install these tools before running any setup commands:

```bash
brew install gh openssh   # macOS
# plus: docker, scp (bundled with openssh)
```

Also required: SSH access to `ubuntu@driky.lol -p 7777`.

---

## One-Time Server Setup

Run these steps once to configure a fresh server.

### 1 — Create deploy user, dirs, and sudoers (as `ubuntu`)

```bash
ssh ubuntu@driky.lol -p 7777 "
  sudo adduser --disabled-password --gecos '' rpd-deploy 2>/dev/null || true
  sudo usermod -aG docker rpd-deploy
  sudo mkdir -p /home/rpd-deploy/.ssh /home/rpd-deploy/rpd-vaccum \
               /home/rpd-deploy/chapters
  sudo chown -R rpd-deploy:rpd-deploy /home/rpd-deploy/.ssh \
               /home/rpd-deploy/rpd-vaccum
  sudo chown -R 1001:1001 /home/rpd-deploy/chapters
  sudo chmod 700 /home/rpd-deploy/.ssh
  printf '%s\n%s\n%s\n%s\n%s\n%s\n%s\n' \
    'rpd-deploy ALL=(ALL) NOPASSWD: /bin/systemctl start rpd-vaccum' \
    'rpd-deploy ALL=(ALL) NOPASSWD: /bin/systemctl stop rpd-vaccum' \
    'rpd-deploy ALL=(ALL) NOPASSWD: /bin/systemctl restart rpd-vaccum' \
    'rpd-deploy ALL=(ALL) NOPASSWD: /bin/systemctl status rpd-vaccum' \
    'rpd-deploy ALL=(ALL) NOPASSWD: /bin/cp /tmp/rpd-vaccum.service /etc/systemd/system/rpd-vaccum.service' \
    'rpd-deploy ALL=(ALL) NOPASSWD: /usr/bin/tee /etc/systemd/system/rpd-vaccum.service' \
    'rpd-deploy ALL=(ALL) NOPASSWD: /bin/systemctl daemon-reload' \
    'rpd-deploy ALL=(ALL) NOPASSWD: /bin/systemctl enable rpd-vaccum' \
    | sudo tee /etc/sudoers.d/rpd-deploy > /dev/null
  sudo chmod 440 /etc/sudoers.d/rpd-deploy
"
```

> **Note:** `chapters/` must be owned by UID 1001 (the container user
> `rpd-reader`). The old `data/` directory (SQLite) is no longer needed.

### 2 — Install deploy public key (as `ubuntu`)

Generate a key if you don't have one:
```bash
ssh-keygen -t ed25519 -f ~/.ssh/rpd_vaccum_deploy -N ""
```

Install it:
```bash
cat ~/.ssh/rpd_vaccum_deploy.pub | ssh ubuntu@driky.lol -p 7777 \
  "sudo tee /home/rpd-deploy/.ssh/authorized_keys > /dev/null && \
   sudo chmod 600 /home/rpd-deploy/.ssh/authorized_keys && \
   sudo chown rpd-deploy:rpd-deploy /home/rpd-deploy/.ssh/authorized_keys"
```

Verify:
```bash
ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol "echo ok"
```

### 3 — Write `.env` on server (as `rpd-deploy`)

```bash
SECRET_KEY_BASE=$(openssl rand -base64 48)
POSTGRES_PASSWORD=$(openssl rand -base64 32)
GHCR_TOKEN="ghp_…"   # classic PAT with read:packages

printf 'SECRET_KEY_BASE=%s\nDATABASE_URL=ecto://rpd_reader:%s@postgres/rpd_reader\nPOSTGRES_PASSWORD=%s\nPHX_HOST=homere.driky.lol\nPORT=4000\nHOST_PORT=4001\nGHCR_USER=driky\nGHCR_TOKEN=%s\n' \
  "$SECRET_KEY_BASE" "$POSTGRES_PASSWORD" "$POSTGRES_PASSWORD" "$GHCR_TOKEN" \
  | ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol \
      "tee /home/rpd-deploy/rpd-vaccum/.env > /dev/null && chmod 600 /home/rpd-deploy/rpd-vaccum/.env"
```

**Required env vars:**

| Variable | Description |
|---|---|
| `SECRET_KEY_BASE` | Phoenix session signing key (64 bytes hex) |
| `DATABASE_URL` | Postgres connection URL (set to compose service) |
| `POSTGRES_PASSWORD` | Password for the `rpd_reader` Postgres user |
| `PHX_HOST` | Public hostname for LiveView websocket URLs |
| `PORT` | Internal port the Phoenix app listens on (default 4000) |
| `HOST_PORT` | Host port mapped to the app container (default 4001) |
| `GHCR_USER` | GitHub username for GHCR auth |
| `GHCR_TOKEN` | GitHub PAT with `read:packages` scope |
| `FLARESOLVERR_URL` | Optional: FlareSolverr URL for Cloudflare bypass |

### 4 — Copy compose file and service unit to server

```bash
scp -i ~/.ssh/rpd_vaccum_deploy -P 7777 \
  deploy/docker-compose.yml \
  rpd-deploy@driky.lol:/home/rpd-deploy/rpd-vaccum/docker-compose.yml

cat deploy/rpd-vaccum.service | \
  ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol \
    "sudo tee /etc/systemd/system/rpd-vaccum.service > /dev/null && \
     sudo systemctl daemon-reload && \
     sudo systemctl enable rpd-vaccum"
```

### 5 — Set GitHub Actions secrets (local `gh` CLI)

```bash
HOST_KEY=$(ssh-keyscan -H -p 7777 driky.lol 2>/dev/null)

gh secret set DEPLOY_SSH_KEY     --repo Driky/rpd-vaccum < ~/.ssh/rpd_vaccum_deploy
gh secret set DEPLOY_HOST_KEY    --repo Driky/rpd-vaccum <<< "$HOST_KEY"
gh secret set DEPLOY_USER        --repo Driky/rpd-vaccum <<< "rpd-deploy"
gh secret set DEPLOY_HOST        --repo Driky/rpd-vaccum <<< "driky.lol"
gh secret set DEPLOY_PORT        --repo Driky/rpd-vaccum <<< "7777"
```

### 6 — SQLite → Postgres migration (first deployment only)

Before starting the full stack, run the data migration:

```bash
# a. Start Postgres alone on the server
ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol \
  "docker compose -f /home/rpd-deploy/rpd-vaccum/docker-compose.yml up -d postgres"

# b. Copy the SQLite database to a local temp location (adjust path)
scp -i ~/.ssh/rpd_vaccum_deploy -P 7777 \
  rpd-deploy@driky.lol:/home/rpd-deploy/data/rpd_reader.db /tmp/rpd_reader_migration.db

# c. Run migrations (apply Postgres schema)
SQLITE_PATH=/tmp/rpd_reader_migration.db \
DATABASE_URL="ecto://rpd_reader:<POSTGRES_PASSWORD>@driky.lol/rpd_reader" \
  mix run reader/priv/scripts/migrate_sqlite_to_postgres.exs

# d. Verify row counts match in the output — all lines should show ✓

# e. Trigger first full deployment (see step 7 below)
```

### 7 — Trigger first deployment

```bash
git commit --allow-empty -m "chore: trigger first production deployment"
git push
gh run list --repo Driky/rpd-vaccum
```

### 8 — Verify

```bash
ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol \
  "docker compose -f /home/rpd-deploy/rpd-vaccum/docker-compose.yml ps"
# expect: both postgres and app containers are running

curl -s -o /dev/null -w "%{http_code}" http://homere.driky.lol/
# expect: 301 (SSL redirect) or 200
```

---

## Reverse Proxy + SSL

The nginx site is at `/etc/nginx/sites-available/homere` (already configured).
Below is the full config for reference or re-creation:

```nginx
server {
    server_name homere.driky.lol;

    location / {
        proxy_pass http://127.0.0.1:4001;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_read_timeout 60s;
    }

    listen [::]:443 ssl http2;
    listen 443 ssl http2;
    ssl_certificate /etc/letsencrypt/live/homere.driky.lol/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/homere.driky.lol/privkey.pem;
    include snippets/ssl-params.conf;
}

server {
    if ($host = homere.driky.lol) {
        return 301 https://$host$request_uri;
    }
    listen 80;
    listen [::]:80;
    server_name homere.driky.lol;
    return 404;
}
```

To obtain or renew the cert manually:
```bash
sudo certbot certonly --nginx -d homere.driky.lol
sudo nginx -t && sudo systemctl reload nginx
```

> The WebSocket upgrade headers (`Upgrade`, `Connection`) are required
> for Phoenix LiveView to work correctly through the proxy.

---

## Day-to-Day Operations

### Automatic deployment

Every push to `main` triggers CI then CD:
1. CI: format → credo → compile → dialyzer → ecto setup → tests
2. CD: builds Docker image → pushes to GHCR → syncs service file →
   `docker compose pull && docker compose up -d`

Monitor: `gh run list --repo Driky/rpd-vaccum`

### Manual restart

```bash
ssh ubuntu@driky.lol -p 7777 "sudo systemctl restart rpd-vaccum"
```

### View service logs

```bash
ssh ubuntu@driky.lol -p 7777 "sudo journalctl -u rpd-vaccum -f --no-pager"
```

### View container logs

```bash
ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol \
  "docker compose -f /home/rpd-deploy/rpd-vaccum/docker-compose.yml logs --tail=100 app"
```

### Access Postgres (via docker exec)

Postgres is NOT exposed on a host port. Access it through the container:
```bash
ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol \
  "docker compose -f /home/rpd-deploy/rpd-vaccum/docker-compose.yml \
   exec postgres psql -U rpd_reader rpd_reader"
```

### Postgres backup

```bash
ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol "
  docker compose -f /home/rpd-deploy/rpd-vaccum/docker-compose.yml \
    exec -T postgres pg_dump -U rpd_reader rpd_reader \
    > /home/rpd-deploy/rpd_reader_$(date +%Y%m%d).sql
"
# Copy backup locally:
scp -i ~/.ssh/rpd_vaccum_deploy -P 7777 \
  rpd-deploy@driky.lol:/home/rpd-deploy/rpd_reader_*.sql .
```

### Postgres restore

```bash
# Stop the app (keep postgres running)
ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol "
  docker compose -f /home/rpd-deploy/rpd-vaccum/docker-compose.yml stop app
"

# Copy backup to server and restore
scp -i ~/.ssh/rpd_vaccum_deploy -P 7777 backup.sql \
  rpd-deploy@driky.lol:/tmp/restore.sql

ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol "
  docker compose -f /home/rpd-deploy/rpd-vaccum/docker-compose.yml \
    exec -T postgres psql -U rpd_reader rpd_reader < /tmp/restore.sql
"

# Restart the app
ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol "
  docker compose -f /home/rpd-deploy/rpd-vaccum/docker-compose.yml up -d app
"
```

### Manual rollback to a specific image SHA

```bash
# Edit docker-compose.yml on server to pin image tag, then restart
IMAGE="ghcr.io/driky/rpd-vaccum:<sha>"
ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol "
  sed -i 's|ghcr.io/driky/rpd-vaccum:latest|${IMAGE}|' \
    /home/rpd-deploy/rpd-vaccum/docker-compose.yml
  docker compose -f /home/rpd-deploy/rpd-vaccum/docker-compose.yml pull
  sudo systemctl restart rpd-vaccum
"
# After recovery, reset image tag back to :latest
```

### FlareSolverr (Cloudflare bypass)

Datacenter IPs are blocked by Cloudflare ("Just a moment…" 403). FlareSolverr
runs on the host and solves the challenge, returning a `cf_clearance` cookie
and matching user-agent that the scrapper then uses for all requests.

**Environment variable:** set `FLARESOLVERR_URL=http://172.17.0.1:8191` in
`/home/rpd-deploy/rpd-vaccum/.env` (172.17.0.1 is the Docker host gateway).

To append it if not already present:

```bash
ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol \
  "grep -q FLARESOLVERR_URL /home/rpd-deploy/rpd-vaccum/.env || \
   echo 'FLARESOLVERR_URL=http://172.17.0.1:8191' \
   | sudo tee -a /home/rpd-deploy/rpd-vaccum/.env"
```

**Verify reachability from inside the app container:**

```bash
docker compose -f /home/rpd-deploy/rpd-vaccum/docker-compose.yml \
  exec app curl -s -o /dev/null -w "%{http_code}" \
  http://172.17.0.1:8191/v1 -X POST \
  -H 'Content-Type: application/json' \
  -d '{"cmd":"request.get","url":"https://google.com","maxTimeout":10000}'
# expect: 200
```

### Seeding from legacy Markdown files (historical import / disaster recovery)

`SeedFromFiles` is no longer called automatically on startup. Use the seed task
only for initial historical import or recovery from a DB loss when `.md` files
are still on disk:

```bash
docker compose -f /home/rpd-deploy/rpd-vaccum/docker-compose.yml \
  run --rm app \
  ./bin/rpd_reader eval "RpdReader.Release.migrate_and_seed()"
```

### Adding chapters manually

Drop `.md` files into `/home/rpd-deploy/chapters/<series-slug>/` following
the naming convention `chapter-NNNN.md`. The reader reloads from disk on
each request.

### Rotating GHCR_TOKEN

```bash
# Edit .env on server
ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol \
  "sed -i 's/GHCR_TOKEN=.*/GHCR_TOKEN=ghp_NEW_TOKEN/' /home/rpd-deploy/rpd-vaccum/.env"

# Also update the GitHub Actions secret
# echo "ghp_NEW_TOKEN" | gh secret set GHCR_TOKEN --repo Driky/rpd-vaccum

# Restart to pick up new token
ssh ubuntu@driky.lol -p 7777 "sudo systemctl restart rpd-vaccum"
```

> The GHCR_TOKEN in `.env` is used by the systemd unit to `docker login` on
> each service start. Update it on the server only — the CD pipeline uses
> the GitHub Actions secret `GITHUB_TOKEN` (auto-generated) for the push step.
