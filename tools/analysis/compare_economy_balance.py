#!/usr/bin/env python3
"""Summarize production balance-soak JSONs; missing readings stay null.

Example: python tools/analysis/compare_economy_balance.py tmp/baseline/*.json
Pass --output <file.json> to retain the summaries and matched-seed/day differences.
Money values are native subunits unless a field explicitly ends in _currency.
"""
from __future__ import annotations

import argparse
import glob
import json
from pathlib import Path
from typing import Any

Q16 = 65536
MONEY = 10000
DIMENSIONS = ["survival", "basic", "comfort", "luxury", "income_growth", "savings", "tax", "development"]


def total_column(snapshot: dict, key: str) -> int | None:
    values = snapshot.get(key)
    return sum(values) if isinstance(values, list) else None


def sum_available(values: list[int | None]) -> int | None:
    return sum(values) if values and all(v is not None for v in values) else None


def summarize_cells(cells: list[dict], report: dict | None = None) -> dict[str, Any]:
    cohort_rows: list[dict] = []
    building_totals: dict[str, list] = {}
    stock_by_good: dict[str, int] = {}
    price_by_good: dict[str, list] = {}
    cash_income_daily: list[float | None] = []
    cash_expense_daily: list[float | None] = []
    daily_net_ema: list[int | None] = []
    cash_flow_basis: list[dict] = []
    for cell in cells:
        population = cell.get("population", {})
        pops = population.get("populations", [])
        names = population.get("profession_stable_ids", [])
        professions = population.get("profession_ids", [])
        dims = population.get("satisfaction_dims_by_cohort_q16", [])
        sat = population.get("overall_satisfaction_by_cohort_q16", [])
        money = population.get("funds_by_cohort", [])
        cost = cell.get("attractiveness", {}).get("living_cost_per_capita")
        basis = cell.get("cash_flow_basis", {})
        period = basis.get("period_days")
        # Backfill old v1 captures only in their proven daily N=1 schedule.
        # BuildingSnapshot.period_days mirrors native _epoch_days. A wider or
        # stale cell may have a different elapsed period, so stays unavailable.
        if not period and report and report.get("market_cycle_days") == 1 and population.get("state_day") == report.get("sample_day"):
            period = cell.get("buildings", {}).get("period_days")
            basis = {"period_days": period, "source": "v1_current_N1_epoch_period"}
        cash_flow_basis.append({"cell": cell.get("cell"), **basis})
        income = total_column(population, "epoch_income_by_cohort")
        expense = total_column(population, "epoch_expense_by_cohort")
        cash_income_daily.append(income / period if income is not None and period and period > 0 else None)
        cash_expense_daily.append(expense / period if expense is not None and period and period > 0 else None)
        daily_net_ema.append(total_column(population, "income_ema_by_cohort"))
        for i, people in enumerate(pops):
            if people <= 0:
                continue
            profession = professions[i] if i < len(professions) else None
            cohort_rows.append({
                "population": people,
                "profession": names[profession] if profession is not None and 0 <= profession < len(names) else None,
                "satisfaction": sat[i] if i < len(sat) else None,
                "funds": money[i] if i < len(money) else None,
                "savings_days": money[i] / people / cost if i < len(money) and cost is not None and cost > 0 else None,
                "dimensions": dims[i * 8:(i + 1) * 8] if len(dims) == len(pops) * 8 else None,
            })
        buildings = cell.get("buildings", {})
        for key in ["group_counts", "filled_owner", "last_revenue", "last_input_cost", "last_operating_cost",
                    "last_maintenance_due", "last_maintenance_cost", "last_wages_due", "last_wages_paid",
                    "last_market_receipt", "last_producer_support_receipt", "last_bullion_mint_receipt"]:
            building_totals.setdefault(key, []).append(total_column(buildings, key))
        market = cell.get("market", {})
        ids, prices, stock = market.get("good_ids", []), market.get("price", []), market.get("stock", [])
        for i, good in enumerate(ids):
            if i < len(stock):
                stock_by_good[good] = stock_by_good.get(good, 0) + stock[i]
            if i < len(prices):
                price_by_good.setdefault(good, []).append(prices[i])

    population = sum(row["population"] for row in cohort_rows)

    def weighted(field: str) -> float | None:
        known = [row for row in cohort_rows if row[field] is not None]
        denominator = sum(row["population"] for row in known)
        return sum(row[field] * row["population"] for row in known) / denominator if denominator else None

    dimensions = {}
    for dim, name in enumerate(DIMENSIONS):
        known = [row for row in cohort_rows if row["dimensions"] is not None and row["dimensions"][dim] >= 0]
        denominator = sum(row["population"] for row in known)
        dimensions[name] = {"applicable_population": denominator,
            "score": sum(row["dimensions"][dim] * row["population"] for row in known) / denominator / Q16 if denominator else None,
            "below_50_population": sum(row["population"] for row in known if row["dimensions"][dim] < .5 * Q16),
            "below_90_population": sum(row["population"] for row in known if row["dimensions"][dim] < .9 * Q16)}
    by_profession = {}
    for row in cohort_rows:
        key = row["profession"] or "unknown"
        group = by_profession.setdefault(key, {"population": 0, "funds": 0, "funds_known": True, "satisfaction_weighted": 0,
                                               "satisfaction_population": 0})
        group["population"] += row["population"]
        if row["funds"] is not None:
            group["funds"] += row["funds"]
        else:
            group["funds_known"] = False
        if row["satisfaction"] is not None:
            group["satisfaction_weighted"] += row["population"] * row["satisfaction"]
            group["satisfaction_population"] += row["population"]
    for group in by_profession.values():
        denominator = group.pop("satisfaction_population")
        numerator = group.pop("satisfaction_weighted")
        group["satisfaction"] = numerator / denominator / Q16 if denominator else None
        if not group.pop("funds_known"):
            group["funds"] = None
    mean_sat = weighted("satisfaction")
    income_daily = sum_available(cash_income_daily)
    expense_daily = sum_available(cash_expense_daily)
    return {
        "cell_count": len(cells), "population": population,
        "funds_currency": sum_available([row["funds"] for row in cohort_rows]) / MONEY if cohort_rows and all(row["funds"] is not None for row in cohort_rows) else None,
        "satisfaction": mean_sat / Q16 if mean_sat is not None else None,
        "population_at_least_80_satisfaction": sum(row["population"] for row in cohort_rows if row["satisfaction"] is not None and row["satisfaction"] >= .8 * Q16),
        "population_at_least_90_satisfaction": sum(row["population"] for row in cohort_rows if row["satisfaction"] is not None and row["satisfaction"] >= .9 * Q16),
        "savings_days_population_weighted": weighted("savings_days"),
        "cash_flow_observation": {
            "income_currency_per_day": income_daily / MONEY if income_daily is not None else None,
            "expense_currency_per_day": expense_daily / MONEY if expense_daily is not None else None,
            "net_currency_per_day": (income_daily - expense_daily) / MONEY if income_daily is not None and expense_daily is not None else None,
            "net_income_ema_currency_per_day": sum_available(daily_net_ema) / MONEY if daily_net_ema and all(value is not None for value in daily_net_ema) else None,
            "basis_by_cell": cash_flow_basis,
            "scope": "latest cohort period observations normalized per day; never summed over checkpoint gaps"},
        "dimensions": dimensions, "by_profession": by_profession,
        "buildings": {key: sum_available(values) for key, values in building_totals.items()},
        "goods_stock": stock_by_good,
        "prices": {key: {"min": min(values), "max": max(values)} for key, values in price_by_good.items()},
    }


def summarize(path: Path) -> dict:
    document = json.loads(path.read_text(encoding="utf-8-sig"))
    if document.get("schema") != "economy_balance_soak.v1":
        raise ValueError(f"Not a balance soak: {path}")
    checkpoints = []
    for checkpoint in document["checkpoints"]:
        cells = checkpoint["cells"]
        countries: dict[str, list] = {}
        for cell in cells:
            country = cell.get("country", {})
            countries.setdefault(country.get("country_id", str(cell["country_handle"])), []).append(cell)
        checkpoints.append({"day": checkpoint["driver_day"], "coverage_ok": checkpoint["coverage_ok"],
            "all_owned": summarize_cells(cells, checkpoint.get("report")),
            "countries": {key: summarize_cells(values, checkpoint.get("report")) for key, values in countries.items()}})
    # Period flows are counted once per committed epoch. Do not sum repeated
    # reports if a later harness permits a cycle to span several driver days.
    epochs = {row["epoch_id"]: row for row in document["daily_reports"] if "epoch_id" in row}
    flow_fields = ["explicit_money_mint", "explicit_money_burn", "bullion_money_issued", "producer_support_money_issued",
                   "births", "deaths", "maintenance_goods_consumed", "maintenance_unmet", "building_wages_paid", "building_wages_unpaid"]
    return {"path": str(path.resolve()), "seed": document["seed"], "ok": document["ok"],
        "label": document.get("label"), "worker_mode": document.get("worker_mode"),
        "cadence": document.get("cadence"), "source_identity": document.get("source_identity"),
        "opening_cash_per_person": document.get("opening_cash_per_person"),
        "gold_issue_value": document.get("gold_issue_value"), "silver_issue_value": document.get("silver_issue_value"),
        "completed_days": document["completed_days"], "output_efficiency_q16": document["output_efficiency_q16"],
        "flow_epoch_count": len(epochs),
        "cumulative_global_flows": {key: sum_available([row.get(key) for row in epochs.values()]) for key in flow_fields},
        "checkpoints": checkpoints}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", nargs="+", help="balance JSON paths or glob patterns")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    paths = list(dict.fromkeys(Path(match) for pattern in args.inputs for match in sorted(glob.glob(pattern))))
    if not paths:
        parser.error("No input JSONs matched")
    summaries = [summarize(path) for path in paths]
    for summary in summaries:
        print(f"{summary['path']} seed={summary['seed']} efficiency={summary['output_efficiency_q16']/Q16:.3f} ok={summary['ok']}")
        for checkpoint in summary["checkpoints"]:
            row = checkpoint["all_owned"]
            sat = f"{row['satisfaction']:.3f}" if row["satisfaction"] is not None else "unavailable"
            days = f"{row['savings_days_population_weighted']:.1f}" if row["savings_days_population_weighted"] is not None else "unavailable"
            print(f"  day={checkpoint['day']} pop={row['population']} sat={sat} savings_days={days} coverage={checkpoint['coverage_ok']}")
    differences = []
    for index, earlier in enumerate(summaries):
        for later in summaries[index + 1:]:
            if earlier["seed"] != later["seed"]:
                continue
            later_by_day = {row["day"]: row for row in later["checkpoints"]}
            for checkpoint in earlier["checkpoints"]:
                match = later_by_day.get(checkpoint["day"])
                if match is None:
                    continue
                differences.append({"before": earlier["path"], "after": later["path"], "seed": earlier["seed"], "day": checkpoint["day"],
                    "after_minus_before": {key: match["all_owned"][key] - checkpoint["all_owned"][key]
                        if match["all_owned"][key] is not None and checkpoint["all_owned"][key] is not None else None
                        for key in ["population", "satisfaction", "funds_currency", "savings_days_population_weighted"]}})
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps({"runs": summaries, "matched_seed_day_differences": differences}, ensure_ascii=False, indent=2), encoding="utf-8")
    return 0 if all(summary["ok"] for summary in summaries) else 1


if __name__ == "__main__":
    raise SystemExit(main())
