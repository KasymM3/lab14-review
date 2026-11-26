#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"

mkdir -p -m 700 secrets backups
for name in postgres_password app_db_password replication_password; do
  path="secrets/$name.txt"
  if [[ ! -s "$path" ]]; then
    (umask 077 && openssl rand -hex 24 > "$path")
    chmod 644 "$path"
  fi
done
printf 'Lab secret files ready. Keep this disposable directory local.\n'
