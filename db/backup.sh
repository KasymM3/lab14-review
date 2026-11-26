#!/usr/bin/env bash
set -euo pipefail

interval=${BACKUP_INTERVAL_SECONDS:-120}
if ! [[ "$interval" =~ ^[1-9][0-9]*$ ]]; then
  echo 'BACKUP_INTERVAL_SECONDS must be a positive integer.' >&2
  exit 1
fi
passfile=$(mktemp)
trap 'rm -f "$passfile"' EXIT
export PGPASSFILE=$passfile PGCONNECT_TIMEOUT=5

while true; do
  start=$(date +%s)
  stamp=$(date -u +%Y%m%dT%H%M%SZ)
  host=$(</config/db_host)
  database=$(</config/db_name)
  printf '*:*:*:app:%s\n' "$(</run/secrets/app_db_password)" > "$passfile"
  temp=$(mktemp /backups/.dump.XXXXXX)
  if pg_dump -w -h "$host" -U app -Fc -f "$temp" "$database" && pg_restore -l "$temp" >/dev/null; then
    name="/backups/app-$stamp.dump"
    mv -- "$temp" "$name"
    printf '%s completed %s from %s/%s (%s bytes)\n' \
      "$(date -u +%FT%TZ)" "${name##*/}" "$host" "$database" "$(stat -c %s "$name")"
    shopt -s nullglob
    dumps=(/backups/app-*.dump)
    if (( ${#dumps[@]} > 5 )); then
      rm -- "${dumps[@]:0:${#dumps[@]}-5}"
    fi
  else
    rm -f -- "$temp"
    printf '%s backup failed for %s/%s\n' "$(date -u +%FT%TZ)" "$host" "$database" >&2
  fi
  remaining=$((interval - ($(date +%s) - start)))
  if (( remaining > 0 )); then
    sleep "$remaining"
  fi
done
