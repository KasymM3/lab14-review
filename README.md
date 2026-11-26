# Narxoz Shop · Lab Work 14

Local Alternative for high availability, security and cost optimization. The tested stack runs three independent web containers behind HAProxy, an asynchronous PostgreSQL standby, a continuous writer and a scheduled backup service. The original Practice 14 starter was unavailable, so this repository implements its documented interfaces and starting topology.

## Start on an isolated workstation

Use Bash 5+, Docker with Compose, Git, `curl` and `openssl`. On Windows, run the commands from WSL with Docker Desktop integration. Use this repository from a fresh directory.

```bash
./setup.sh
docker compose --profile backup up -d --build
./watch.sh http://localhost:18080/
```

The HTTP endpoint binds to loopback. Set `LAB_HTTP_PORT` if 18080 is in use. The database stays on the Compose network. `setup.sh` prepares disposable credentials and data directories. `audit.sh` checks a running stack and the current Git history. Never force-add lab credentials to this repository.

```bash
./audit.sh
python3 estimate.py
```

[RUNBOOK.md](RUNBOOK.md) covers promotion, restore and cleanup. [REVIEW.md](REVIEW.md) summarizes the architecture, drill outcomes, risks, decisions and cost. [REPORT.md](REPORT.md) contains the detailed answers and the evidence captured during the drills.
