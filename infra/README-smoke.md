# Smoke testing — Codelco purchase-optimization platform (Azure)

OpenTofu module for the architecture in [`../arquitectura.md`](../arquitectura.md),
built to be **smoke-testable** per the `tofu-smoke-testing` skill: same topology,
minimal size, destroyable, uniquely tagged, with a probe surface in outputs. A smoke
test proves **topology and wiring** — not capacity or performance.

## What this module contains

| File | Purpose |
|---|---|
| `providers.tf` | azurerm `~>4` + random; features that purge Key Vault on destroy (clean teardown) |
| `variables.tf` | sizing knobs, `name_prefix`/`tags`/`run_id`, teardown gates, the `allow_public_sql` negative lever |
| `main.tf` | all azurerm resources (see mapping below) |
| `outputs.tf` | probe surface (hostnames, endpoints, queue/container names, RG name) |
| `smoke.tfvars` | the smoke profile — smallest SKUs, protections off |
| `tests/smoke_plan.tftest.hcl` | **L1** free plan-level wiring + security assertions |
| `tests/smoke_apply.tftest.hcl` | **L3** ephemeral apply + live `az`/`curl` probes |
| `tests/checks/{command,http}` | probe helper modules (cloud-agnostic; command shells out to `az`) |

### Architecture → azurerm mapping

Resource Group · VNet + `apps`/`private-endpoints` subnets + NSG · user-assigned
Managed Identity · Log Analytics + Application Insights · Storage account +
`inputs`/`validated`/`outputs` containers · Azure SQL server + database · Service Bus
namespace + `optimization` queue · App Service plan + API & ChatAPI web apps · Static
Web App (frontend) · Functions plan (Y1) + validator Function App · Container Apps
Environment + HiGHS worker Job (Service Bus-triggered) · AI Search · Key Vault (RBAC) +
"Key Vault Secrets User" role for the identity · Azure AI Services account (**Foundry,
best-effort**) · 5 Private Endpoints (blob, sql, keyvault, search, foundry).

## Smoke criteria (the claims this proves)

| # | Claim | Level |
|---|---|---|
| 1 | Sizing/naming/teardown gates are honored (no hardcoded SKU, prefix carried, KV purge off) | L1 |
| 2 | `purpose`/`run_id` tags reach resources → parallel-safe + sweepable | L1 |
| 3 | No NSG rule opens 22/3389 to the Internet; SQL is not public | L1 |
| 4 | The smoke profile rejects public SQL (negative validation) | L1 |
| 5 | The API App Service answers over TLS (platform + TLS wiring) | L3 |
| 6 | Blob storage is not anonymously public | L3 |
| 7 | The `optimization` queue really exists (async spine) | L3 |
| 8 | Azure SQL denies public network access — proven live | L3 |

## Prerequisites

```bash
tofu version        # >= 1.6 (>= 1.8 enables optional L2 mocking)
python3 --version   # cost estimator
az login            # provider auth (see note) + L3 probes + tag sweep
export ARM_SUBSCRIPTION_ID="<your-subscription-guid>"
```

**azurerm needs a subscription for anything past `validate`.** Only `tofu init` +
`tofu validate` (L0) run offline. Because azurerm 4.x requires `subscription_id` and this
module reads `data.azurerm_client_config`, the **L1 `tofu test` (plan)** and the cost gate
already require `az login` + `ARM_SUBSCRIPTION_ID` — they still create nothing and cost
$0, but they authenticate. To run L1 with **zero credentials**, use L2 mocking
(`mock_provider "azurerm"`, tofu ≥ 1.8) instead — see
`../tofu-smoke-testing/references/tftest-syntax.md`.

The L3 apply also needs the deploying principal to hold **Owner** or **User Access
Administrator** (it creates the Key Vault role assignment) — a plain Contributor will
fail that step, which is itself a real finding.

## Running the ladder

All commands run from this `infra/` directory. Skill scripts live one level up.

```bash
# ── L0: static gates (free, fully offline) ──────────────────────────────────
tofu fmt -check -recursive
tofu init -backend=false        # never touch a real state backend while testing
tofu validate

# ── L1: plan-level wiring assertions ($0, but needs az login — see Prereqs) ─
tofu test -filter=tests/smoke_plan.tftest.hcl -var-file=smoke.tfvars

# ── Cost gate: MANDATORY before any real apply ──────────────────────────────
tofu plan -var-file=smoke.tfvars -out=smoke.tfplan
tofu show -json smoke.tfplan > smoke.plan.json
python3 ../tofu-smoke-testing/scripts/estimate_cost.py smoke.plan.json \
  --budget-per-hour 1.00 --duration-minutes 30 --allow-unknown

# ── L3: ephemeral apply + probes (run id, timeout, sweep trap, report) ──────
bash ../tofu-smoke-testing/scripts/run_smoke.sh -l 3 -v smoke.tfvars -b 1.00 -m 30

# ── Verified teardown: tag sweep via Azure Resource Graph (after EVERY L3) ──
bash ../tofu-smoke-testing/scripts/sweep_orphans.sh "<run_id>" -c azure
```

### Cost gate note (expected, not an error)

`azurerm_mssql_database` matches the estimator's "billable" pattern but isn't in its
price table, so the gate flags it as *unpriceable-billable* (exit 3). That's why we pass
`--allow-unknown` — **after showing the cost table** (the skill's explicit go-ahead
path). Azure SQL **Basic** is ~$0.007/h; for a sub-30-min run that's fractions of a cent.

Realistic smoke cost ≈ **< $0.25/h** (App Service B1 ~$0.018 + AI Search basic ~$0.10 +
5 private endpoints ~$0.05 + SQL Basic ~$0.007; Container Apps/Functions/Foundry/Static
Web App scale-to-zero or usage-priced ≈ $0). A 30-min run ≈ **$0.10** — well under the
$0.50 warn / $2.00 block gate. To drop AI Search to $0, set `search_sku = "free"` (but
then remove the search private endpoint — Free tier supports none — and mind the "one
free Search per subscription" limit for parallel runs).

## Not proven by this smoke (state it in the report)

- **End-to-end data flow** (Excel → validator → queue → HiGHS worker → Blob → SQL): the
  apps/validator/worker deploy **without real code/images**, so L3 proves platform,
  network, TLS, queue and container *wiring* — **not** business logic or the queue→worker
  round-trip. That is a future **L4** probe (stub worker image consuming the queue).
- Performance/latency under load, quotas at volume, HA/failover, cost at production
  scale, multi-region behavior.
- **Microsoft Foundry** is modeled best-effort as an Azure AI Services account
  (`azurerm_cognitive_account`, kind `AIServices`) — the platform Foundry builds on,
  which gives a real endpoint. The more literal `azurerm_ai_foundry` +
  `azurerm_ai_foundry_project` resources exist but are heavier/preview-fragile (they need
  their own storage + Key Vault + identity); swap them in if your pinned azurerm supports
  them and you need Foundry-specific objects.
- **Microsoft Entra ID / auth**: intentionally omitted (external IdP). The JWT/RBAC user
  flow is not validated; only the workload **managed identity** (an azurerm resource) is.
- **Service Bus private endpoint**: excluded — it requires the Premium tier (~$0.66/h),
  which blows the smoke budget. Basic gives the queue at ~$0. A prod delta, not a defect.
- Private **DNS zones** for the endpoints are not created; the PEs prove the network
  shape, not cross-endpoint name resolution.

## Report

`run_smoke.sh` writes `smoke-report-<run_id>.md` (claim → level → verdict → evidence).
Keep the "Not proven" section above in it — a green smoke run means the wiring works, not
that the architecture is production-ready.
