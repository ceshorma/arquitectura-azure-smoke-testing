# Deep probe catalog — integration depth inside `tofu test`

How to get integration-test depth while everything remains declarative,
assert-driven, and auto-destroyed. Two helper modules power all of this
(bundled in `assets/templates/tests/checks/`):

- **`checks/http`** — wraps the `hashicorp/http` data source with retries.
  Note: its `retry` only covers connection failures; an HTTP 500 is a
  "successful" fetch whose status you assert on. For *wait-until-healthy*
  semantics, use the command probe with `curl --retry --retry-all-errors`.
- **`checks/command`** — wraps the `hashicorp/external` data source. Runs any
  shell command that prints a **flat JSON object of string values** to stdout;
  non-zero exit fails the run. This is the universal adapter: cloud CLIs,
  `psql`, `curl`, custom scripts — anything becomes assertable.

Contract for command probes (keep every probe idempotent and read-only where
possible; when a probe must write, write only to resources tagged with the run id):

```bash
# must end with something like:
printf '{"status":"%s","latency_ms":"%s"}' "$STATUS" "$MS"
```

Wiring pattern (used by all recipes below):

```hcl
run "probe_x" {
  command = apply                       # data-source-only module: creates nothing
  module { source = "./tests/checks/command" }
  variables {
    script = "…command using ${run.deploy.some_output}…"
  }
  assert {
    condition     = output.result.status == "ok"
    error_message = "Probe X failed: ${jsonencode(output.result)}"
  }
}
```

---

## 1. Reachability & health (the baseline L3 probe)

Claim: "the entry point serves the app."

```hcl
run "health" {
  command = apply
  module { source = "./tests/checks/command" }
  variables {
    # note the %%{ — a literal %{ must be escaped in HCL strings
    script = "code=$(curl -s -o /dev/null -w '%%{http_code}' --retry 20 --retry-delay 5 --retry-all-errors 'https://${run.deploy.alb_dns_name}/health'); printf '{\"code\":\"%s\"}' \"$code\""
  }
  assert {
    condition     = output.result.code == "200"
    error_message = "Health endpoint never became healthy (last code ${output.result.code})"
  }
}
```

The retry loop doubles as the "wait for boot" mechanism — no `sleep` hacks.

## 2. Auth posture (positive + negative)

Claim: "the API requires auth." Two probes, both must pass:

- anonymous request → assert code is `401`/`403` (**the deny is the test**)
- authenticated request (token minted in-script: `aws sts`, `gcloud auth
  print-identity-token`, `az account get-access-token`) → assert `200`

A design that only passes the positive probe is untested against its main risk.

## 3. Queue round-trip

Claim: "producers reach consumers through the queue, with working IAM."

```hcl
script = <<-EOT
  aws sqs send-message --queue-url '${run.deploy.queue_url}' --message-body "ping-${var.run_id}" >/dev/null
  for i in $(seq 1 30); do
    n=$(aws dynamodb get-item --table-name '${run.deploy.results_table}' \
        --key '{"id":{"S":"ping-${var.run_id}"}}' --query 'length(Item)' --output text 2>/dev/null)
    [ "$n" != "None" ] && [ -n "$n" ] && { printf '{"consumed":"true","after_s":"%s"}' "$i"; exit 0; }
    sleep 2
  done
  printf '{"consumed":"false","after_s":"60"}'
EOT
```

Assert `output.result.consumed == "true"`. This one probe validates the queue,
the event source mapping, the consumer's execution role, and the consumer code
path — the densest evidence per second in the catalog.

## 4. Data path through the app (not around it)

Claim: "the app can persist and read back." `POST /items` then `GET /items/<id>`
via curl — hitting the DB directly would prove your laptop's connectivity, not
the app's security-group path, credentials, and migrations. Always probe
through the same door production traffic will use.

## 5. Event chain (e.g., S3 → Lambda → DynamoDB)

Claim: "an object landing in the bucket produces a record." Upload a uniquely
named object (`smoke-${run_id}.json`), poll the destination with a bounded
loop, assert arrival + optionally transform correctness by comparing fields.
Chain probes are the closest `tofu test` gets to a true end-to-end integration
test; put one per architectural "spine".

## 6. Negative IAM probes (prove the deny)

Claim: "the app role cannot X." `expect_failures` can't see provider/API
denials, so probe it live: assume the app's role (`aws sts assume-role`) and
attempt the forbidden action; the probe emits `{"denied":"true"}` only if the
API returned AccessDenied. Least-privilege claims without deny-probes are
aspirations, not tests.

```bash
out=$(aws s3 rm "s3://${bucket}/protected.txt" 2>&1) && printf '{"denied":"false"}' \
  || { echo "$out" | grep -q 'AccessDenied' && printf '{"denied":"true"}' || printf '{"denied":"error"}'; }
```

## 7. In-network probes (private connectivity)

Claim: "the private service is reachable from inside, and only from inside."
From outside: assert the connection *fails* (curl `--max-time 5`, expect
non-zero). From inside: run the check on a deployed instance via
`aws ssm send-command` (or `gcloud compute ssh --command`, `az vm run-command`)
and parse the output. SSM needs no open SSH port — which is itself the posture
you want to prove.

## 8. TLS / DNS correctness

`curl -vI` + `openssl s_client` in a command probe: assert certificate CN/SAN
matches, protocol ≥ TLS1.2, redirect http→https happens. Cheap, catches the
classic "works on the IP, dies on the domain" class of wiring bugs.

## 9. Restart-resilience-lite (L4)

Claim: "the orchestrator heals a killed task." Kill one unit
(`aws ecs stop-task`, `kubectl delete pod`), then run the health probe with a
generous retry window and assert recovery + (optionally) that downtime stayed
under N seconds by timestamping in-script. This is *not* a chaos test — it's
the minimum evidence that self-healing wiring (target group health checks,
deployment controllers) is actually connected.

---

## Composing a probe file

Order runs from cheap to expensive so failures short-circuit early: deploy →
health → auth → data path → chains → negative IAM → resilience. Give every run
a name that reads as the claim (`run "sns_message_reaches_dynamo"`), because
run names are what the report and CI logs show. If probes need extra fixture
resources (a results table, a canary object), create them in the *main* smoke
config guarded by `var.enable_smoke_fixtures` — they'll ride the same automatic
teardown.

## What deep probes still don't prove

Load behavior, latency under concurrency, quota ceilings, cost at scale,
regional failover (unless explicitly probed), data durability. List these
verbatim in the report's "not proven" section so a green smoke is never
mistaken for production readiness.
