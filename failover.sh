#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"

log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%S.%3NZ)" "$*"; }

if [[ $(<config/db_host) != db-primary ]]; then
  log 'Refusing to run: the configured target is already away from db-primary.'
  exit 1
fi
primary=$(docker compose ps -aq db-primary)
if [[ -z "$primary" ]]; then
  log 'Refusing to run without an identifiable local primary container.'
  exit 1
fi

log 'watching db-primary'
fails=0
while true; do
  if docker compose exec -T db-replica pg_isready -h db-primary -t 1 -q; then
    fails=0
  else
    ((fails+=1))
    log "primary check failed ($fails/3)"
  fi
  if (( fails >= 3 )); then
    if [[ $(docker inspect "$primary" --format '{{.State.Running}}') != false ]]; then
      log 'Promotion blocked: the old primary is still running. Fence it first.'
      exit 1
    fi
    log 'old primary confirmed stopped; requesting promotion'
    result=$(docker compose exec -T db-replica psql -XAt -v ON_ERROR_STOP=1 \
      -U postgres -d postgres -c 'SELECT pg_promote(true, 30)')
    if [[ "$result" != t ]]; then
      log 'Promotion failed; the DB address was not changed.'
      exit 1
    fi
    log 'replica promoted'
    path=$(mktemp config/.db_host.XXXXXX)
    trap 'rm -f "$path"' EXIT
    printf 'db-replica\n' > "$path"
    chmod 644 "$path"
    mv -f "$path" config/db_host
    log 'config/db_host now points to db-replica'
    break
  fi
  sleep 1
done
