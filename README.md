# Zero-Downtime Celery Broker Migration: Redis → AWS ElastiCache

[![Tests](https://github.com/Athilaf/redis-to-elasticache-zero-downtime/actions/workflows/ci.yml/badge.svg)](https://github.com/Athilaf/redis-to-elasticache-zero-downtime/actions/workflows/ci.yml)

A phased cutover pattern for moving a Celery broker from self-managed Redis
to AWS ElastiCache **without dropping or double-processing a single
queued task** — plus the Terraform to provision the replacement broker.

## The problem this solves

A Celery broker holds state: queued tasks waiting to run, and sometimes
results waiting to be collected. You can't just point workers at a new
broker and restart everything — whatever was mid-flight on the old one
either gets lost, or (worse, if something briefly reads from both) gets
picked up and executed twice.

## The approach: four phases, each independently safe to pause in

```mermaid
stateDiagram-v2
    [*] --> PARALLEL
    PARALLEL --> CUTOVER: workers switch to\nElastiCache (rolling deploy)
    CUTOVER --> DRAINING: old broker stops\nreceiving new work
    CUTOVER --> PARALLEL: rollback (revert\nenv var, redeploy)
    DRAINING --> DECOMMISSIONED: old broker\nqueue confirmed empty
    DRAINING --> CUTOVER: rollback still possible\n(old broker untouched)
    DECOMMISSIONED --> [*]

    note right of PARALLEL
        ElastiCache is up and reachable.
        Every worker still uses the old
        broker. No traffic on the new one
        yet — this phase only proves
        connectivity.
    end note

    note right of DRAINING
        Nothing new is enqueued on the
        old broker, but it keeps running
        so in-flight work finishes
        normally. Rollback is still a
        revert-and-redeploy away.
    end note
```

The rule that makes this safe: **rollback is always available until
DECOMMISSIONED**, because the old broker is never modified or torn down
before then — only the cutover logic decides which URL new work gets
written to.

### What happens during the cutover window

```mermaid
sequenceDiagram
    participant Old as Old Redis (draining)
    participant W as Celery workers
    participant New as ElastiCache (active)

    Note over Old,New: Phase: CUTOVER
    W->>New: new tasks enqueued here from now on
    Old->>Old: in-flight tasks keep running to completion
    Old-->>W: results from in-flight tasks still delivered
    Note over Old: queue depth monitored —\nnot touched otherwise

    Note over Old,New: Phase: DRAINING
    Old->>Old: queue depth reaches 0
    Note over Old: only now is decommission considered safe
```

## What's in this repository

- **`cutover/cutover.py`** — the phase state machine and the two
  decisions that actually matter: *which broker should new work use right
  now* (`broker_url_for_phase`), and *is it actually safe to tear down the
  old one* (`can_decommission_old_broker` — requires both the right phase
  **and** a confirmed-empty queue; neither signal is trusted alone).
  10 tests in `cutover/tests/`, including the two "this must be rejected"
  cases: skipping the draining phase, and transitioning out of the
  terminal decommissioned state.
- **`terraform/`** — provisions the ElastiCache (Valkey) replacement:
  a replication group with automatic failover, encryption at rest and in
  transit, a dedicated parameter group (explicit `noeviction` policy — a
  task queue must never silently drop a queued job to free memory), and a
  security group scoped to the application's own security group rather
  than an open CIDR range.

## Running the tests yourself

```bash
pip install pytest
pytest cutover/tests -v
```

## What's validated by CI (and what isn't)

`.github/workflows/ci.yml` runs the Python test suite, plus
`terraform fmt -check`, `terraform validate`, `tflint` and `checkov`
against the Terraform — all static, none of it requires an AWS account.
This is a reference implementation to adapt into a real migration's
infrastructure and deployment logic, not a hosted service.

## License

MIT — see `LICENSE`.
