#!/usr/bin/env bash
#
# Deploy the backend to a host by copying source, then rebuilding in place.
#
#   scripts/deploy-backend.sh <host> <ssh-key> [ssh-user]
#
# There is deliberately no git on the server. The box used to be a git checkout,
# which meant any fix applied directly on it was one `git pull` away from being
# silently reverted — that happened twice. The source of truth is this repo; the
# server just receives files, and records which commit produced them.
set -euo pipefail

HOST="${1:?usage: deploy-backend.sh <host> <ssh-key> [ssh-user]}"
KEY="${2:?usage: deploy-backend.sh <host> <ssh-key> [ssh-user]}"
USER="${3:-ubuntu}"

# Must not change. Compose derives its project name from the directory name, and
# that name is what binds the running stack to its volumes (swisssig_pgdata and
# friends). Deploying to a different path would silently start a fresh project
# with empty volumes, and the database would appear to have been wiped.
REMOTE_DIR="/home/${USER}/SwissSig"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

# A dirty tree would make the recorded commit a lie about what was shipped.
if [ -n "$(git status --porcelain -- backend)" ]; then
  echo "ABORT: backend/ has uncommitted changes. Commit them so the deployed commit is accurate." >&2
  git status --short -- backend >&2
  exit 1
fi

SHA="$(git rev-parse HEAD)"
SUBJECT="$(git log -1 --format=%s)"
echo "==> deploying ${SHA:0:7} (\"$SUBJECT\") to ${USER}@${HOST}:${REMOTE_DIR}"

SSH=(ssh -i "$KEY" -o BatchMode=yes -o StrictHostKeyChecking=accept-new "${USER}@${HOST}")

# --delete keeps the server from accumulating files this repo no longer has,
# including the stale .git that used to make it a checkout. .env is excluded so
# it is neither copied up nor deleted: each host owns its own secrets.
#
# Note there is no --exclude for .git. An exclude would also shield it from
# --delete, which is what left the first deploy still a git checkout. backend/
# has no .git of its own, so --delete is what removes the server's.
echo "==> syncing source"
rsync -az --delete \
  --rsync-path="sudo rsync" \
  --exclude='.env' \
  --exclude='node_modules/' \
  --exclude='dist/' \
  -e "ssh -i $KEY -o BatchMode=yes -o StrictHostKeyChecking=accept-new" \
  backend/ "${USER}@${HOST}:${REMOTE_DIR}/"

# Belt and braces: if a host was previously a checkout, make sure it is not one
# now. A leftover .git is a loaded gun — `git pull` would revert this deploy.
"${SSH[@]}" "sudo rm -rf ${REMOTE_DIR}/.git && echo '    server is not a git checkout'"

# Piped rather than interpolated into the remote command: a commit subject
# containing an apostrophe ("server's") broke the remote shell's quoting and
# aborted a deploy midway.
echo "==> recording deployed commit"
printf '%s\n%s\n%s\n' "$SHA" "$SUBJECT" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  | "${SSH[@]}" "sudo tee ${REMOTE_DIR}/DEPLOYED_COMMIT >/dev/null"

echo "==> verifying .env survived"
"${SSH[@]}" "sudo test -s ${REMOTE_DIR}/.env && echo '    .env present' || { echo '    ABORT: .env missing'; exit 1; }"

echo "==> rebuilding"
"${SSH[@]}" "cd ${REMOTE_DIR} && sudo docker compose -f docker-compose.prod.yml up -d --build 2>&1 | tail -6"

# Installed by the deploy rather than by hand, so a rebuilt host cannot end up
# running without backups, and the schedule lives in version control.
echo "==> installing nightly backup cron"
"${SSH[@]}" "sudo chmod +x ${REMOTE_DIR}/ops/backup-db.sh && \
  printf '%s\n' '15 3 * * * root ${REMOTE_DIR}/ops/backup-db.sh >> /var/log/swisssig-backup.log 2>&1' \
  | sudo tee /etc/cron.d/swisssig-backup >/dev/null && \
  sudo chmod 644 /etc/cron.d/swisssig-backup && echo '    03:15 UTC daily -> /var/backups/swisssig'"

echo "==> build cache prune (this box has a small root volume)"
"${SSH[@]}" "sudo docker builder prune -af 2>&1 | tail -1; df -h / | tail -1"

DOMAIN="$("${SSH[@]}" "sudo grep -E '^API_DOMAIN=' ${REMOTE_DIR}/.env | cut -d= -f2-" | tr -d '\r')"
echo "==> health (https://${DOMAIN}/health)"
for _ in $(seq 1 10); do
  code=$(curl -s -m 8 -o /dev/null -w '%{http_code}' "https://${DOMAIN}/health" || true)
  [ "$code" = "200" ] && { echo "    /health 200 — deployed ${SHA:0:7}"; exit 0; }
  sleep 4
done
echo "    WARNING: /health did not return 200 — check: ssh -i $KEY ${USER}@${HOST} 'cd ${REMOTE_DIR} && sudo docker compose -f docker-compose.prod.yml logs api | tail -30'" >&2
exit 1
