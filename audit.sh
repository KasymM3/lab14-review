#!/usr/bin/env bash
set -uo pipefail
cd -- "$(dirname -- "$0")"
failed=0

check() {
  local label=$1 actual=$2 expected=$3
  if [[ "$actual" == "$expected" ]]; then
    printf 'PASS  %s [%s]\n' "$label" "$actual"
  else
    printf 'FAIL  %s [expected %s, got %s]\n' "$label" "$expected" "$actual"
    failed=1
  fi
}

db=$(docker compose ps -q db-primary) || exit 1
if [[ -z "$db" ]]; then
  printf 'FAIL  db-primary is unavailable for inspection\n'
  exit 1
fi
ports=$(docker inspect "$db" --format '{{len .HostConfig.PortBindings}}') || exit 1
check 'db-primary host port bindings' "$ports" 0

mapfile -t containers < <(docker compose ps -q)
if (( ${#containers[@]} == 0 )); then
  printf 'FAIL  no running containers to inspect\n'
  exit 1
fi
environments=$(docker inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "${containers[@]}") || exit 1
password_names=$(printf '%s\n' "$environments" | awk -F= '$1 ~ /PASSWORD$/ {print $1}' | sort -u | paste -sd, -)
check 'plaintext password env variable names' "${password_names:-none}" none

for service in $(docker compose config --services | awk '/^web-/'); do
  uid=$(docker compose exec -T "$service" id -u 2>/dev/null) || uid=unavailable
  if [[ "$uid" =~ ^[1-9][0-9]*$ ]]; then
    printf 'PASS  %s is non-root [UID %s]\n' "$service" "$uid"
  else
    printf 'FAIL  %s is non-root [UID %s]\n' "$service" "$uid"
    failed=1
  fi
done

if [[ ! -d .git && ! -f .git ]]; then
  printf 'FAIL  run the Git checks in the lab repository\n'
  exit 1
fi
tracked=$(git ls-files -- .env secrets/ backups/ | wc -l) || exit 1
history=$(git log --all --format='%h' -- .env secrets/ backups/ | wc -l) || exit 1
check 'sensitive paths tracked in Git' "${tracked// /}" 0
check 'commits touching sensitive paths' "${history// /}" 0
exit "$failed"
