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
               /home/rpd-deploy/data /home/rpd-deploy/chapters
  sudo chown -R rpd-deploy:rpd-deploy /home/rpd-deploy/.ssh \
               /home/rpd-deploy/rpd-vaccum
  sudo chown -R 1001:1001 /home/rpd-deploy/data /home/rpd-deploy/chapters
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

> **Note:** `data/` and `chapters/` must be owned by UID 1001 (the container
> user `rpd-reader`). systemd's `User=rpd-deploy` (UID 1004) is irrelevant
> for volume mounts.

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
GHCR_TOKEN="ghp_…"   # classic PAT with read:packages

printf 'SECRET_KEY_BASE=%s\nDATABASE_PATH=/app/data/rpd_reader.db\nPHX_HOST=homere.driky.lol\nPORT=4000\nHOST_PORT=4001\nGHCR_USER=driky\nGHCR_TOKEN=%s\n' \
  "$SECRET_KEY_BASE" "$GHCR_TOKEN" \
  | ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol \
      "tee /home/rpd-deploy/rpd-vaccum/.env > /dev/null && chmod 600 /home/rpd-deploy/rpd-vaccum/.env"
```

### 4 — Copy and enable the systemd unit (as `rpd-deploy`)

```bash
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

### 6 — Trigger first deployment

```bash
git commit --allow-empty -m "chore: trigger first production deployment"
git push
gh run list --repo Driky/rpd-vaccum
```

### 7 — Verify

```bash
ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol \
  "docker inspect --format='{{.State.Running}}' rpd-vaccum"
# expect: true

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
1. CI: format → credo → compile → dialyzer → ecto setup → tests + ruff
2. CD: builds Docker image → pushes to GHCR → syncs service file →
   stop → daemon-reload → start

Monitor: `gh run list --repo Driky/rpd-vaccum`

### Manual restart

```bash
ssh ubuntu@driky.lol -p 7777 "sudo systemctl restart rpd-vaccum"
```

### View service logs

```bash
ssh ubuntu@driky.lol -p 7777 "sudo journalctl -u rpd-vaccum -f --no-pager"
```

### Manual rollback to a specific image SHA

```bash
# Find SHA from GHCR or git log
IMAGE="ghcr.io/driky/rpd-vaccum:<sha>"

ssh -i ~/.ssh/rpd_vaccum_deploy -p 7777 rpd-deploy@driky.lol "
  docker pull $IMAGE
  docker stop rpd-vaccum || true
  docker rm rpd-vaccum || true
  docker run --name rpd-vaccum --rm -d \
    --env-file /home/rpd-deploy/rpd-vaccum/.env \
    -p 4001:4000 \
    -v /home/rpd-deploy/chapters:/app/chapters \
    -v /home/rpd-deploy/data:/app/data \
    $IMAGE
"
```

### Running the scrapper

Scraping is triggered from the `/scrapper` page in the reader UI (login required).
The LiveView opens the scrapper as a subprocess, streams JSONL output, and writes
chapters directly to the SQLite database — no restart needed.

To scrape from the command line (e.g. for testing or automation):

```bash
# Inside running container — has access to /app/data (DB) via ScrapperLive
docker exec rpd-vaccum scrapper scrape <url>
```

**Note:** The one-off `docker run` pattern requires mounting `/app/data` so the
scrapper executable can be found, but chapter DB writes are handled by the reader
process (ScrapperLive), not the scrapper itself. Use `docker exec` for manual runs.

### Seeding from legacy Markdown files (historical import / disaster recovery)

`SeedFromFiles` is no longer called automatically on startup. New chapters are
written to the DB directly by the scrapper JSONL pipeline. Use the seed task
only for initial historical import or recovery from a DB loss when `.md` files
are still on disk:

```bash
docker run --rm \
  --env-file /home/rpd-deploy/rpd-vaccum/.env \
  -v /home/rpd-deploy/data:/app/data \
  -v /home/rpd-deploy/chapters:/app/chapters \
  ghcr.io/driky/rpd-vaccum:latest \
  ./bin/rpd_reader eval "RpdReader.Release.migrate_and_seed()"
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

**Verify reachability from inside the container:**

```bash
sudo docker exec rpd-vaccum \
  curl -s -o /dev/null -w "%{http_code}" \
  http://172.17.0.1:8191/v1 -X POST \
  -H 'Content-Type: application/json' \
  -d '{"cmd":"request.get","url":"https://google.com","maxTimeout":10000}'
# expect: 200
```

**Test scrapper with FlareSolverr:**

```bash
sudo docker exec rpd-vaccum sh -c \
  'FLARESOLVERR_URL=http://172.17.0.1:8191 PYTHONPATH=/app/scrapper/src \
   python3 /app/scrapper/src/scrapper/cli.py scrape <url> 2>&1 | head -20'
```

When `FLARESOLVERR_URL` is set the scrapper prints
`Solving Cloudflare challenge via FlareSolverr…` before starting.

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
gh secret set DEPLOY_HOST --repo Driky/rpd-vaccum <<< "driky.lol"   # no-op, just to verify gh works
# Replace with:
# echo "ghp_NEW_TOKEN" | gh secret set GHCR_TOKEN --repo Driky/rpd-vaccum  # if you have one

# Restart to pick up new token
ssh ubuntu@driky.lol -p 7777 "sudo systemctl restart rpd-vaccum"
```

> The GHCR_TOKEN in `.env` is used by the systemd unit to `docker login` on
> each service start. Update it on the server only — the CD pipeline uses
> the GitHub Actions secret `GITHUB_TOKEN` (auto-generated) for the push step.
