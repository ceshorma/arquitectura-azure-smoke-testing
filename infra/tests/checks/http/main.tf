# tests/checks/http — probe helper module for `tofu test` run blocks.
# Data-source-only: applying it creates nothing and costs nothing.
#
# Caveat: the retry below covers CONNECTION failures only; an HTTP 500 is a
# "successful" fetch whose status you assert on. For wait-until-healthy
# semantics use ../command with `curl --retry --retry-all-errors`.

terraform {
  required_providers {
    http = {
      source  = "hashicorp/http"
      version = ">= 3.4"
    }
  }
}

variable "url" {
  type        = string
  description = "URL to probe"
}

variable "request_headers" {
  type        = map(string)
  default     = {}
  description = "Optional headers, e.g. Authorization"
}

variable "retry_attempts" {
  type    = number
  default = 10
}

variable "retry_min_delay_ms" {
  type    = number
  default = 3000
}

variable "insecure" {
  type        = bool
  default     = false
  description = "Skip TLS verification (self-signed smoke certs)"
}

data "http" "probe" {
  url             = var.url
  request_headers = var.request_headers
  insecure        = var.insecure

  retry {
    attempts     = var.retry_attempts
    min_delay_ms = var.retry_min_delay_ms
  }
}

output "status_code" {
  value = data.http.probe.status_code
}

output "body" {
  value = data.http.probe.response_body
}

output "headers" {
  value = data.http.probe.response_headers
}
