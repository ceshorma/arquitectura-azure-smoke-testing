# tests/checks/command — universal probe adapter for `tofu test` run blocks.
#
# Runs any shell command and exposes its result to assert blocks. Contract:
#   * the command MUST print exactly one flat JSON object of STRING values
#     to stdout, e.g. printf '{"status":"ok","after_s":"12"}'
#   * non-zero exit fails the test run (stderr shown in the error)
#   * keep probes idempotent; if a probe must write, write only to resources
#     tagged with the current run_id
#
# Recipes: tofu-smoke-testing/references/deep-probes.md

terraform {
  required_providers {
    external = {
      source  = "hashicorp/external"
      version = ">= 2.3"
    }
  }
}

variable "script" {
  type        = string
  description = "Shell command(s) to run via bash -c; must emit a flat JSON object of strings on stdout"
}

variable "query" {
  type        = map(string)
  default     = {}
  description = "Optional key/values passed to the program as JSON on stdin (external data source convention)"
}

data "external" "probe" {
  program = ["bash", "-c", var.script]
  query   = var.query
}

output "result" {
  # A map(string) — assert on fields: output.result.status == "ok"
  value = data.external.probe.result
}
