#!/usr/bin/env python3
"""
estimate_cost.py — the cost gate for ephemeral smoke tests.

Parses `tofu show -json <planfile>` output, matches planned resources against a
heuristic price table (prices.json), and blocks over-budget or unpriceable runs.

Usage:
    tofu plan -var-file=smoke.tfvars -out=smoke.tfplan
    tofu show -json smoke.tfplan > smoke.plan.json
    python3 estimate_cost.py smoke.plan.json [--budget-per-hour 1.00]
                             [--duration-minutes 30] [--prices prices.json]
                             [--allow-unknown]

Exit codes:  0 within budget · 2 over budget · 3 unknown billable resources
             (without --allow-unknown) · 1 input errors

Honesty note: prices are order-of-magnitude on-demand approximations for
gating, not billing. Usage-priced services (S3/SQS/Lambda...) count as ~$0 at
smoke volume, which is realistic for minutes-long runs.
"""
import argparse
import json
import re
import sys
from pathlib import Path


def load(path):
    try:
        return json.loads(Path(path).read_text())
    except Exception as e:  # noqa: BLE001
        sys.exit(f"error: cannot read {path}: {e}")


def walk_resources(module):
    """Yield resource dicts from planned_values, recursing into child modules.
    planned_values already expands count/for_each into concrete instances."""
    for r in module.get("resources", []):
        yield r
    for child in module.get("child_modules", []):
        yield from walk_resources(child)


def dig(values, dotted):
    """Fetch nested attr like 'settings.0.tier' from a values dict."""
    cur = values
    for part in dotted.split("."):
        if isinstance(cur, list):
            try:
                cur = cur[int(part)]
            except (ValueError, IndexError):
                return None
        elif isinstance(cur, dict):
            cur = cur.get(part)
        else:
            return None
        if cur is None:
            return None
    return cur


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("plan_json")
    ap.add_argument("--budget-per-hour", type=float, default=1.00)
    ap.add_argument("--duration-minutes", type=float, default=30)
    ap.add_argument("--prices", default=str(Path(__file__).parent / "prices.json"))
    ap.add_argument("--allow-unknown", action="store_true",
                    help="don't fail on billable-looking resources missing from the table")
    args = ap.parse_args()

    plan = load(args.plan_json)
    table = load(args.prices)

    hourly_rules = {r["type"]: r for r in table["hourly"]}
    free_types = set(table["usage_priced_free_at_smoke_volume"])
    unknown_pat = re.compile("|".join(table["unknown_billable_patterns"]))

    root = plan.get("planned_values", {}).get("root_module", {})
    rows, unknowns = [], []
    total_hourly = 0.0

    for res in walk_resources(root):
        if res.get("mode") != "managed":
            continue
        rtype, addr = res.get("type", ""), res.get("address", "")
        values = res.get("values") or {}

        if rtype in hourly_rules:
            rule = hourly_rules[rtype]
            size = dig(values, rule["size_attr"]) if rule.get("size_attr") else None
            price = rule["prices"].get(size, rule.get("default", 0.0)) if size else rule.get("default", 0.0)
            if size and size in rule.get("prices", {}):
                note = ""
            elif rule.get("size_attr"):
                note = rule.get("note", "default price — size not in table, verify")
            else:
                note = rule.get("note", "flat rate")
            if rule.get("multiplier_attr") and values.get(rule["multiplier_attr"]):
                price *= rule.get("multiplier", 1)
                note = (note + " " if note else "") + f"×{rule.get('multiplier')} ({rule['multiplier_attr']})"
            total_hourly += price
            rows.append((addr, rtype, size or "-", price, note))
        elif rtype in free_types:
            rows.append((addr, rtype, "-", 0.0, "usage-priced ≈ $0 at smoke volume"))
        elif unknown_pat.search(rtype):
            unknowns.append((addr, rtype))
        # anything else (SGs, IAM, subnets, outputs...) is free plumbing

    duration_h = args.duration_minutes / 60.0
    total_run = total_hourly * duration_h

    print(f"\n== Smoke cost estimate ({args.plan_json}) ==")
    print("(heuristic on-demand prices — gate-quality, not a bill)\n")
    print(f"{'ADDRESS':50.50} {'TYPE':32.32} {'SIZE':18.18} {'$/H':>7}  NOTE")
    for addr, rtype, size, price, note in sorted(rows, key=lambda r: -r[3]):
        print(f"{addr:50.50} {rtype:32.32} {size:18.18} {price:7.4f}  {note}")

    print(f"\nTotal hourly: ${total_hourly:.4f}/h")
    print(f"Estimated for {args.duration_minutes:.0f} min: ${total_run:.4f}")
    print(f"Budget:                  ${args.budget_per_hour:.2f}/h  "
          f"(≈ ${args.budget_per_hour * duration_h:.2f} for this run)")

    status = 0
    if unknowns:
        print(f"\n⚠ {len(unknowns)} billable-looking resource(s) NOT in the price table — unknown is not free:")
        for addr, rtype in unknowns:
            print(f"   - {addr} ({rtype})")
        if not args.allow_unknown:
            print("   Price them manually, add them to prices.json, or rerun with --allow-unknown.")
            status = max(status, 3)

    if total_hourly > args.budget_per_hour:
        print(f"\n✗ OVER BUDGET: ${total_hourly:.4f}/h > ${args.budget_per_hour:.2f}/h — "
              f"downsize (references/cost-control.md), mock the expensive node, or raise the "
              f"budget with the user's explicit OK.")
        status = max(status, 2)
    elif status == 0:
        print("\n✓ Within budget — cleared to apply.")

    sys.exit(status)


if __name__ == "__main__":
    main()
