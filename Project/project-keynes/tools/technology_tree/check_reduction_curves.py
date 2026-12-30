"""Audit the eleven era checkpoints and the frozen pre-rebalance unlock graph."""
import hashlib
import json
import math
from pathlib import Path

NETWORK = Path(__file__).resolve().parents[2] / "data/technology/technology_network.json"
# 2986a103f: freeze every discovery condition, route, prerequisite, signal,
# milestone, content binding and application. Only numerical effects may differ.
BASELINE = "054d97bc533b41cdd810555f6827c1d65384a134afd6c3f45e217096037dce2b"
KEYS = ["country." + key + "_factor" for key in (
    "production.input", "research.cost", "construction.cost",
    "construction.time", "population.death")]
FLOORS = (.8, .65, .4, .4, .3333)
TARGETS = [
    (1, 1, 3, 2, 1), (2, 2, 6, 4, 3), (3, 3.5, 10.5, 6, 4.5),
    (4, 5, 15, 8, 6), (6, 8, 22, 12, 9), (8, 14, 28, 17, 14),
    (11, 18, 38, 28, 22), (15, 23, 45, 40, 36), (17, 27, 50, 49, 52),
    (18, 31, 54, 54, 60), (19, 33, 57, 57, 64),
]


def verify_graph(nodes):
    pending = {n["id"]: set(n["hard_prerequisite_ids"]) for n in nodes}
    if len(pending) != len(nodes):
        raise ValueError("Duplicate technology in graph")
    while pending:
        ready = {key for key, deps in pending.items() if not deps}
        if not ready:
            raise ValueError(("Missing prerequisite or cycle in graph", sorted(pending)))
        pending = {key: deps - ready for key, deps in pending.items() if key not in ready}


def verify(data):
    verify_graph(data["nodes"])
    frozen = dict(data, nodes=[{k: v for k, v in n.items()
        if k not in ("modifier_terms", "effect_summary")} for n in data["nodes"]])
    if hashlib.sha256(json.dumps(frozen, sort_keys=True).encode()).hexdigest() != BASELINE:
        raise ValueError("Technology graph or unlock bindings changed from 2986a103f")
    weights = [0.] * 5
    special = {}
    results = []
    for era, target in zip(data["eras"], TARGETS, strict=True):
        for node in data["nodes"]:
            if node["era_id"] != era["id"]:
                continue
            seen = set()
            for term in node["modifier_terms"]:
                key = term["stat"]
                if key not in KEYS and not key.startswith(("country.input.family.", "country.input.good.")):
                    continue
                if key in seen or term["operation"] != 0 or not math.isfinite(term["value"]) or term["value"] >= 0:
                    raise ValueError((node["id"], key, "invalid or repeated reduction"))
                seen.add(key)
                if key in KEYS:
                    w = term.get("reduction_weight", 0)
                    if not math.isfinite(w) or not 2**-24 <= w <= 1000 or node["is_starter_eligible"] or node["is_milestone"]:
                        raise ValueError((node["id"], key, "invalid weight"))
                    weights[KEYS.index(key)] += math.floor(w * 2**24 + .5) / 2**24
                else:
                    cap = .3 if key.startswith("country.input.family.") else .5
                    special[key] = special.get(key, 0.) - term["value"]
                    if special[key] > cap + 1e-10:
                        raise ValueError((key, "specialization over budget"))
        actual = [100 * (1 - floor) * w / (1 + w) for floor, w in zip(FLOORS, weights)]
        if any(abs(a - t) > 1.00000001 for a, t in zip(actual, target)):
            raise ValueError((era["id"], actual, target))
        results.append((era["id"], [round(v, 4) for v in actual]))
    return results


if __name__ == "__main__":
    for checkpoint in verify(json.loads(NETWORK.read_bytes())):
        print(*checkpoint)
