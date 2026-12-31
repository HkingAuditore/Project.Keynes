"""Research-graph regression checks; positive evidence is assumed available.

This bounds knowledge reachability, not actual economy, geography or pacing.
"""
import json
import unittest

from techtree_lib import ERA_INDEX, NETWORK_PATH, Model
from wave_a_unlock_integrity import CULTIVATION_KNOWLEDGE, solve_required
from wave_d_presentation import build_visual_edges


def condition_met(condition, completed, unavailable=()):
    if not condition:
        return True
    if "kind" in condition:
        return (condition["id"] in completed if condition["kind"] == 0
                else condition["id"] not in unavailable)
    values = [condition_met(child, completed, unavailable)
              for child in condition.get("children", [])]
    operator = int(condition["operator"])
    if operator == 1:
        return all(values)
    if operator == 2:
        return any(values)
    if operator == 3:
        return sum(values) >= condition["required_count"]
    if operator in (4, 5):
        return not any(values)
    raise ValueError(condition)


def reachable(network, forbidden=(), unavailable=()):
    forbidden = set(forbidden)
    completed = {node["id"] for node in network["nodes"]
                 if node.get("is_starter_eligible") or node.get("is_starting")}
    completed -= forbidden
    eras = {era["id"]: i for i, era in enumerate(network["eras"])}
    while True:
        before = len(completed)
        for node in network["nodes"]:
            if node["id"] in completed | forbidden:
                continue
            if not set(node["hard_prerequisite_ids"]) <= completed:
                continue
            if not condition_met(node.get("reveal_condition", {}), completed, unavailable):
                continue
            routes = node.get("research_routes", [])
            if routes and not any(condition_met(route["condition"], completed, unavailable)
                                  for route in routes):
                continue
            if node.get("is_milestone"):
                index = eras[node["era_id"]]
                era = network["eras"][index]
                if index and network["eras"][index - 1]["milestone_id"] not in completed:
                    continue
                if len(set(era["milestone_candidate_ids"]) & completed) < era["candidate_required"]:
                    continue
            completed.add(node["id"])
        if before == len(completed):
            return completed


class FoundationTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.network = json.loads(NETWORK_PATH.read_text(encoding="utf-8"))
        cls.nodes = {node["id"]: node for node in cls.network["nodes"]}

    def test_no_research_without_institution(self):
        starters = {node["id"] for node in self.nodes.values()
                    if node.get("is_starter_eligible") or node.get("is_starting")}
        self.assertEqual(reachable(self.network, ["tech.early_knowledge_institution"]), starters)

    def test_full_knowledge_graph_remains_reachable(self):
        self.assertEqual(reachable(self.network), set(self.nodes))

    def test_regional_resources_do_not_gate_general_industry(self):
        # Enumerate the entire graph with all other economic evidence available.
        # These are knowledge bounds, not promises about investment or production.
        general = {"tech.mechanized_agriculture", "tech.mechanical_reaping",
                   "tech.mechanical_threshing", "tech.motorized_agriculture",
                   "tech.precision_agriculture", "tech.automated_agriculture",
                   "tech.mass_production", "tech.internal_combustion", "tech.rail_logistics",
                   "tech.modern_husbandry", "tech.precision_instruments", "tech.river_transport",
                   "tech.intermodal_containerization"}
        cases = {
            "tech.flax_identification": {"bio.flax", "contact.flax"},
            "tech.cotton_identification": {"bio.cotton", "contact.cotton"},
            "tech.potato_identification": {"bio.potato", "contact.potato"},
            "tech.rice_identification": {"bio.rice", "contact.rice"},
            "tech.horse_domestication": {"bio.horse", "contact.horse"},
            "tech.coastal_fishing": {"resource.marine_fish"},
            "tech.oasis_well_digging": {"landform.oasis"},
        }
        for special, missing in cases.items():
            with self.subTest(special=special):
                available = reachable(self.network, unavailable=missing)
                self.assertNotIn(special, available)
                self.assertFalse(general - available, general - available)
        # No local mine, imported samples still available.
        self.assertFalse(general - reachable(self.network, unavailable={"resource.coal"}))
        for special in ("tech.terrace_farming", "tech.highland_tuber_farming",
                        "tech.tenant_paddy_management", "tech.maize_identification"):
            with self.subTest(special=special):
                self.assertFalse(general - reachable(self.network, [special]))

    def test_specialized_farms_keep_crop_knowledge(self):
        model = Model()
        apps = {b: app for app in self.network["application_intersections"]
                for b in app["building_ids"]}
        for building, crop in CULTIVATION_KNOWLEDGE.items():
            with self.subTest(building=building):
                self.assertIn(crop, model.required(building))
                self.assertEqual(model.full_gate(building),
                                 sorted(apps[building]["required_technology_ids"]))
                self.assertFalse(model.building_closure_failures(building, False))
                defining, = model.direct(building)
                self.assertEqual(solve_required(model, building, defining,
                                                model.full_gate(building), defining),
                                 model.required(building))
        for building in ("textile_mill", "cottage_weaving", "automobiles_plant"):
            self.assertEqual(model.full_gate(building),
                             sorted(apps[building]["required_technology_ids"]))
        for missing in ("tech.mechanized_agriculture", "tech.terrace_farming"):
            self.assertNotIn("tech.terrace_mechanization", reachable(self.network, [missing]))
        for missing in ("tech.wild_flax_collection", "tech.wild_medicinal_herb_collection"):
            self.assertIn("tech.rainfed_field_system", reachable(self.network, [missing]))

    def test_modern_ranches_can_build_without_horse_domestication(self):
        model = Model()
        apps = {b: app for app in self.network["application_intersections"]
                for b in app["building_ids"]}
        available = reachable(self.network, unavailable={"bio.horse", "contact.horse"})
        for building in ("ranching_station", "wildlife_ranch"):
            with self.subTest(building=building):
                gate = model.full_gate(building)
                self.assertTrue(set(gate) <= available)
                self.assertEqual(gate, sorted(apps[building]["required_technology_ids"]))
                defining, = model.direct(building)
                self.assertEqual(solve_required(model, building, defining, gate, defining),
                                 model.required(building))
                closure = model.closure_of(gate)
                # Godot expands authored material categories into eligible substitutes.
                # These two technologies supply the wood and structural metal options.
                materials = {"tech.timber_sawing", "tech.iron_smelting"}
                self.assertTrue(materials <= closure)
                self.assertFalse(materials <= model.closure(defining))
                self.assertNotIn("tech.horse_domestication", closure)

    def test_inland_grain_farms_have_an_executable_knowledge_path(self):
        model = Model()
        missing = {"bio.potato", "contact.potato", "bio.rice", "contact.rice",
                   "bio.horse", "contact.horse", "resource.marine_fish",
                   "landform.oasis", "resource.coal"}
        available = reachable(self.network, unavailable=missing)
        self.assertNotIn("tech.terrace_farming", available)
        self.assertNotIn("tech.tenant_paddy_management", available)
        for building in ("mechanized_farm", "automated_farm"):
            with self.subTest(building=building):
                gate = set(model.full_gate(building))
                self.assertTrue(gate <= available, gate - available)
                self.assertFalse(gate <= available - {"tech.rainfed_field_system"})
                for kind, product, alternatives in model.dependency_groups(building, True):
                    self.assertTrue(alternatives & available, (kind, product, alternatives))

    def test_regional_prerequisite_regression_blocks_mechanized_farming(self):
        # Recreate both edges from the day-33128 catalog in an isolated copy.
        for tech, regional, crop in (
                ("tech.mechanized_agriculture", "tech.terrace_farming", "potato"),
                ("tech.mechanical_threshing", "tech.tenant_paddy_management", "rice")):
            with self.subTest(tech=tech):
                mutated = dict(self.network)
                mutated["nodes"] = [
                    dict(node, hard_prerequisite_ids=node["hard_prerequisite_ids"] + [regional])
                    if node["id"] == tech else node for node in self.network["nodes"]]
                unavailable = {"bio." + crop, "contact." + crop}
                self.assertNotIn(tech, reachable(mutated, unavailable=unavailable))

    def test_operating_dependencies_and_reverse_building_bindings(self):
        model = Model()
        self.assertEqual(model.all_closure_failures(False), {})
        expected = {(node["id"], b["id"]) for node in self.nodes.values()
                    for b in node["expected_bindings"] if b["kind"] == 2}
        actual = {(tech, building) for building in model.buildings
                  for tech in model.direct(building)}
        self.assertEqual(actual, expected)
        # Removing an application gate must break the audit even though the
        # building still has a valid direct machinery technology.
        model.buildings["method_rice_collector_r6"]["required_technology_tags"] = []
        self.assertIn("method_rice_collector_r6", model.all_closure_failures(False))

    def test_order_eras_and_visual_edges_match(self):
        order = {node["id"]: i for i, node in enumerate(self.network["nodes"])}
        for node in self.nodes.values():
            for prerequisite in node["hard_prerequisite_ids"]:
                with self.subTest(target=node["id"], prerequisite=prerequisite):
                    self.assertLess(order[prerequisite], order[node["id"]])
                    self.assertLessEqual(ERA_INDEX[self.nodes[prerequisite]["era_id"]],
                                         ERA_INDEX[node["era_id"]])
        self.assertEqual(self.network["visual_edges"], build_visual_edges(self.network))

    def test_maize_research_routes_use_agricultural_practice(self):
        signals = {route["condition"]["id"] for route in
                   self.nodes["tech.maize_selection"]["research_routes"]}
        self.assertEqual(signals, {"development.employment.agriculture.10_90d",
                                   "development.output.agriculture.100_180d"})


if __name__ == "__main__":
    unittest.main()
