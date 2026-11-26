#!/usr/bin/env bash
set -euo pipefail
export TZ=UTC

url=${1:-http://localhost:18080/}
duration=${WATCH_SECONDS:-0}
interval=${WATCH_INTERVAL:-0.5}
started=$(date +%s)
printf 'completed_utc\tstarted_ms\tcompleted_ms\thttp\tpage\n'
milliseconds() {
  local now=$EPOCHREALTIME fraction
  fraction=${now#*.}
  printf '%s%s' "${now%.*}" "${fraction:0:3}"
}
while (( duration == 0 || $(date +%s) - started < duration )); do
  before=$(milliseconds)
  response=$(curl -sS --max-time 4 -w '\n%{http_code}' "$url" 2>/dev/null) || response=$'transport error\n000'
  after=$(milliseconds)
  http=${response##*$'\n'}
  page=${response%$'\n'*}
  printf '%(%H:%M:%S)T.%03dZ\t%s\t%s\t%s\t%s\n' "$((after / 1000))" "$((after % 1000))" "$before" "$after" "$http" "${page%%$'\n'*}"
  sleep "$interval"
done
