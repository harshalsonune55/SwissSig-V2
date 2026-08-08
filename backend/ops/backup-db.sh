#!/usr/bin/env bash
#
# Nightly pg_dump of the SwissSig database, kept on the host with rotation.
#
# Lives in the repo and ships with the deploy, so the box never carries a copy of
# this that nobody can find the source of.
#
# Restore (destructive — replaces the current database):
#   gunzip -c /var/backups/swisssig/swisssig-YYYYmmdd-HHMMSS.sql.gz \
#     | docker exec -i swisssig-postgres-1 psql -U swisssig -d swisssig
#
set -euo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKUP_DIR="/var/backups/swisssig"
KEEP=14
# The root volume is 6.7G. Refuse rather than be the thing that fills it.
MIN_FREE_MB=400

cd "$APP_DIR"

log() { printf '%s  %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }

PGUSER="$(grep -E '^POSTGRES_USER=' .env | cut -d= -f2-)"
PGDB="$(grep -E '^POSTGRES_DB=' .env | cut -d= -f2-)"
: "${PGUSER:?POSTGRES_USER missing from .env}"
: "${PGDB:?POSTGRES_DB missing from .env}"

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

free_mb=$(df -Pm "$BACKUP_DIR" | awk 'NR==2 {print $4}')
if [ "$free_mb" -lt "$MIN_FREE_MB" ]; then
  log "ABORT: only ${free_mb}MB free, need ${MIN_FREE_MB}MB"
  exit 1
fi

stamp="$(date -u +%Y%m%d-%H%M%S)"
target="${BACKUP_DIR}/swisssig-${stamp}.sql.gz"
tmp="${target}.partial"

# Dump to a temporary name first. A backup routine that overwrites or rotates
# before it knows the new dump is good is a way to lose every copy at once.
log "dumping ${PGDB}"
# `< /dev/null` is load-bearing. `docker compose exec -T` still attaches stdin, so
# running this script from a pipe (`... | bash`) hands pg_dump the remainder of the
# script and the rest of it silently never executes.
if ! docker compose -f docker-compose.prod.yml exec -T postgres \
      pg_dump -U "$PGUSER" -d "$PGDB" --clean --if-exists --no-owner --no-privileges \
      < /dev/null \
      | gzip -9 > "$tmp"; then
  log "ABORT: pg_dump failed"
  rm -f "$tmp"
  exit 1
fi

# Verify before trusting it: gzip integrity, a plausible size, and the marker
# every real dump ends with. A truncated dump is worse than no dump, because it
# looks like a backup.
if ! gzip -t "$tmp" 2>/dev/null; then
  log "ABORT: dump is not valid gzip"; rm -f "$tmp"; exit 1
fi
size=$(wc -c < "$tmp")
if [ "$size" -lt 1024 ]; then
  log "ABORT: dump is only ${size} bytes"; rm -f "$tmp"; exit 1
fi
if ! gunzip -c "$tmp" | tail -5 | grep -q "PostgreSQL database dump complete"; then
  log "ABORT: dump has no completion marker — likely truncated"; rm -f "$tmp"; exit 1
fi

mv "$tmp" "$target"
chmod 600 "$target"
log "wrote $(basename "$target") (${size} bytes)"

# Rotate only after a verified success, so a run of failures can never age out
# the last good copy.
mapfile -t stale < <(ls -1t "${BACKUP_DIR}"/swisssig-*.sql.gz 2>/dev/null | tail -n "+$((KEEP + 1))")
for old in "${stale[@]:-}"; do
  [ -n "$old" ] || continue
  rm -f "$old"
  log "rotated out $(basename "$old")"
done

log "done — $(ls -1 "${BACKUP_DIR}"/swisssig-*.sql.gz 2>/dev/null | wc -l | tr -d ' ') backups retained"
