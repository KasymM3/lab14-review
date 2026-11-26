#!/usr/bin/env bash
set -euo pipefail

printf '\nhost replication replicator all scram-sha-256\n' >> "$PGDATA/pg_hba.conf"

psql -X -v ON_ERROR_STOP=1 -U postgres <<'SQL'
\set app_password `cat /run/secrets/app_db_password`
\set replication_password `cat /run/secrets/replication_password`
CREATE ROLE app LOGIN PASSWORD :'app_password';
CREATE ROLE replicator LOGIN REPLICATION PASSWORD :'replication_password';
CREATE DATABASE app OWNER app;
\connect app
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
SET ROLE app;
CREATE TABLE notes (
    note_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    body text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
SQL
