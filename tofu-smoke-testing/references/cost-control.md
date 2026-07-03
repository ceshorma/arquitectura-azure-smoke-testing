# Cost control for ephemeral architecture smoke tests

Principle: **topology over capacity**. A smoke deployment must preserve the
*shape* of the architecture — every hop, every trust boundary, every managed
service the design depends on — while shrinking every capacity knob to its
floor. Prices below are approximate on-demand (us-east-1 / comparable regions),
good for gating decisions, not billing. A typical well-built smoke run of a
web-app + DB + queue architecture lands between **$0.05 and $0.50 total**.

## Minimal-SKU tables (the smoke profile)

### AWS

| Component | Smoke choice | ~$/h | Notes |
|---|---|---|---|
| EC2 | `t4g.micro` (arm) / `t3.micro` | 0.008 / 0.010 | topology doesn't care about vCPUs |
| RDS | `db.t4g.micro`, single-AZ, gp3 20GB | 0.016 | `multi_az=false`, `deletion_protection=false`, `skip_final_snapshot=true` |
| ElastiCache | `cache.t4g.micro`, 1 node | 0.016 | no replicas |
| ALB / NLB | (fixed) | 0.023 | fine for an hour; LCU noise ≈ 0 at smoke volume |
| NAT Gateway | 1 gateway total | 0.045 + 0.045/GB | **not** one per AZ; or public subnets if private egress isn't the claim |
| EKS control plane | (fixed) | 0.10 | only when the claim involves EKS wiring (IRSA, ALB controller); otherwise mock/override it |
| Fargate | 0.25 vCPU / 0.5 GB | 0.012 | smallest task size |
| OpenSearch | `t3.small.search`, 1 node | 0.036 | no dedicated masters |
| Lambda, SQS, SNS, EventBridge, DynamoDB (on-demand), S3, API GW | usage-priced | ≈ 0 | pennies at smoke volume — use freely |

### GCP

| Component | Smoke choice | ~$/h |
|---|---|---|
| Compute Engine | `e2-micro` | 0.008 |
| Cloud SQL | `db-f1-micro`, zonal, no HA | 0.011 |
| Cloud Run / Functions / PubSub / Firestore | usage-priced, scale-to-zero | ≈ 0 |
| GKE | mgmt fee 0.10/h/cluster (free-tier credit usually covers one zonal/Autopilot cluster) | 0–0.10 |
| Load balancer forwarding rule | first rule | 0.025 |
| Cloud NAT | 0.044 + data | 0.044 |

### Azure

| Component | Smoke choice | ~$/h |
|---|---|---|
| VM | `Standard_B1s` | 0.010 |
| PostgreSQL/MySQL Flexible | `B1ms`, no HA | 0.017 |
| Container Apps / Functions (consumption) | scale-to-zero | ≈ 0 |
| AKS | free tier control plane | 0 |
| Standard LB | rules | 0.025 |
| NAT Gateway | | 0.045 |
| API Management | **consumption tier only** | per-call | 

## Danger list — never in a smoke run without explicit user sign-off

These either bill brutally per hour or have minimum commitments:

- **Azure Firewall** (~$1.25/h), **API Management Developer+ tiers** (~$0.07–$3/h, slow to create too)
- **Redshift** (provisioned `dc2.large` ~$0.25/h; **serverless** has an 8-RPU
  floor ≈ $3/h while active), **MSK provisioned** (~$0.21/broker/h × ≥2), **Managed Kafka anywhere**
- **Databricks clusters** (DBUs + VMs), **EMR**, **Dataproc** with real node counts
- Anything **GPU**, **FSx**, **Global Accelerator**, **Direct Connect/ExpressRoute/Interconnect**
- **Provisioned IOPS** (io1/io2), provisioned-capacity DynamoDB/Cosmos at high RU/s
- `multi_az = true`, replica counts > 0, autoscaling minimums > 1 — HA flags
  multiply everything and prove nothing about wiring (test HA as an explicit
  L4 claim if it matters)

Strategy for these: `override_resource`/`override_module` them at L2/L3 (test
the wiring *around* them), use their serverless/scale-to-zero variant, or
accept the cost consciously for a tightly time-boxed run.

## Slow-to-provision list (time is cost and feedback pain)

RDS 5–15 min · ElastiCache 10–15 · EKS/GKE cluster 10–20 (AKS 5–10) · MSK
20–40 · CloudFront 5–15 · ACM DNS validation unbounded · OpenSearch 15–25.

Tactics: batch all claims needing the slow resource into **one** apply-file so
you pay creation once; pre-validate everything else at L1/L2 first; for ACM/
CloudFront-dependent claims consider a pre-created long-lived cert/distribution
in a sandbox account, referenced by data source, with everything else ephemeral.

## The smoke profile checklist (`smoke.tfvars`)

Beyond sizes, these settings are what make teardown succeed and re-runs safe:

```
multi_az / high_availability   = false
deletion_protection            = false
skip_final_snapshot            = true      # RDS
force_destroy                  = true      # S3 buckets
backup_retention               = 0/disabled
monitoring / performance insights = off    # some tiers bill for it
name_prefix                    = provided by run id
tags/labels                    = { purpose = "smoke-test", run_id = <run id> }
```

And in code review: no `lifecycle { prevent_destroy = true }` reachable in the
smoke graph.

## Budget math & gates

```
cost_per_run ≈ Σ(hourly_price) × duration_hours  +  usage noise (≈ $0.01–0.05)
```

Defaults enforced by `estimate_cost.py`: **warn > $0.50/run, block > $2.00/run**
(override with `--budget-per-hour` / `--duration-minutes` after the user agrees).
Duration = provisioning time + probe time + destroy time; assume destroy ≈
half of create. When the estimator flags "unknown billable" resources, price
them manually before proceeding — unknown is not free.

## LocalStack (optional L2.5, AWS only)

Pointing provider `endpoints` at LocalStack gives free full-lifecycle runs for
S3/SQS/SNS/DynamoDB/Lambda-style serverless chains — good for iterating on
event-chain *logic* quickly. It is **not evidence** for IAM (barely enforced),
VPC networking, or managed-service fidelity. Never let a green LocalStack run
substitute for the L3 claims list.

## Tagging & sweep mechanics

- AWS: `default_tags` in the test file's provider block tags everything;
  sweep via `resourcegroupstaggingapi get-resources` (note: a few resource
  types don't appear in that API — also read `tofu test`'s destroy output).
- GCP: plumb `labels = { run_id = ... }` through the module; sweep via
  `gcloud asset search-all-resources --query="labels.run_id=..."` (needs the
  Cloud Asset API enabled).
- Azure: plumb `tags`; sweep via `az graph query` (Resource Graph).
- Break-glass for a polluted account: `cloud-nuke` / `aws-nuke` filtered by
  the `purpose=smoke-test` tag — propose only with extreme care and explicit
  user confirmation, in a sandbox account.

## Where smoke tests live in CI

- **Every push**: L0 + L1 (free, fast).
- **PR labeled `smoke` / pre-merge to main**: L3 with the default budget,
  one concurrent run per branch (run id prefix prevents collisions).
- **Nightly or pre-architecture-decision**: L4 catalog.
- A scheduled **janitor job** running `sweep_orphans.sh` against the sandbox
  account with a wildcard run id catches anything any pipeline ever leaked.
- Dedicate a **sandbox account/project/subscription** with a hard billing
  alarm (e.g., $20/day) — the alarm is the last line of defense, not the first.
