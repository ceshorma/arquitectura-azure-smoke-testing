---
name: tofu-smoke-testing
description: >-
  Validate candidate architectures cheaply before committing to them, by testing
  OpenTofu/Terraform configurations through an evidence ladder: static checks,
  plan-level assertions, mocked applies, and ephemeral real deployments with live
  smoke/integration probes — all cost-gated, uniquely tagged, and auto-destroyed.
  Use whenever the user wants to smoke test or integration test infrastructure or
  an architecture with terraform/tofu/opentofu; probar/testear/validar una
  arquitectura; levantar infraestructura efímera para pruebas; write .tftest.hcl
  tests; estimate what a test deployment will cost; keep cloud costs low while
  testing infra; or compare architecture candidates with real deployed evidence.
  Trigger even on casual phrasings like "quiero probar esta arquitectura antes de
  comprometernos", "arma un smoke test de este módulo de terraform", or "how do I
  know this design actually works without spending money".
---

# Architecture Smoke Testing with OpenTofu

## Core idea

The goal is **maximum architectural evidence per dollar**. A smoke test proves
*topology and wiring* — does A reach B, do the IAM permissions actually work,
does data flow end to end — not capacity or performance. Capacity is a scaling
knob you can turn later; wiring mistakes are what kill architectures. So:
deploy the **same shape at minimal size**, probe it as deeply as the decision
requires, destroy everything, and report honestly what was and wasn't proven.

Work up this evidence ladder. Each level is cheaper and faster than the next,
so climb only as high as the question demands — many wiring bugs die at L1 for
free before anything touches a cloud account.

| Level | What runs | Cost | Time | What it proves |
|---|---|---|---|---|
| **L0** | `fmt`, `validate`, lint, security scan | $0 | seconds | code coherence, obvious misconfig |
| **L1** | `tofu test` with `command = plan` | $0 | seconds | wiring logic, naming, counts, conditionals, security posture |
| **L2** | `tofu test` with mocked providers (tofu ≥ 1.8) | $0 | seconds | cross-module contracts, value plumbing, no cloud account needed |
| **L3** | ephemeral real apply + live probes | cents–few $ | minutes | IAM in reality, networking, managed-service behavior, health endpoints |
| **L4** | deep integration probes (data paths, event chains, failure paths) | few $ | 10–60 min | end-to-end claims: "a message put here comes out there" |

Two invariants at L3+, no exceptions: **every real apply passes a cost gate
first**, and **every real apply ends with a verified sweep** confirming nothing
survived. `tofu test` auto-destroys what it creates (even on failure), but
destroys can themselves fail — trust, then verify by tag.

## Before starting

Check the toolchain and record what's available:

```bash
tofu version || terraform version   # need ≥ 1.6 for `test`; ≥ 1.8 for mock_provider/override_*
python3 --version                    # for the cost estimator
aws --version || gcloud --version || az --version   # cloud CLI for probes + sweep
```

If only `terraform` exists, everything here works the same (swap the binary);
mocking needs Terraform ≥ 1.7. If the version is < 1.8, skip L2 and say so in
the report rather than silently dropping evidence.

Copy the bundled scripts into the working repo (or run them from the skill
path): `scripts/run_smoke.sh`, `scripts/estimate_cost.py` + `scripts/prices.json`,
`scripts/sweep_orphans.sh`.

## Step 1 — Frame the smoke criteria

"Does this architecture work?" is not testable. Convert it into 3–8 concrete,
falsifiable claims **with the user** before writing any test. Examples of good
claims:

- "The ALB serves the app's `/health` over HTTPS" (reachability)
- "The Lambda's role can read the queue but cannot delete the bucket" (IAM, incl. negative)
- "A message published to SNS lands in the DynamoDB table within 30s" (event chain)
- "The app in the private subnet reaches RDS but has no public ingress" (network posture)

Each claim maps to exactly one assert or probe at some level. Write the claim
list down — it becomes the spine of the final report (claim → level → verdict →
evidence). Also agree on the **budget** (default gate: warn above $0.50/run,
block above $2.00/run without explicit user confirmation) and the **time box**
(default 30 min for L3).

## Step 2 — Make the configuration smoke-testable

Real modules often resist ephemeral testing. Before testing, verify (and patch
if missing) that the root module:

1. **Exposes sizing as variables** (instance types/classes, node counts,
   multi-AZ flags) so a smoke profile can shrink them without editing resources.
2. **Exposes a `name_prefix` (or similar) and a `tags`/`labels` variable**
   applied to everything — this is what makes parallel runs safe and the orphan
   sweep possible.
3. **Gates all destroy-blockers behind variables**: `deletion_protection`,
   `skip_final_snapshot`, `force_destroy` (S3), and any `lifecycle { prevent_destroy }`
   (which cannot be a variable — it must be removed or the resource excluded in
   smoke). A single `prevent_destroy = true` turns your ephemeral test into a
   permanent bill.
4. **Outputs a probe surface**: URLs, hostnames, queue URLs, ARNs, connection
   endpoints. Assertions can only see what the config outputs; if the claim
   needs it, output it.

Then create `smoke.tfvars` from `assets/templates/smoke.tfvars`, using the
minimal-size tables in `references/cost-control.md`. Same topology, smallest
SKUs, single AZ (unless HA *is* the claim under test), protections off.

## Step 3 — L0/L1: free gates

```bash
tofu fmt -check -recursive
tofu init -backend=false     # never touch a real state backend during testing
tofu validate
tflint 2>/dev/null; trivy config . 2>/dev/null   # if installed; report, don't block by default
```

Then write plan-level tests in `tests/smoke_plan.tftest.hcl` (start from
`assets/templates/tests/smoke_plan.tftest.hcl`). Good L1 asserts: resource
counts and references resolve as intended, names carry the prefix, no security
group opens `0.0.0.0/0` on admin ports, conditionals produce the right shape,
`expect_failures` proves invalid inputs are rejected. Syntax details and the
full block reference: `references/tftest-syntax.md`.

Run: `tofu test -filter=tests/smoke_plan.tftest.hcl -var-file=smoke.tfvars`

## Step 4 — L2: mocked applies (tofu ≥ 1.8)

`mock_provider` runs the full apply lifecycle with fabricated values — no
credentials, no cloud, no cost. This is the cheapest way to test **cross-module
value plumbing** (does the ARN produced here actually arrive there?) and to
exercise expensive/slow nodes (EKS, RDS, MSK) without paying for them. Use
`override_resource`/`override_data`/`override_module` to pin realistic values
where mocks are too dumb. Template: `assets/templates/tests/smoke_mock.tftest.hcl`
pattern is included inside the syntax reference.

Be honest about what L2 cannot prove: IAM enforcement, quotas, networking,
provider-side validation. Those live at L3.

## Step 5 — The cost gate (mandatory before any real apply)

```bash
tofu plan -var-file=smoke.tfvars -out=smoke.tfplan
tofu show -json smoke.tfplan > smoke.plan.json
python3 scripts/estimate_cost.py smoke.plan.json --budget-per-hour 1.00 --duration-minutes 30
```

The estimator matches planned resources against a bundled heuristic price table
(order-of-magnitude, on-demand). It exits non-zero if over budget or if it finds
billable-looking resources it can't price — in either case, **stop**: downsize
using `references/cost-control.md`, mock the expensive node instead, or get the
user's explicit go-ahead. Show the user the cost table before applying. Never
apply without having run this, even when "it's obviously tiny".

## Step 6 — L3: ephemeral smoke run

Generate a unique run id and let the orchestrator drive (it handles the id,
timeout, trap-based sweep, and report):

```bash
bash scripts/run_smoke.sh -l 3 -v smoke.tfvars -b 1.00 -m 30
```

Or manually: `RUN_ID="smk-$(date +%y%m%d%H%M)-$RANDOM"`, export it as
`TF_VAR_run_id` / `TF_VAR_name_prefix`, and run
`tofu test -filter=tests/smoke_apply.tftest.hcl -var-file=smoke.tfvars` under
`timeout -s INT -k 300 30m` (SIGINT lets `tofu test` destroy gracefully; the
KILL is a backstop).

Write `tests/smoke_apply.tftest.hcl` from the template. Structure: one `apply`
run deploying the config and asserting on outputs, then probe runs that load
the **helper check modules** (`assets/templates/tests/checks/`). This is the key
mechanic: test files can't declare data sources, but a `run` block can point
`module { source = ... }` at a tiny probe module — an HTTP check, or a generic
command probe that shells out to the cloud CLI — and assert on its outputs,
wired to the deployment via `run.<name>.<output>` references. Inject
`run_id`/`purpose` tags into everything (AWS: provider `default_tags` in the
test file; GCP/Azure: through the module's labels/tags variable).

## Step 7 — L4: deep probes (on request, or when the decision is big)

This is where "as deep as an integration test" happens while everything stays
ephemeral and assert-driven. The catalog in `references/deep-probes.md` covers:
authenticated vs anonymous access, queue round-trips, DB write→read through the
app, S3→Lambda→DynamoDB event chains, **negative IAM probes** (prove the deny),
in-VPC connectivity probes via SSM, TLS/DNS checks, and restart-resilience-lite.
All use the same command-probe module pattern, so teardown stays automatic.
Budget more time (45–60 min) and re-run the cost gate if the probe config adds
resources.

## Step 8 — Verified teardown

`tofu test` destroys in reverse order at the end of each file, even on failure —
but if a destroy fails it only prints the leftovers and moves on. So after every
L3/L4 run (success or not):

```bash
bash scripts/sweep_orphans.sh "$RUN_ID"        # queries the cloud by tag
```

Anything found is a cost leak: destroy it immediately (`-x` flag prints exact
delete commands / guidance) and record it in the report as a teardown defect of
the architecture itself — resources that resist deletion are a real finding.

## Step 9 — Report

End every engagement with a verdict the team can act on. Structure:

```markdown
# Smoke report — <arch name> — <run_id>
## Verdict table
| Claim | Level | Verdict | Evidence |
## Cost
estimated $/h, actual duration, actual estimated spend
## Not proven by this smoke (be explicit)
performance/latency under load, quotas at volume, HA failover (unless probed),
cost at production scale, multi-region behavior
## Teardown
sweep result: clean / leftovers found (list)
```

The "not proven" section is what keeps smoke tests honest — a green smoke run
means the wiring works, not that the architecture is production-ready.

## Hard rules

- No real `apply` without a cost-gate output shown to the user first.
- Everything created carries `run_id` + `purpose=smoke-test` tags and a unique
  name prefix; parallel runs must not collide.
- `init` with `-backend=false`; never against a shared/production state backend.
- Pin one cheap region; single AZ unless HA is the claim under test.
- Sweep after every L3+/L4 run, even green ones.
- Prefer plan/mock evidence when it answers the question; reality is only for
  claims that need reality (IAM, networking, managed-service behavior).
- Time-box every real run with `timeout -s INT`.

## Bundled resources

| File | When to read/use |
|---|---|
| `references/tftest-syntax.md` | Writing any `.tftest.hcl`: blocks, mocks, overrides, run refs, gotchas, version matrix |
| `references/cost-control.md` | Building `smoke.tfvars`: minimal SKUs per cloud, danger list, slow list, budget math, LocalStack, CI cadence |
| `references/deep-probes.md` | L3/L4 probe catalog with copy-adapt snippets |
| `scripts/run_smoke.sh` | Orchestrates L0→L4 with run id, timeout, sweep trap, report |
| `scripts/estimate_cost.py` + `prices.json` | The cost gate (stdlib-only) |
| `scripts/sweep_orphans.sh` | Tag-based leftover detection (AWS/GCP/Azure) |
| `assets/templates/` | `smoke.tfvars`, `tests/smoke_plan.tftest.hcl`, `tests/smoke_apply.tftest.hcl`, `tests/checks/{http,command}` helper modules |
