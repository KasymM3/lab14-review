#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"

log() {
  local now=$EPOCHREALTIME fraction
  fraction=${now#*.}
  TZ=UTC printf '%(%Y-%m-%dT%H:%M:%S)T.%sZ %s\n' "${now%.*}" "${fraction:0:3}" "$*"
}

if [[ $(<config/db_host) != db-primary ]]; then
  log 'Refusing to run: the configured target is already away from db-primary.'
  exit 1
fi
primary=$(docker compose ps -aq db-primary)
if [[ -z "$primary" ]]; then
  log 'Refusing to run without an identifiable local primary container.'
  exit 1
fi
primary_address=$(docker inspect "$primary" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')
if [[ -z "$primary_address" ]]; then
  log 'Start this controller while the primary is running and has a network address.'
  exit 1
fi

microseconds() {
  local now=$EPOCHREALTIME
  printf '%s%s' "${now%.*}" "${now#*.}"
}

log 'watching db-primary'
fails=0
while true; do
  started=$(microseconds)
  if timeout 0.9s docker compose exec -T db-replica pg_isready -h "$primary_address" -t 1 -q; then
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
  remaining=$((1000000 - ($(microseconds) - started)))
  if (( remaining > 0 )); then
    sleep "$(printf '%d.%06d' "$((remaining / 1000000))" "$((remaining % 1000000))")"
  fi
done
