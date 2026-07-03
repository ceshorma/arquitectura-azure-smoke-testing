# tests/smoke_apply.tftest.hcl — L3: ephemeral real deployment + live probes.
#
# Run ONLY through the orchestrator (cost gate + timeout + sweep):
#   bash scripts/run_smoke.sh -l 3 -v smoke.tfvars
#
# Everything created here is destroyed automatically when the file finishes,
# pass or fail. Order runs cheap→expensive so failures short-circuit early.

variables {
  environment = "smoke"
  # run_id / name_prefix arrive via TF_VAR_* from run_smoke.sh
}

provider "aws" {
  region = "us-east-1" # pin ONE cheap region for all smoke runs

  # Tags EVERYTHING this test creates → parallel-safe + sweepable.
  # (AWS-only mechanism; on GCP/Azure plumb labels/tags through module vars.)
  default_tags {
    tags = {
      purpose = "smoke-test"
      run_id  = var.run_id
      ttl     = "1h"
    }
  }
}

# ── 1. Deploy the architecture under test ────────────────────────────────────

run "deploy" {
  command = apply

  # Assert on the probe surface, not just "it applied"
  assert {
    condition     = output.alb_dns_name != ""
    error_message = "No ALB DNS in outputs — entry point missing"
  }

  assert {
    condition     = output.queue_url != ""
    error_message = "No queue URL in outputs — async spine missing"
  }
}

# ── 2. Reachability: wait-until-healthy via command probe ───────────────────
# (curl --retry-all-errors doubles as the boot-wait; no sleeps)

run "health_endpoint_responds" {
  command = apply

  module {
    source = "./tests/checks/command"
  }

  variables {
    script = "code=$(curl -s -o /dev/null -w '%%{http_code}' --retry 20 --retry-delay 6 --retry-all-errors 'http://${run.deploy.alb_dns_name}/health'); printf '{\"code\":\"%s\"}' \"$code\""
  }

  assert {
    condition     = output.result.code == "200"
    error_message = "Health endpoint never became healthy (last HTTP ${output.result.code})"
  }
}

# ── 3. Simple GET probe via the http helper (fine once already healthy) ─────

run "root_serves_content" {
  command = apply

  module {
    source = "./tests/checks/http"
  }

  variables {
    url = "http://${run.deploy.alb_dns_name}/"
  }

  assert {
    condition     = output.status_code == 200
    error_message = "Root returned ${output.status_code}"
  }
}

# ── 4. Deep probe example: queue round-trip (adapt or delete) ───────────────
# More recipes (auth, event chains, negative IAM, in-VPC): references/deep-probes.md

run "queue_message_is_consumed" {
  command = apply

  module {
    source = "./tests/checks/command"
  }

  variables {
    script = <<-EOT
      aws sqs send-message --queue-url '${run.deploy.queue_url}' --message-body "ping-${var.run_id}" >/dev/null
      for i in $(seq 1 30); do
        n=$(aws dynamodb get-item --table-name '${run.deploy.results_table_name}' \
            --key '{"id":{"S":"ping-${var.run_id}"}}' --query 'length(Item)' --output text 2>/dev/null)
        if [ "$n" != "None" ] && [ -n "$n" ]; then printf '{"consumed":"true","after_s":"%s"}' "$((i*2))"; exit 0; fi
        sleep 2
      done
      printf '{"consumed":"false","after_s":"60"}'
    EOT
  }

  assert {
    condition     = output.result.consumed == "true"
    error_message = "Message sent to the queue never reached the results table"
  }
}
