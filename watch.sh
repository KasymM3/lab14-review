#!/usr/bin/env bash
set -euo pipefail

url=${1:-http://localhost:18080/}
duration=${WATCH_SECONDS:-0}
interval=${WATCH_INTERVAL:-0.5}
started=$(date +%s)
printf 'completed_utc\tstarted_ms\tcompleted_ms\thttp\tpage\n'
while (( duration == 0 || $(date +%s) - started < duration )); do
  before=$(date +%s%3N)
  response=$(curl -sS --max-time 4 -w '\n%{http_code}' "$url" 2>/dev/null) || response=$'transport error\n000'
  after=$(date +%s%3N)
  http=${response##*$'\n'}
  page=${response%$'\n'*}
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date -u -d "@$((after / 1000)).$(printf '%03d' "$((after % 1000))")" +%H:%M:%S.%3NZ)" "$before" "$after" "$http" "${page%%$'\n'*}"
  sleep "$interval"
done
