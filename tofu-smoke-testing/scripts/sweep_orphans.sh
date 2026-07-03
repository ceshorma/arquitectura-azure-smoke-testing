#!/usr/bin/env bash
# sweep_orphans.sh — verify that nothing tagged with a smoke run id survived.
#
# `tofu test` auto-destroys, but destroys can fail (deletion protection,
# dependency ordering, finalizers). This queries the cloud by tag and exits
# non-zero if anything remains — every hit is an active cost leak AND a
# finding about the architecture's own teardown behavior.
#
# Usage: sweep_orphans.sh <run_id> [-c aws|gcp|azure|all] [-t tag_key]
# Wildcard janitor mode:  sweep by the purpose tag instead:
#   sweep_orphans.sh smoke-test -t purpose
set -uo pipefail

RUN_ID="${1:?usage: sweep_orphans.sh <run_id> [-c cloud] [-t tag_key]}"; shift || true
CLOUD="auto"
TAG_KEY="run_id"
while [[ $# -gt 0 ]]; do
  case "$1" in
    -c) CLOUD="$2"; shift 2;;
    -t) TAG_KEY="$2"; shift 2;;
    *) echo "unknown arg: $1" >&2; exit 1;;
  esac
done

FOUND=0

sweep_aws() {
  command -v aws >/dev/null 2>&1 || return 0
  echo "-- AWS (region ${AWS_REGION:-${AWS_DEFAULT_REGION:-from-config}}, tag $TAG_KEY=$RUN_ID)"
  local out
  out=$(aws resourcegroupstaggingapi get-resources \
          --tag-filters "Key=${TAG_KEY},Values=${RUN_ID}" \
          --query 'ResourceTagMappingList[].ResourceARN' --output text 2>/dev/null | tr '\t' '\n' | sed '/^$/d')
  if [[ -n "$out" ]]; then
    echo "$out" | sed 's/^/   LEFTOVER: /'
    FOUND=1
  else
    echo "   clean"
  fi
  echo "   note: a few AWS types don't appear in the tagging API — also review the"
  echo "   'left the following resources' lines in the tofu test output, if any."
}

sweep_gcp() {
  command -v gcloud >/dev/null 2>&1 || return 0
  echo "-- GCP (labels.${TAG_KEY}=${RUN_ID}; needs Cloud Asset API)"
  local out
  out=$(gcloud asset search-all-resources \
          --query="labels.${TAG_KEY}=${RUN_ID}" \
          --format="value(name)" 2>/dev/null)
  if [[ -n "$out" ]]; then echo "$out" | sed 's/^/   LEFTOVER: /'; FOUND=1; else echo "   clean"; fi
}

sweep_azure() {
  command -v az >/dev/null 2>&1 || return 0
  echo "-- Azure (Resource Graph, tags.${TAG_KEY}=${RUN_ID})"
  local out
  out=$(az graph query -q "Resources | where tags['${TAG_KEY}'] == '${RUN_ID}' | project id" \
          --query 'data[].id' -o tsv 2>/dev/null)
  if [[ -n "$out" ]]; then echo "$out" | sed 's/^/   LEFTOVER: /'; FOUND=1; else echo "   clean"; fi
}

case "$CLOUD" in
  aws)   sweep_aws;;
  gcp)   sweep_gcp;;
  azure) sweep_azure;;
  auto|all) sweep_aws; sweep_gcp; sweep_azure;;
  *) echo "unknown cloud: $CLOUD" >&2; exit 1;;
esac

if [[ "$FOUND" == "1" ]]; then
  cat <<'EOF'

✗ Leftovers found — destroy them NOW (they are billing right now), e.g.:
    aws <service> delete-... / gcloud ... delete / az resource delete --ids ...
  Then record this in the smoke report: resources that resist teardown are a
  real architectural finding (deletion_protection? finalizers? dependencies?).
EOF
  exit 1
fi
echo "✓ Sweep clean — nothing tagged ${TAG_KEY}=${RUN_ID} remains."
exit 0
