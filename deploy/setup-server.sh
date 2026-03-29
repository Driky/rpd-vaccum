#!/usr/bin/env bash
# deploy/setup-server.sh — one-command server setup for rpd-vaccum
# Run from the project root on your local machine:
#   ./deploy/setup-server.sh --admin-user ubuntu --server driky.lol --port 7777
set -euo pipefail

# ---------------------------------------------------------------------------
# Colours
# ---------------------------------------------------------------------------
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

ok()   { printf "${GREEN}[OK]${NC}    %s\n" "$*"; }
info() { printf "${YELLOW}[INFO]${NC}  %s\n" "$*"; }
err()  { printf "${RED}[ERROR]${NC} %s\n" "$*" >&2; }

# ---------------------------------------------------------------------------
# Argument parsing
# ---------------------------------------------------------------------------
ADMIN_USER=""
SERVER=""
PORT=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --admin-user) ADMIN_USER="$2"; shift 2 ;;
    --server)     SERVER="$2";     shift 2 ;;
    --port)       PORT="$2";       shift 2 ;;
    *) err "Unknown argument: $1"; exit 1 ;;
  esac
done

if [[ -z "$ADMIN_USER" || -z "$SERVER" || -z "$PORT" ]]; then
  err "Usage: $0 --admin-user <user> --server <host> --port <port>"
  exit 1
fi

# ---------------------------------------------------------------------------
# Step 1 — Prerequisite check
# ---------------------------------------------------------------------------
info "Step 1/8 — Checking local prerequisites"
for cmd in ssh scp ssh-keyscan openssl; do
  if ! command -v "$cmd" &>/dev/null; then
    err "Required command not found: $cmd"
    exit 1
  fi
done
ok "All prerequisites present"

# ---------------------------------------------------------------------------
# Step 2 — Generate deploy SSH key pair
# ---------------------------------------------------------------------------
info "Step 2/8 — Deploy SSH key pair"
DEPLOY_KEY=~/.ssh/rpd_vaccum_deploy
if [[ -f "$DEPLOY_KEY" ]]; then
  info "Key $DEPLOY_KEY already exists — reusing it"
else
  ssh-keygen -t ed25519 -C "rpd-deploy@github-actions" -N "" -f "$DEPLOY_KEY"
  ok "Generated $DEPLOY_KEY"
fi

# ---------------------------------------------------------------------------
# Step 3 — Server-side user + sudoers setup (via admin SSH)
# ---------------------------------------------------------------------------
info "Step 3/8 — Creating rpd-deploy user and sudoers on server"
ssh "${ADMIN_USER}@${SERVER}" -p "${PORT}" "
  set -euo pipefail
  sudo adduser --disabled-password --gecos '' rpd-deploy 2>/dev/null || true
  sudo usermod -aG docker rpd-deploy
  sudo mkdir -p /home/rpd-deploy/.ssh /home/rpd-deploy/rpd-vaccum
  sudo chown rpd-deploy:rpd-deploy /home/rpd-deploy/.ssh /home/rpd-deploy/rpd-vaccum
  sudo chmod 700 /home/rpd-deploy/.ssh
  printf '%s\n%s\n%s\n%s\n%s\n%s\n%s\n' \
    'rpd-deploy ALL=(ALL) NOPASSWD: /bin/systemctl start rpd-vaccum' \
    'rpd-deploy ALL=(ALL) NOPASSWD: /bin/systemctl stop rpd-vaccum' \
    'rpd-deploy ALL=(ALL) NOPASSWD: /bin/systemctl restart rpd-vaccum' \
    'rpd-deploy ALL=(ALL) NOPASSWD: /bin/systemctl status rpd-vaccum' \
    'rpd-deploy ALL=(ALL) NOPASSWD: /bin/cp /tmp/rpd-vaccum.service /etc/systemd/system/rpd-vaccum.service' \
    'rpd-deploy ALL=(ALL) NOPASSWD: /bin/systemctl daemon-reload' \
    'rpd-deploy ALL=(ALL) NOPASSWD: /bin/systemctl enable rpd-vaccum' \
    | sudo tee /etc/sudoers.d/rpd-deploy > /dev/null
  sudo chmod 440 /etc/sudoers.d/rpd-deploy
"
ok "User and sudoers configured"

# ---------------------------------------------------------------------------
# Step 4 — Install deploy public key
# ---------------------------------------------------------------------------
info "Step 4/8 — Installing deploy public key on server"
cat "${DEPLOY_KEY}.pub" | ssh "${ADMIN_USER}@${SERVER}" -p "${PORT}" \
  "sudo tee /home/rpd-deploy/.ssh/authorized_keys > /dev/null && \
   sudo chmod 600 /home/rpd-deploy/.ssh/authorized_keys && \
   sudo chown rpd-deploy:rpd-deploy /home/rpd-deploy/.ssh/authorized_keys"
ok "Public key installed"

# ---------------------------------------------------------------------------
# Step 5 — Prompt for .env values
# ---------------------------------------------------------------------------
info "Step 5/8 — Gathering environment values"

PHX_HOST=""
while [[ -z "$PHX_HOST" ]]; do
  printf "  PHX_HOST (required, e.g. homere.driky.lol): "
  read -r PHX_HOST
done

printf "  HOST_PORT (host port mapping to container 4000) [4001]: "
read -r HOST_PORT
HOST_PORT="${HOST_PORT:-4001}"

GHCR_USER=""
while [[ -z "$GHCR_USER" ]]; do
  printf "  GHCR_USER (GitHub username for GHCR, e.g. driky): "
  read -r GHCR_USER
done

GHCR_TOKEN=""
while [[ -z "$GHCR_TOKEN" ]]; do
  printf "  GHCR_TOKEN (GitHub PAT with read:packages scope): "
  read -rs GHCR_TOKEN
  printf '\n'
done

SECRET_KEY_BASE="$(openssl rand -base64 48)"
ok "Environment values collected (SECRET_KEY_BASE auto-generated)"

# ---------------------------------------------------------------------------
# Step 6 — Create data/chapters dirs and write .env on server
# ---------------------------------------------------------------------------
info "Step 6/8 — Creating server directories and writing .env"

# Create dirs via admin user, then transfer ownership to rpd-deploy (uid/gid 1001
# inside the container maps to whatever uid rpd-deploy has on the host; using
# rpd-deploy ownership is sufficient for docker volume mounts).
ssh "${ADMIN_USER}@${SERVER}" -p "${PORT}" "
  sudo mkdir -p /home/rpd-deploy/data /home/rpd-deploy/chapters
  sudo chown rpd-deploy:rpd-deploy /home/rpd-deploy/data /home/rpd-deploy/chapters
"

printf 'SECRET_KEY_BASE=%s\nDATABASE_PATH=/app/data/rpd_reader.db\nPHX_HOST=%s\nPORT=4000\nHOST_PORT=%s\nGHCR_USER=%s\nGHCR_TOKEN=%s\n' \
  "$SECRET_KEY_BASE" "$PHX_HOST" "$HOST_PORT" "$GHCR_USER" "$GHCR_TOKEN" \
  | ssh -i "$DEPLOY_KEY" -p "${PORT}" "rpd-deploy@${SERVER}" \
      "tee /home/rpd-deploy/rpd-vaccum/.env > /dev/null && chmod 600 /home/rpd-deploy/rpd-vaccum/.env"
ok ".env written with permissions 600"

# ---------------------------------------------------------------------------
# Step 7 — Copy and enable the systemd unit
# ---------------------------------------------------------------------------
info "Step 7/8 — Installing and enabling systemd unit"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scp -P "${PORT}" -i "$DEPLOY_KEY" "${SCRIPT_DIR}/rpd-vaccum.service" \
  "rpd-deploy@${SERVER}:/tmp/rpd-vaccum.service"
ssh -i "$DEPLOY_KEY" -p "${PORT}" "rpd-deploy@${SERVER}" \
  "sudo cp /tmp/rpd-vaccum.service /etc/systemd/system/rpd-vaccum.service && \
   sudo systemctl daemon-reload && \
   sudo systemctl enable rpd-vaccum"
ok "systemd unit installed and enabled"

# ---------------------------------------------------------------------------
# Step 8 — Print GitHub secrets summary
# ---------------------------------------------------------------------------
info "Step 8/8 — Fetching server host key"
HOST_KEY="$(ssh-keyscan -H -p "${PORT}" "${SERVER}" 2>/dev/null)"

printf '\n'
printf '========================================\n'
printf '  GitHub Secrets to configure\n'
printf '  Settings → Secrets and variables → Actions\n'
printf '========================================\n'
printf 'DEPLOY_SSH_KEY     → (private key shown below)\n'
printf 'DEPLOY_HOST_KEY    → (host key shown below)\n'
printf 'DEPLOY_USER        → rpd-deploy\n'
printf 'DEPLOY_HOST        → %s\n' "${SERVER}"
printf 'DEPLOY_PORT        → %s\n' "${PORT}"
printf '========================================\n'
printf '\n--- DEPLOY_SSH_KEY (contents of %s) ---\n' "$DEPLOY_KEY"
cat "$DEPLOY_KEY"
printf '\n--- DEPLOY_HOST_KEY (ssh-keyscan output) ---\n'
printf '%s\n' "$HOST_KEY"
printf '========================================\n'
ok "Setup complete. Configure the secrets above in GitHub and push a commit to trigger CD."
