#!/usr/bin/env bash
set -euo pipefail

mkdir -p "$PGDATA"
chmod 700 "$PGDATA"
chown postgres:postgres "$PGDATA"
if [[ ! -f "$PGDATA/PG_VERSION" ]]; then
  passfile=$(mktemp)
  trap 'rm -f "$passfile"' EXIT
  printf 'db-primary:5432:replication:replicator:%s\n' "$(cat /run/secrets/replication_password)" > "$passfile"
  chown postgres:postgres "$passfile"
  gosu postgres env PGPASSFILE="$passfile" pg_basebackup \
    -h db-primary -U replicator -D "$PGDATA" -X stream -R -w
  install -m 600 -o postgres -g postgres "$passfile" "$PGDATA/replication.pgpass"
  printf "primary_conninfo = 'host=db-primary port=5432 user=replicator passfile=%s/replication.pgpass'\n" "$PGDATA" \
    >> "$PGDATA/postgresql.auto.conf"
  rm -f "$passfile"
  trap - EXIT
fi
exec gosu postgres postgres
