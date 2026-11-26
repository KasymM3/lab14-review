# Narxoz Shop operations runbook

## Check steady state

```bash
docker compose ps
curl -fsS http://localhost:18080/
docker compose exec -T db-primary psql -XAt -U postgres \
  -c 'SELECT state, sync_state FROM pg_stat_replication;'
docker compose logs --tail 5 writer
bash audit.sh
```

Healthy pages show `db=ok` and a note count. The original primary reports `streaming|async` and the writer reports new `WRITTEN` IDs. Web liveness uses `/healthz` independently from database health so users can still see the database state while it recovers.

## Handle loss of the primary

Run `./failover.sh` before a planned lab drill and `./watch.sh` in a second terminal. The controller probes the primary's initial IP from the standby at one-second intervals, caps each probe at 0.9 seconds and counts consecutive failures. After three failures it checks that the old primary container is stopped, waits for PostgreSQL to promote the standby, then updates `config/db_host` atomically. A failed promotion leaves the endpoint on the old primary for human intervention.

People handling recovery must keep the old primary stopped and prevent any restart until it is safely a standby. A Docker state check limits this lab drill to a stopped container. A real deployment needs a fence durable across monitors and hosts, for example a quorum-backed lease and a storage or power fence before promotion. If Docker says the old primary is still running, investigate the partition and establish that fence first.

```bash
cat config/db_host
docker compose exec -T db-replica psql -XAt -U postgres \
  -c 'SELECT pg_is_in_recovery();'
curl -fsS http://localhost:18080/
docker compose logs --tail 5 writer
```

Expect `db-replica`, `f`, `db=ok` and continued writes. Check that writer acknowledgements recorded before the failure are present on the promoted database. RTO runs from failure to the first successful end-to-end probe. RPO is the number of acknowledged rows missing. Preserve the old data volume for investigation and rejoin from a new base backup of the promoted database, or use `pg_rewind` only if its prerequisites and divergence checks are satisfied. Restore redundancy before calling the incident closed. In a routine RDS Multi-AZ failover, the RDS service replaces or reconfigures the standby. The application owner still verifies DNS resolution, retries, consistency and monitoring.

## Restore a logical backup after accidental deletion

Confirm the last archive before the deletion using `docker compose logs backup` and `pg_restore --list`. Stop writes and pause the backup service while choosing the recovery point. Preserve the live database for investigation. The following restores as the application owner while retaining the original database for validation.

```bash
docker compose stop writer backup
docker compose exec -T db-primary createdb -U postgres -O app app_restored
docker compose exec -T db-primary pg_restore -U postgres --role app \
  --no-owner --exit-on-error -d app_restored < backups/app-YYYYMMDDTHHMMSSZ.dump
docker compose exec -T db-primary psql -XAt -U postgres -d app_restored \
  -c 'SELECT count(*) FROM notes;'
printf 'app_restored\n' > config/.db_name.next
chmod 644 config/.db_name.next
mv config/.db_name.next config/db_name
curl -fsS http://localhost:18080/
```

On Linux, a root-owned dump can also be streamed from the stopped service's mounted directory with `docker compose run --rm -T --no-deps --entrypoint cat backup /backups/app-YYYYMMDDTHHMMSSZ.dump`. Pipe that command to `docker compose exec -T db-primary pg_restore` with the arguments above. After validation, use a maintenance window to rename the damaged database and the recovered database and restore `config/db_name` to `app`. Restart the writer and backups and check both logs. Substitute the active database service in the commands if failover previously changed `config/db_host`. Retain the original or a snapshot while investigating the incident.

## Reset a disposable drill or clean up

These commands remove this lab's volumes and data. Preserve evidence first and run from the lab directory. Restore `config/db_host` to `db-primary` and `config/db_name` to `app` before any fresh drill.

```bash
docker compose --profile backup down -v
docker image rm lab14ha-web
docker ps -a --filter label=com.docker.compose.project=lab14ha
docker volume ls --filter label=com.docker.compose.project=lab14ha
```

Remove disposable local fixtures and keep any retained dumps and secrets out of Git. If a password rotates while the shop is running, the web processes take the new file contents on the next request. Restart the writer so it reopens the file. Verify actual page behavior and successful writes.
