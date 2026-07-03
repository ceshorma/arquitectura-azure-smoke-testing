# `tofu test` — working reference

Everything needed to write `.tftest.hcl` files for smoke testing. Applies to
OpenTofu; Terraform equivalents noted where they differ.

## Version matrix

| Capability | OpenTofu | Terraform |
|---|---|---|
| `tofu test`, `run`, `assert`, `expect_failures`, helper modules | ≥ 1.6 | ≥ 1.6 |
| `mock_provider`, `mock_resource`, `mock_data` | ≥ 1.8 | ≥ 1.7 |
| `override_resource`, `override_data`, `override_module` (file & run level) | ≥ 1.8 | ≥ 1.7 |
| Overrides nested *inside* `mock_provider` blocks | ≥ 1.9 | ≥ 1.7 |
| Test run outputs referenced in test `provider` blocks; remote test module sources | ≥ 1.10 | — |

## File discovery & invocation

- Files: `*.tftest.hcl` (also `*.tofutest.hcl`, which takes precedence over a
  same-named `.tftest.hcl`) in the config directory or in `tests/`.
- Run specific files: `tofu test -filter=tests/smoke_apply.tftest.hcl`
  (repeat the flag for several files).
- Pass variables: `-var 'key=value'`, `-var-file=smoke.tfvars`, or `TF_VAR_*`
  env vars. Env vars for **undeclared** variables are silently ignored (safe to
  export `TF_VAR_run_id` blindly); `-var` for an undeclared variable errors.
- `-verbose` prints the plan/state per run; `-json` for machine-readable output.
- Alternate location: `-test-directory=<dir>`.

## File anatomy

```hcl
# tests/smoke_apply.tftest.hcl

variables {            # file-level defaults, overridable per run
  environment = "smoke"
}

provider "aws" {       # real provider config used by the runs
  region = "us-east-1"
  default_tags {       # AWS-only trick: tag EVERYTHING the test creates
    tags = {
      purpose = "smoke-test"
      run_id  = var.run_id
    }
  }
}

run "deploy" {                      # each run = one plan or apply + asserts
  command = apply                   # `apply` is the default; use `plan` for L1
  variables { instance_type = "t4g.micro" }   # run-level overrides

  assert {
    condition     = output.alb_dns_name != ""
    error_message = "ALB DNS output is empty — LB likely not created"
  }
}
```

Key semantics:

- **State is in-memory, per test file.** Runs within one file execute
  sequentially and share state; separate files are independent.
- **Teardown is automatic**: at the end of each file, everything created is
  destroyed in reverse order of the runs — including when asserts fail or you
  Ctrl-C (SIGINT). If a *destroy itself* fails, the runner prints the leftover
  resource addresses and exits; there is no retained state file to operate on.
  This is exactly why the tag-based sweep exists — always run it after L3+.
- A `command = plan` run costs nothing and creates nothing.

## Assertions

```hcl
assert {
  condition     = aws_security_group.app.ingress[0].cidr_blocks != tolist(["0.0.0.0/0"])
  error_message = "App SG must not be world-open"
}
```

- `condition` can reference resources, data sources, variables, outputs, and
  module outputs **of the configuration under test**, plus all built-in
  functions. Multiple `assert` blocks per run are fine.
- Referencing prior runs: `run.<run_name>.<output_name>` — only **outputs**
  travel between runs, another reason Step 2 of the skill insists on a rich
  probe surface of outputs.
- **You cannot declare data sources or resources inside a test file.** To check
  live behavior (HTTP status, CLI query results), point a run at a helper
  module — see below.

## Helper modules (the probe mechanic)

A `run` block may execute a *different* configuration than the one under test:

```hcl
run "http_health" {
  command = apply                       # applying a data-source-only module creates nothing
  module {
    source = "./tests/checks/http"
  }
  variables {
    url = "http://${run.deploy.alb_dns_name}/health"
  }
  assert {
    condition     = output.status_code == 200
    error_message = "Health endpoint returned ${output.status_code}"
  }
}
```

Inside a module-run, `output.*` refers to the helper module's outputs. Helper
modules can also do **setup** (e.g., create a source S3 object) before the main
deploy run. OpenTofu ≥ 1.10 allows remote sources here; keep probes local and
vendored for reproducibility.

## Negative tests

```hcl
run "rejects_public_db" {
  command = plan
  variables { publicly_accessible = true }
  expect_failures = [ var.publicly_accessible ]   # the validation that must trip
}
```

`expect_failures` targets custom conditions: variable `validation` blocks,
resource `precondition`/`postcondition`, `check` blocks. It does **not** catch
provider-side API errors — proving a real IAM deny requires a live probe (see
`deep-probes.md`).

## Mocks and overrides (L2)

```hcl
mock_provider "aws" {                 # provider is never configured; no creds needed
  mock_data "aws_ami" {
    defaults = { id = "ami-12345" }   # unset computed attrs get generated fake values
  }
}

run "wiring" {
  command = apply                     # full lifecycle, zero cloud calls
  assert {
    condition     = aws_instance.web.ami == "ami-12345"
    error_message = "AMI from data source did not reach the instance"
  }
}
```

Surgical control without mocking a whole provider:

```hcl
override_resource {                   # file level, or inside a run block
  target = aws_iam_role.lambda_exec
  values = { arn = "arn:aws:iam::123456789012:role/fake" }
}
override_data   { target = data.aws_vpc.main  values = { id = "vpc-fake" } }
override_module { target = module.expensive_eks  outputs = { cluster_endpoint = "https://fake" } }
```

Overridden objects are never created — they immediately return the given
values. Limitation: `override_module` must cover every instance of a module
call (no single-instance override on `count`/`for_each` calls). Mixed mode is
the sweet spot for L2/L3 hybrids: real cheap resources + overridden expensive
ones (but remember: an overridden node's IAM/networking is *not* being tested).

## `plan_options`

```hcl
run "refresh_check" {
  command = plan
  plan_options {
    mode    = refresh_only     # or: normal (default)
    refresh = false
    # target = [aws_instance.web]   # narrow the plan if needed
  }
}
```

## Gotchas worth money

- A configured remote backend is ignored by `tofu test` state-wise, but run
  `tofu init -backend=false` anyway so nothing ever locks or reads shared state.
- `prevent_destroy = true` anywhere in the graph breaks automatic teardown —
  it must be stripped or the resource overridden in smoke runs.
- RDS/ALB `deletion_protection`, S3 non-`force_destroy` buckets with objects,
  and Kubernetes finalizers are the classic destroy-failers: gate them via
  variables in the smoke profile (see `cost-control.md`).
- Provider `default_tags` covers AWS only; for GCP/Azure, plumb a
  `labels`/`tags` variable through the module so the sweep can find things.
- Run names cannot contain spaces.
- Asserting on `run.<name>.<output>` of a `command = plan` run works for values
  known at plan time only; anything "known after apply" needs an apply run.
