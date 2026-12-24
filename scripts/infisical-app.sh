#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_DIR"

BACKUP_DIR="../infisical-backups"
BACKUP_INTERVAL_DAYS="30"
BACKUP_KEEP="3"
COMPOSE_FILE="docker-compose.prod.yml"
COMPOSE_OVERRIDE="docker-compose.override.yml"
ENV_FILE=".env"
COMPOSE_PROJECT="infisical"
UPDATE_SYNC_ON_UPDATE="false"

if [ -f "$REPO_DIR/scripts/infisical-app.env" ]; then
  # shellcheck disable=SC1091
  source "$REPO_DIR/scripts/infisical-app.env"
fi

compose_cmd() {
  local args=(-p "$COMPOSE_PROJECT" -f "$COMPOSE_FILE")
  if [ -f "$COMPOSE_OVERRIDE" ]; then
    args+=(-f "$COMPOSE_OVERRIDE")
  fi
  podman compose "${args[@]}" "$@"
}

backup_db() {
  mkdir -p "$BACKUP_DIR"
  local ts dir
  ts="$(date -u +%Y%m%dT%H%M%SZ)"
  dir="${BACKUP_DIR}/infisical-${ts}"
  mkdir -p "$dir"
  umask 077
  if podman ps --format '{{.Names}}' | grep -qx 'infisical-db'; then
    podman exec infisical-db pg_dumpall -U "${POSTGRES_USER:-infisical}" | gzip > "${dir}/pg_dumpall.sql.gz"
  else
    echo "infisical-db is not running; start stack first for pg_dumpall." >&2
    exit 1
  fi
  [ -f "$ENV_FILE" ] && cp "$ENV_FILE" "${dir}/.env"
  [ -f "$COMPOSE_OVERRIDE" ] && cp "$COMPOSE_OVERRIDE" "${dir}/docker-compose.override.yml"
  touch "${dir}/.infisical-backup-complete"
  # Prune old backups
  ls -1dt "${BACKUP_DIR}"/infisical-* 2>/dev/null | tail -n +"$((BACKUP_KEEP + 1))" | xargs -r rm -rf
  echo "Backup complete: ${dir}"
}

cmd="${1:-}"
shift || true

case "$cmd" in
  start)
    compose_cmd up -d
    ;;
  stop)
    compose_cmd stop
    ;;
  down)
    compose_cmd down
    ;;
  status)
    compose_cmd ps
    curl -sS -m 5 http://127.0.0.1:8085/api/status || true
    echo ""
    ;;
  backup)
    if [ "${1:-}" = "--if-due" ]; then
      latest="$(ls -1dt "${BACKUP_DIR}"/infisical-* 2>/dev/null | head -n 1 || true)"
      if [ -n "$latest" ] && [ -f "${latest}/.infisical-backup-complete" ]; then
        age_days=$(( ( $(date +%s) - $(stat -f %m "${latest}/.infisical-backup-complete") ) / 86400 ))
        if [ "$age_days" -lt "$BACKUP_INTERVAL_DAYS" ]; then
          echo "Backup not due (${age_days}d < ${BACKUP_INTERVAL_DAYS}d)."
          exit 0
        fi
      fi
    fi
    backup_db
    ;;
  update)
    backup_db
    if [ "$UPDATE_SYNC_ON_UPDATE" = "true" ]; then
      "$REPO_DIR/scripts/sync-upstream.sh" sync
    fi
    compose_cmd pull
    compose_cmd up -d --force-recreate
    ;;
  schedule-hint)
    echo "Optional monthly LaunchAgent: ~/Library/LaunchAgents/com.infisical.host-backup.plist -> $REPO_DIR/scripts/infisical-app.sh backup --if-due"
    ;;
  *)
    echo "Usage: $0 {start|stop|down|status|backup [--if-due]|update|schedule-hint}"
    exit 1
    ;;
esac
