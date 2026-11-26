# Lab Work 14 · High Availability, Security and Cost Optimization

**Narxoz Shop | Local Alternative | 26 November 2026**

GitHub repository [lab14-review](https://github.com/KasymM3/lab14-review)

The Practice 14 starter was unavailable. I reconstructed its two-zone Compose topology and documented interfaces, then ran the incidents on Docker Desktop with WSL, HAProxy 3.0 and PostgreSQL 17.12. HTTP 8080 and PostgreSQL 5432 were already occupied on the workstation. The lab used loopback port 18080 for HTTP and, only during the audit fixture, loopback port 15432 for PostgreSQL. AWS costs below are a paper estimate for the Local track.

![Live Narxoz Shop response](evidence/00-live-shop.png)

*The browser captured a live response from the tested HAProxy endpoint at `http://localhost:18080/`.*

## Task 1 · The Audit Nobody Passed

| Finding | Runtime or history evidence | Remediation and rotation |
|---|---|---|
| Database published to the host | `docker compose port db-primary 5432` returned `127.0.0.1:15432`. The runtime had one host binding. | Remove the override and recreate the service. Rotation is needed if the exposure led to credential disclosure. |
| Web container running as root | `docker compose exec -T web-b id -u` returned `0`. | Remove the override and recreate it with UID 10001. A root UID by itself does not disclose a password. |
| Database password in the environment | Docker inspection reported the variable name `DB_PASSWORD`. | Remove the variable and use a mounted file. Rotate the exposed credential. |
| Credentials tracked by Git | `git ls-files -- .env secrets/` listed three credential files. | Destroy the throwaway history, initialise clean Git history and rotate all three seeded passwords. The ignored dotenv file was also removed from disk. |
| Credentials persisted in an old commit | `git log --all --oneline -- .env secrets/` returned the seeded commit. | Remove the throwaway Git metadata and rotate every credential present in the old commit. |

`audit.sh` exited **1** in the seeded configuration and **0** after the fixes. It checks the live port bindings, environment variable names without values, effective web UIDs, the Git index and all reachable Git refs. The fixture used generated credentials and a local-only port. The final Git history, ignored paths and staged content were checked before publication.

![Audit before remediation](evidence/01-audit-before.png)

*The audit and supporting commands identify five failures in the disposable configuration.*

![Audit after remediation](evidence/02-audit-after.png)

*The audit passes after the debug override and throwaway history are removed.*

**Rotation.** Expected no HTTP failures and a possible brief database-unavailable window. The measured repeat returned 77 HTTP results and 0 unavailable results at roughly 0.2-second sample spacing. HTTP-visible downtime was 0.00 s at the probe resolution. The database rejected the previous app password. `ALTER ROLE` preceded updating each mounted file in place. The web process reread the password on each request and needed no restart. The writer cached the old password at startup: 3 failed attempts appeared in the sampled logs before restart restored commits. The replication credentials were rotated and `streaming` was reverified.

![Credential rotation and writer recovery](evidence/03-rotation.png)

*The old credential is rejected, new writes resume after restarting the writer, and the web probe reports the result.*

**Explain.** A private RDS instance in a subnet without a route to the internet has no direct public path even with a permissive security-group rule. Remove the rule to enforce least network privilege across connected or later-routed networks. Restrict PostgreSQL ingress to the application security group. The application should use a dedicated login with only connect, schema usage and required table/sequence privileges. Use a separate migration owner. An RDS master user can manage roles and read, modify or drop substantially more data and database objects than that account. Git preserves earlier revisions and clones. Deleting `.env` from the tip leaves earlier copies readable, so rotation remains necessary.

## Task 2 · The Zone Outage at Registration

Added `web-c` to Compose and the HAProxy backend. HAProxy uses health checks, retry on connection or empty-response failures and redispatch. Each zone was stopped separately and restarted before the next single-zone trial. A fourth trial stopped a, then b, while c continued serving.

| Drill | Expected | Measured via `watch.sh` |
|---|---|---|
| Stop a | b and c serve; 0 failed requests, 0 s | b and c served; 0/8 unavailable; 0.00 s |
| Stop b | a and c serve; 0 failed requests, 0 s | a and c served; 0/10 unavailable; 0.00 s |
| Stop c | a and b serve; 0 failed requests, 0 s | a and b served; 0/10 unavailable; 0.00 s |
| Stop a+b | c serve; 0 failed requests, 0 s | c served; 0/13 unavailable; 0.00 s |

![Single-zone failure and survivors](evidence/04-zones-single.png)

*The three single-zone trials each verify that both surviving zones serve through the same HAProxy ingress.*

![Cumulative failure of zones a and b](evidence/04-zones-cumulative.png)

*After both stops, the twelve confirmation requests reach zone c with `db=ok`.*

| Component | Local copies | Failure effect and decision |
|---|---|---|
| HAProxy ingress | 1 | A proxy failure cuts off healthy web containers. Accepted locally. AWS uses a multi-AZ ALB. |
| Web tier | 3 | Losing any one leaves two running. Fixed in this lab. Losing two leaves one and fails the peak-capacity rule. |
| Database | 1 primary, 1 asynchronous standby | Primary failure briefly interrupts reads/writes while the standby promotes. Fixed for this drill. Rebuild redundancy after promotion. |
| DB address | 1 host file and 1 database-name file | Corruption or a bad edit misroutes every client. Accepted in this single-host lab with checked atomic updates. AWS uses the RDS endpoint and controlled configuration. |
| Writer / backup scheduler | 1 each | Writer outage stops new rows. Backup outage makes the recovery point older. Restart and monitor both services. Accepted locally. |
| Host and Docker network | 1 workstation | Host/engine failure takes down every service. Accepted to run the local lab. |
| Region and backup storage | 1 simulated region, 1 host disk | Site or disk failure can remove the service and all local backups. Accepted here. Production would need a separate recovery location to cover this risk. |

**Explain.** Two zones with one server each leave one server after a zone loss. Three zones with one each leave two. Pre-provisioned capacity avoids relying on instance launches during region-wide contention. The local drill confirms routing and surviving process count. Peak production load remains untested. The third zone adds **$15.53/month** in the AWS model including its web instance, disk, and two public addresses. Three zones with one server each cost **$8.23/month less** than two zones with two servers each and satisfy the same single-zone survival requirement under these rates. HAProxy is the single ingress component on the request path with no second copy.

## Task 3 · The Failover Only Aidar Knows

`failover.sh` monitors the original primary IP from the standby at one-second intervals. After three failures it checks that the old container has stopped, calls `pg_promote`, then atomically changes `config/db_host`. Each measured trial started from fresh PostgreSQL volumes with streaming verified. The two measured repeat runs used an isolated copy of the same stack on loopback port 18081. The writer was briefly paused after the failure to compare pre-failure acknowledgements against the promoted database before new inserts could fill an identifier gap.

| Run | Expected | RTO | Writer IDs present | RPO | User-visible samples |
|---|---|---:|---:|---:|---|
| Run 1 | 3–10 s; 0–1 rows | 3.24 s | 7/7 | 0 | 0 db=DOWN; 0 HTTP/transport failures; 3.02 s slowest |
| Run 2 | 3–10 s; 0–1 rows | 3.30 s | 7/7 | 0 | 0 db=DOWN; 0 HTTP/transport failures; 3.02 s slowest |

RTO uses the Docker stop timestamp and the completion time of the first fresh HTTP probe with `db=ok`. The client sampled about every 0.4 seconds plus response time. A transport timeout can lengthen that interval. RPO is the difference between acknowledged IDs and IDs actually present on the new primary. `pg_is_in_recovery()` returned `f`, and the writer resumed after the comparison.

The expected `db=DOWN` response was absent in both final runs. A request overlapped failover and took 3.024 s and 3.025 s respectively, then returned HTTP 200 with `db=ok`. That delay is consistent with HAProxy's three-second server timeout and retry setting. A sequential probe cannot establish whether a simultaneous client request would have encountered an error.

![Failover run 1](evidence/05-failover-1.png)

*Run 1 records three checks, fencing verification, promotion, repointing and the acknowledged-ID comparison.*

![Failover run 2](evidence/05-failover-2.png)

*Run 2 independently verifies the same automatic recovery path on a newly initialised database.*

![Run 1 user probe](evidence/05-failover-1-probe.png)

*The first successful probe spans approximately three seconds of request latency in run 1.*

![Run 2 user probe](evidence/05-failover-2-probe.png)

*The repeat run records the same slow response and successful HTTP state.*

**Explain.** Ordinary RDS Multi-AZ failover synchronously replicates committed changes to a standby and is designed for zero committed data loss in that failure model. The local standby is asynchronous. It may lose any committed changes that have not reached it, even when both trials lose zero. During a transient partition, promoting a standby while the previous primary remains writable can fork the cluster. A production controller needs quorum and a reliable fence, such as storage write revocation or an out-of-band shutdown. AWS manages the RDS endpoint name and updates the DNS destination on failover. The application must reconnect, respect DNS changes and retry safely with backoff and idempotency.

## Task 4 · The Backup Nobody Has Restored

The writer accumulated rows for ten measured minutes. The backup container ran `pg_dump -Fc` every 120 seconds. It verified each archive could be listed and kept only the five most recent successful dumps. Writes and dump creation were paused for the deletion to establish exact counts, then the dump was restored into a separate database owned by the app. Changing `config/db_name` made the recovery visible without changing the PostgreSQL host. This preserved the deleted database during verification. Cleanup restored the original database name and removed the damaged temporary copy.

| Restore point (UTC) | DELETE committed (UTC) | Before | Restored | RPO | RTO |
|---|---|---:|---:|---:|---:|
| 2026-11-26 14:23:12 | 2026-11-26 14:23:45.653 | 313 rows | 298 rows | 15 rows | 1.70 s (0.028 min) |

Expected: fewer than about 60 rows lost and recovery in under 30 seconds at this data volume. Measured create + restore time was 419 ms. The page returned `db=ok notes=0` immediately after DELETE and then `db=ok notes=298` after repointing. Restore RTO stops at the first HTTP response displaying the restored row count.

![Backups and retention](evidence/06-backup.png)

*Ten measured minutes produce rows and six successful scheduled dumps of which the five most recent remain.*

![Backup restoration](evidence/07-restore.png)

*SQL and HTTP evidence shows the committed deletion, new database restore and recovery visible to the user.*

![End-to-end data recovery probe](evidence/07-restore-probe.png)

*The HTTP probe distinguishes an empty but available database from the restored data.*

**Explain.** High availability replicates the deletion as a valid transaction. PITR instead chooses a target timestamp before the deletion within the retained backup window and replays only the logs up to that point. The handout's one-minute safety margin would deliberately sacrifice writes in that minute, plus any gap to the latest restorable time if relevant. Dumps have a coarser restore-point interval, ordinarily up to about two minutes here, and a failed or slow dump can widen it. In this small run the staged create-and-restore operation took 419 ms. The timed drill also includes the one-second observation hold, cutover and probe delay. For larger databases, speed the import with parallel `pg_restore` and rehearse cutover. RDS `backup_retention_days` controls how far back a restore can go. The backup schedule determines local restore-point spacing. Longer retention may push backup usage above the free allocation at $0.095 per additional GB-month in this model.

## Task 5 · The Bill and the Review

730 hours in `us-east-1`, on-demand, USD, before tax/credits. Assumes one public IPv4 address per web node and per ALB zone, one average ALB LCU, 20 GB RDS gp3, seven days of retention within included backup storage, and 2 GB each of log ingestion and retained storage. Bandwidth over eligible allowances, T3 surplus credits, taxes and support are outside the modeled workload. No NAT gateway is needed for this layout: web targets use public subnets with ingress restricted to the ALB security group. The database stays in private subnets.

| Bill line | Last month | Action and next-month rationale | Next month |
|---|---:|---|---:|
| 1. Web EC2 | $7.59 | Resize to three t3.micro web nodes | $22.78 |
| 2. Attached EBS | $0.80 | Replace gp2 with three 8 GB gp3 boot volumes | $1.92 |
| 3. Unattached EBS | $10.00 | Delete obsolete volume after verifying retention needs | $0.00 |
| 4. Public IPv4 | $7.30 | Release idle EIP. Budget three target and three ALB addresses | $21.90 |
| 5. Unused NAT | $33.75 | Delete obsolete NAT and confirm no dependent routes | $0.00 |
| 6. Load-test RDS | $129.94 | Delete the idle db.m5.large after approved data retention | $0.00 |
| 7. Shop RDS | $15.44 | Keep service and resize to db.t3.micro Multi-AZ, 20 GB gp3 | $30.88 |
| 8. Excess backup storage | $2.85 | Resize excess by expiring obsolete backups. Assume within allocation | $0.00 |
| 9. CloudWatch Logs | $5.30 | Resize ingestion/storage to 2 GB each. Retain operational events | $1.06 |
| New: Application Load Balancer | $0.00 | Add ALB with one average LCU | $22.27 |
| **Total, summed before rounding** | **$212.97** | **$112.17 lower per month** | **$100.80** |

Displayed component amounts are rounded separately, which makes them sum to $100.81. `estimate.py` computes the total from unrounded quantities. Largest savings are the idle RDS ($129.94), unused NAT ($33.75) and unattached EBS ($10.00). Hidden usage includes idle disks and addresses, NAT hourly/data charges, backup overage and log ingestion/retention. Three zones and Multi-AZ improve availability with recurring cost. Removing unused resources and restricting ingress reduce exposure and eliminate idle charges. At a hard $40/month limit, remove unused workloads first. If the limit still applies to production, a one-web/single-AZ DB design without an ALB is about $28.38/month at the same assumptions but gives up zone survival. Keep restricted DB access, credential controls, backups and tested restores.

**Service mapping.** HAProxy → ALB. Web-a/b/c → EC2 in an Auto Scaling group across three AZs. Primary/replica → RDS PostgreSQL Multi-AZ with a managed synchronous standby. Writer → a background worker co-located on the budgeted fleet with singleton coordination. Backup service → RDS automated backups/PITR. Local files → Parameter Store SecureString for credentials and a controlled endpoint parameter. Standard Parameter Store request limits and zero separately billed worker capacity are model assumptions.

![Reproducible monthly estimate](evidence/08-cost.png)

*The estimate script reproduces the exercise bill and the cost of the proposed three-zone AWS architecture.*

AWS rate sources include [EC2 T3](https://aws.amazon.com/ec2/instance-types/t3/), [EBS](https://aws.amazon.com/ebs/general-purpose/), [public IPv4](https://aws.amazon.com/vpc/pricing/), [ALB](https://aws.amazon.com/elasticloadbalancing/pricing/), [CloudWatch](https://aws.amazon.com/cloudwatch/pricing/), [RDS regional price list](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonRDS/current/us-east-1/index.json) (version 20261124233028), [RDS backup allocation](https://aws.amazon.com/rds/faqs/).

## Problems, evidence and cleanup

- Replica bootstrap initially failed because `pg_hba.conf` lacked a network replication rule. I added the SCRAM rule for the `replicator` role and re-created the disposable volumes before collecting results.
- The first rotation probe used an unsupported millisecond date format. I moved to Bash timestamps and repeated the rotation. The report uses the corrected run.
- Initial failover probes paused several seconds resolving the stopped service name. I used the primary's numeric IP and a bounded, one-second polling schedule, then performed two clean repeat runs.
- The automation harness stopped after the retention check when its script was edited during the wait. I ran the restore phase against the existing dataset and recorded its actual restore point and deletion time.
- Screenshots show the commands and outputs captured during execution in a terminal transcript, plus the directly captured browser result. Full probe logs accompany the repository. Credential values are omitted from the transcripts.
- The local cleanup removed the lab containers and volumes, the application image and disposable credential material after measurement. The final Docker and Git checks passed.

![Cleanup verification](evidence/09-cleanup.png)

*Docker confirms removal of lab-owned resources. Git checks show no credential paths in reachable history.*
