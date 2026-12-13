#!/usr/bin/env python3
"""Compare actual fiscal receipts, rolling totals and treasury cash across a cold load."""
import argparse
import json
from pathlib import Path
import tempfile
from check_golden_determinism import difference, records
from run_regression_checks import run_check

def projection(trace):
    native, = [row["result"] for row in trace if row["stage"] == "native_production_methods"]
    if (not native["trace"] or native["ok"] is not True or native["money_delta"] != 0
            or native["construction_bridge"] is not True
            or [row["day"] for row in native["continuation"]] != list(range(1, 9))
            or not all(row["conserved"] is True for row in native["continuation"])):
        raise ValueError("missing or invalid native pay continuation")
    for key, size in (("checks", 8), ("deferred_checks", 6)):
        if len(native[key]) != size or not all(val is True for val in native[key].values()):
            raise ValueError(f"incomplete native {key}")
    # Compare all money/receipt rows, not diagnostic report timing.
    daily = [dict(row, report={k: v for k, v in row["report"].items()
                              if k not in ("capture_ms", "day_ms", "maintenance_ms")})
             for row in trace if row["stage"] == "actual_deferred_bridge"]
    if [row["day"] for row in daily] != list(range(14)):
        raise ValueError("missing daily cache control")
    transactions = [row for row in trace if row["stage"] not in ("actual_deferred_bridge", "native_production_methods")]
    if not transactions or transactions[0]["stage"] != "opening" or transactions[-1]["stage"] != "return:applied":
        raise ValueError("incomplete country transactions")
    return dict(native=native["trace"], continuation=native["continuation"], transactions=transactions,
                checks=native["checks"], deferred_checks=native["deferred_checks"], daily=daily)


def world_projection(traces, restored):
    if len(traces) != 1 or not isinstance(traces[0], dict):
        raise ValueError("expected one world fiscal trace")
    world = traces[0].copy()
    if world.pop("restored", None) is not restored:
        raise ValueError("wrong checkpoint path")
    daily = world["daily"]
    if world["checkpoint"] != 56 or len(daily) != 71:
        raise ValueError("incomplete world fiscal trace")
    bills = world["construction"]
    if (len(bills) != 1 or bills[0]["day"] != 10 or bills[0]["id"] <= 0
            or bills[0]["cash"] <= 0 or bills[0]["goods"] <= 0):
        raise ValueError("missing or duplicate construction expense")
    totals = [0, 0, 0]
    for day, row in enumerate(daily, 1):
        pay, purchase, upkeep = row["paid"]
        if (row["day"] != day or type(row["cash"]) is not int
                or any(type(n) is not int or n < 0 for n in row["paid"])):
            raise ValueError(f"invalid payment D{day}")
        if row.get("idle") is True:
            if (any(row["paid"]) or "orders" in row or "wages" in row
                    or any(any(prev["paid"]) for prev in daily[max(0, day - 31):day - 1])):
                raise ValueError(f"idle day has settlements D{day}")
        else:
            if pay != row["wages"] or purchase + upkeep != row["orders"] or row["goods"] < 0:
                raise ValueError(f"unmatched terminal payment D{day}")
            window = daily[max(0, day - 30):day]
            if row["window"] != [sum(prev["paid"][i] for prev in window) for i in range(3)]:
                raise ValueError(f"wrong rolling expense D{day}")
        for i, amount in enumerate(row["paid"]):
            totals[i] += amount
    if totals != world["paid"] or min(totals) <= 0:
        raise ValueError("missing or inconsistent military expense category")
    return world


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--military-fiscal-probe", type=Path, required=True)
    parser.add_argument("--log-dir", type=Path, required=True)
    args = parser.parse_args()
    args.log_dir.mkdir(parents=True, exist_ok=False)
    reference = None
    results = []
    for mode in ("continuous", "restored"):
        env = {"PK_MILITARY_CHECKPOINT": "1" if mode == "restored" else "0"}
        errors = []
        actual = None
        with tempfile.TemporaryDirectory(prefix="keynes-fiscal-") as saves:
            env["PK_SAVE_DIR"] = saves
            for name, script, args_tail in (
                (mode, "military_fiscal_semantics_test", ["--", "--native-probe=" + str(args.military_fiscal_probe.resolve())]),
                (mode + "_world", "military_world_fiscal_test", []),
            ):
                if not run_check(args.godot, name, ["--script", f"res://tests/runtime/{script}.gd", *args_tail],
                                 args.log_dir, env):
                    errors.append(f"{name} failed; see {name}.log")
        try:
            def trace(suffix, prefix):
                return records((args.log_dir / (mode + suffix + ".log")).read_text(encoding="utf-8").splitlines(), prefix)
            native, = trace("", "MILITARY_FISCAL_TRACE=")
            actual = projection(native)
            actual["world"] = world_projection(trace("_world", "MILITARY_WORLD_FISCAL="), mode == "restored")
        except (ValueError, TypeError, KeyError, AttributeError) as error:
            errors.append(f"invalid fiscal evidence: {error}")
        if reference is None: reference = actual
        diff = difference(reference, actual)
        valid = not errors and actual is not None and diff is None
        results.append(dict(mode=mode, valid=valid, errors=errors,
                            first_difference=diff, actual=actual))
        (args.log_dir / "summary.json").write_text(json.dumps(results, indent=2) + "\n")
        print(f"{mode}: valid={valid}; first_difference={diff}", flush=True)
        if not valid: return 1
    return 0
if __name__ == "__main__": raise SystemExit(main())
