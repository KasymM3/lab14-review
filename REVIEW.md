# Narxoz Shop · Engineering review

**Local Alternative | 26 November 2026**

The shop kept responding when any one web zone stopped. The database was promoted twice and the acknowledgement sets matched in both instances. A logical backup was restored after an accidental deletion. The estimate for the equivalent three-zone AWS deployment is **$100.80/month** versus the **$212.97** exercise bill.

## Current architecture

```mermaid
flowchart LR
    U[Users] --> LB[HAProxy · loopback 18080]
    LB --> A[web-a]
    LB --> B[web-b]
    LB --> C[web-c]
    A --> P[PostgreSQL primary]
    B --> P
    C --> P
    W[Writer] --> P
    P -->|asynchronous WAL| R[PostgreSQL standby]
    F[failover.sh] -->|checks, promotes, repoints| R
    F --> H[DB host file]
    H -.-> A & B & C & W
    P --> D[Backup every 2 min]
    D --> S[Last 5 dumps]
```

One Docker host provides all three simulated zones. The application and writer also read the selected database name from `config/db_name`. In the AWS estimate, HAProxy becomes ALB, the web containers become EC2/ASG targets, PostgreSQL becomes RDS Multi-AZ, and the local backup service becomes RDS automated backups/PITR.

## Game-day results

| Drill | Expected | Measured |
|---|---|---|
| Stop a | b and c serve; 0 failed requests, 0 s | b and c served; 0/8 unavailable; 0.00 s |
| Stop b | a and c serve; 0 failed requests, 0 s | a and c served; 0/10 unavailable; 0.00 s |
| Stop c | a and b serve; 0 failed requests, 0 s | a and b served; 0/10 unavailable; 0.00 s |
| Stop a+b | c serve; 0 failed requests, 0 s | c served; 0/13 unavailable; 0.00 s |
| DB failover 1 | 3–10 s, 0–1 unreplicated commits | 3.24 s; 0 missing rows; 0 db=DOWN; 0 HTTP/transport failures; 3.02 s slowest |
| DB failover 2 | 3–10 s, 0–1 unreplicated commits | 3.30 s; 0 missing rows; 0 db=DOWN; 0 HTTP/transport failures; 3.02 s slowest |
| Restore after DELETE | Under 30 s. Fewer than about 60 rows lost | 1.70 s; 15 of 313 rows lost; 298 restored |

## Audit output

### Before

```text
FAIL  db-primary host port bindings [expected 0, got 1]
FAIL  plaintext password env variable names [expected none, got DB_PASSWORD]
PASS  web-a is non-root [UID 10001]
FAIL  web-b is non-root [UID 0]
FAIL  sensitive paths tracked in Git [expected 0, got 3]
FAIL  commits touching sensitive paths [expected 0, got 1]
audit exit status: 1
```

### After

```text
PASS  db-primary host port bindings [0]
PASS  plaintext password env variable names [none]
PASS  web-a is non-root [UID 10001]
PASS  web-b is non-root [UID 10001]
PASS  sensitive paths tracked in Git [0]
PASS  commits touching sensitive paths [0]
audit exit status: 0
```

After rotation, 0 of 77 web requests were unavailable. The stale writer credential caused 3 visible failed attempts, followed by successful writes after restart. The original credentials were rotated and the deliberately unsafe Git history was discarded before publication.

## Cost

The original bill was **$212.97/month**. The new estimate is **$100.80/month**, a saving of **$112.17**. The three largest reductions are deleting the unused load-test RDS instance ($129.94), unused NAT gateway ($33.75) and unattached EBS volume ($10.00). The new estimate pays for three web nodes, six public IPv4 addresses, a multi-zone ALB and a Multi-AZ RDS instance. It assumes 730 hours, one average ALB LCU and backup usage within the RDS allocation. See [REPORT.md](REPORT.md) for all nine original bill lines, the added ALB line and rates.

## Architecture decision records

| Decision | Alternatives | Trade-off | Estimated cost |
|---|---|---|---|
| Use three zones with one web node each | Two zones × one node. Two zones × two nodes | Two remain running after losing any one zone. Lower overprovisioning than four nodes. A two-zone loss leaves one node. | $15.53 above two × one and $8.23 below two × two per month. |
| Use streaming standby locally and RDS Multi-AZ in AWS | Single primary, self-managed asynchronous DB replica | Local promotion is testable and can lose unshipped commits. AWS uses synchronous standby and managed endpoint failover. | $15.44/month more than the modeled Single-AZ RDS deployment. |
| Use periodic dumps locally and PITR in AWS | Async standby alone, or infrequent manual snapshots | Historical data is recoverable after a legitimate DELETE. Dumps have coarser recovery points. PITR requires a separate restore and cutover. | $0 incremental RDS backup storage in the modeled allocation and $0.095 per extra GB-month. |
| Remove the unused NAT gateway | Keep NAT. Private subnets with required endpoints | Save fixed and data processing costs. Restrict ingress to web targets from the ALB. Keep database subnets private. | Remove $33.75/month from the exercise bill. Public IPv4 is accounted for separately. |

## Accepted risks

The workstation, HAProxy ingress and host backup disk have no independent failover because this is a single-host lab. Losing the host can remove every simulated zone and the local dumps. The endpoint files, writer and backup scheduler are single components. Operators verify endpoint edits and check backup freshness. Local asynchronous replication leaves a nonzero possible RPO. The Docker stop check protects the controlled drill. Production requires fencing across hosts and a procedure to rebuild a standby after promotion. No regional disaster recovery is modeled. See [RUNBOOK.md](RUNBOOK.md) for recovery steps and [REPORT.md](REPORT.md) for the SPOF list and measurements.
