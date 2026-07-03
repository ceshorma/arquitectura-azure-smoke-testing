#!/usr/bin/env bash
# run_smoke.sh — orchestrates the smoke-test evidence ladder (L0 → L4).
#
# Guarantees: unique run id on everything, cost gate before any real apply,
# hard timeout (SIGINT first, so `tofu test` can destroy gracefully), and a
# tag-based orphan sweep after any level that touched the cloud — even on
# failure or Ctrl-C.
#
# Usage:
#   run_smoke.sh [-C dir] [-l max_level 0..4] [-v var-file] \
#                [-b budget_usd_per_hour] [-m timeout_minutes] \
#                [--force-budget] [--skip-sweep] [--strict-lint]
set -uo pipefail

DIR="."
MAX_LEVEL=3
VAR_FILE=""
BUDGET="1.00"
MINUTES="30"
FORCE_BUDGET=0
SKIP_SWEEP=0
STRICT_LINT=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    -C) DIR="$2"; shift 2;;
    -l) MAX_LEVEL="$2"; shift 2;;
    -v) VAR_FILE="$2"; shift 2;;
    -b) BUDGET="$2"; shift 2;;
    -m) MINUTES="$2"; shift 2;;
    --force-budget) FORCE_BUDGET=1; shift;;
    --skip-sweep)   SKIP_SWEEP=1; shift;;
    --strict-lint)  STRICT_LINT=1; shift;;
    *) echo "unknown arg: $1" >&2; exit 1;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"

# ---- toolchain -------------------------------------------------------------
if command -v tofu >/dev/null 2>&1; then TF=tofu
elif command -v terraform >/dev/null 2>&1; then TF=terraform
else echo "FATAL: neither tofu nor terraform on PATH" >&2; exit 1; fi

RUN_ID="smk-$(date +%y%m%d%H%M)-$RANDOM"
export TF_VAR_run_id="$RUN_ID"
export TF_VAR_name_prefix="$RUN_ID"
# (TF_VAR_* for variables the config doesn't declare are silently ignored)

VF_ARGS=(); [[ -n "$VAR_FILE" ]] && VF_ARGS=(-var-file="$VAR_FILE")

REPORT="smoke-report-${RUN_ID}.md"
START_TS=$(date +%s)
declare -A RESULT
TOUCHED_CLOUD=0
EST_HOURLY="n/a"

log()  { printf '\n\033[1;36m== %s ==\033[0m\n' "$*"; }
mark() { RESULT["$1"]="$2"; }

finish() {
  local code=$?
  set +e
  if [[ "$TOUCHED_CLOUD" == "1" && "$SKIP_SWEEP" == "0" ]]; then
    log "SWEEP (run_id=$RUN_ID) — verifying nothing survived"
    bash "$SCRIPT_DIR/sweep_orphans.sh" "$RUN_ID"
    [[ $? -eq 0 ]] && mark sweep "clean" || { mark sweep "LEFTOVERS FOUND — destroy them NOW"; code=1; }
  fi
  local mins=$(( ($(date +%s) - START_TS) / 60 ))
  {
    echo "# Smoke report — run_id: $RUN_ID"
    echo ""
    echo "- Date: $(date -u +%FT%TZ) · Binary: $TF ($($TF version | head -1)) · Duration: ~${mins} min"
    echo "- Budget gate: \$${BUDGET}/h · Estimated: ${EST_HOURLY}/h · Var file: ${VAR_FILE:-none}"
    echo ""
    echo "| Stage | Result |"
    echo "|---|---|"
    for k in L0_fmt L0_validate L0_lint L1_plan_tests L2_mock_tests cost_gate L3_apply_tests L4_deep_tests sweep; do
      [[ -n "${RESULT[$k]:-}" ]] && echo "| $k | ${RESULT[$k]} |"
    done
    echo ""
    echo "_Fill in the claim→verdict table and the 'not proven' section (see SKILL.md Step 9)._"
  } > "$REPORT"
  log "Report: $DIR/$REPORT (exit $code)"
  exit $code
}
trap finish EXIT
trap 'echo "interrupted"; exit 130' INT TERM

run_tests() { # $1 filter file, $2 label
  if [[ ! -f "$1" ]]; then
    mark "$2" "skipped (no $1 — create from skill assets/templates)"; return 0
  fi
  $TF test -filter="$1" "${VF_ARGS[@]}"
  local rc=$?
  [[ $rc -eq 0 ]] && mark "$2" "PASS" || mark "$2" "FAIL"
  return $rc
}

# ---- L0: static ------------------------------------------------------------
log "L0 — fmt / validate / lint"
$TF fmt -check -recursive && mark L0_fmt PASS || { mark L0_fmt "FAIL (run: $TF fmt -recursive)"; exit 1; }
$TF init -backend=false -input=false >/dev/null || { mark L0_validate "FAIL (init)"; exit 1; }
$TF validate && mark L0_validate PASS || { mark L0_validate FAIL; exit 1; }

LINT_MSGS=""
if command -v tflint >/dev/null 2>&1; then tflint || LINT_MSGS+="tflint findings; "; fi
if command -v trivy  >/dev/null 2>&1; then trivy config --quiet . || LINT_MSGS+="trivy findings; "; fi
if [[ -n "$LINT_MSGS" ]]; then
  mark L0_lint "warnings: $LINT_MSGS"
  [[ "$STRICT_LINT" == "1" ]] && exit 1
else
  mark L0_lint "clean (or linters not installed)"
fi
[[ "$MAX_LEVEL" -lt 1 ]] && exit 0

# ---- L1: plan-level asserts (free) ----------------------------------------
log "L1 — plan-level test asserts"
run_tests "tests/smoke_plan.tftest.hcl" L1_plan_tests || exit 1
[[ "$MAX_LEVEL" -lt 2 ]] && exit 0

# ---- L2: mocked applies (free, tofu>=1.8 / terraform>=1.7) -----------------
log "L2 — mocked provider tests"
run_tests "tests/smoke_mock.tftest.hcl" L2_mock_tests || exit 1
[[ "$MAX_LEVEL" -lt 3 ]] && exit 0

# ---- COST GATE (mandatory before reality) ----------------------------------
log "COST GATE — estimating before any real apply"
$TF plan "${VF_ARGS[@]}" -input=false -out=".smoke-${RUN_ID}.tfplan" || { mark cost_gate "FAIL (plan)"; exit 1; }
$TF show -json ".smoke-${RUN_ID}.tfplan" > ".smoke-${RUN_ID}.plan.json"
GATE_OUT=$(python3 "$SCRIPT_DIR/estimate_cost.py" ".smoke-${RUN_ID}.plan.json" \
            --budget-per-hour "$BUDGET" --duration-minutes "$MINUTES"); GATE_RC=$?
echo "$GATE_OUT"
EST_HOURLY=$(echo "$GATE_OUT" | sed -n 's/^Total hourly: *\(\$[0-9.]*\)\/h.*/\1/p')
rm -f ".smoke-${RUN_ID}.tfplan" ".smoke-${RUN_ID}.plan.json"
if [[ $GATE_RC -ne 0 && "$FORCE_BUDGET" != "1" ]]; then
  mark cost_gate "BLOCKED (exit $GATE_RC) — over budget or unpriced resources"
  exit $GATE_RC
fi
mark cost_gate "cleared (${EST_HOURLY:-?}/h ≤ \$${BUDGET}/h$( [[ $GATE_RC -ne 0 ]] && echo ', FORCED' ))"

# ---- L3: ephemeral real smoke ----------------------------------------------
if [[ ! -f tests/smoke_apply.tftest.hcl ]]; then
  mark L3_apply_tests "MISSING tests/smoke_apply.tftest.hcl — create it from the skill's assets/templates"
  exit 1
fi
log "L3 — ephemeral apply + live probes (timeout ${MINUTES}m, run_id=$RUN_ID)"
TOUCHED_CLOUD=1
timeout -s INT -k 300 "${MINUTES}m" $TF test -filter="tests/smoke_apply.tftest.hcl" "${VF_ARGS[@]}"
RC=$?
[[ $RC -eq 124 ]] && mark L3_apply_tests "TIMEOUT after ${MINUTES}m (tofu got SIGINT to self-clean)" \
                  || { [[ $RC -eq 0 ]] && mark L3_apply_tests PASS || mark L3_apply_tests "FAIL ($RC)"; }
[[ $RC -ne 0 ]] && exit $RC
[[ "$MAX_LEVEL" -lt 4 ]] && exit 0

# ---- L4: deep probes ---------------------------------------------------------
if [[ ! -f tests/smoke_deep.tftest.hcl ]]; then
  mark L4_deep_tests "skipped (no tests/smoke_deep.tftest.hcl)"
  exit 0
fi
log "L4 — deep integration probes"
timeout -s INT -k 300 "$((MINUTES * 2))m" $TF test -filter="tests/smoke_deep.tftest.hcl" "${VF_ARGS[@]}"
RC=$?
if [[ $RC -eq 0 ]]; then mark L4_deep_tests PASS
else mark L4_deep_tests "FAIL ($RC)"; exit $RC; fi

exit 0
