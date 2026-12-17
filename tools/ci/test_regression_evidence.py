#!/usr/bin/env python3
"""Repeat and refactor checks must reject broken or incomplete evidence."""
import argparse
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from check_golden_determinism import candidate_path, difference, load_comparison, read_result
from check_intent_baselines import read_evidence
from check_military_continuation import projection, world_projection
from run_regression_checks import EXPECTED_ERRORS, FAMILY_SCENARIOS, TESTS, fixture_errors


class EvidenceTests(unittest.TestCase):
    def test_family_scenarios_use_the_registered_scripts(self):
        self.assertEqual(len(FAMILY_SCENARIOS), 7)
        for name in FAMILY_SCENARIOS:
            self.assertEqual(TESTS.count(f"tests/family/{name}.gd"), 1)

    def test_family_scenario_requires_one_unambiguous_completion(self):
        for key, good, bad in [
            ("runtime", "=== native notable-family runtime PASS ===", "=== native notable-family runtime FAIL ==="),
            ("behavior_effect_runtime", "=== family behavior/effect runtime PASS ===", "=== family behavior/effect runtime FAIL ==="),
            ("split_choice_runtime", "=== family split choice runtime: 0 failures ===", "=== family split choice runtime: 1 failures ==="),
            ("loom_shipments", "family loom shipments: 0 failures", "family loom shipments: 1 failures"),
            ("rain_pulse", "family rain pulse: 149 checks, 0 failures", "family rain pulse: 0 checks, 0 failures"),
            ("diaspora_settlement", "family diaspora settlement: 0 failures", "family diaspora settlement: 1 failures"),
            ("claim_and_relocation", "family claim and relocation: 0 failures", "family claim and relocation: 1 failures"),
            ("market_recovery", "family market recovery: 0 failures", "family market recovery: 1 failures"),
            ("modifier_calibration", "[family_calibration] effects=26 checked=150 failed=0",
             "[family_calibration] effects=26 checked=149 failed=0"),
            ("full_pool", "family full pool: 45 checks, 0 failures", "family full pool: 36 checks, 0 failures"),
        ]:
            name = f"family_{key}_test"
            self.assertEqual(TESTS.count(f"tests/family/{name}.gd"), 1)
            self.assertFalse(fixture_errors(name, [good]))
            for rejected in ([], [bad], [good, good], [bad, good], [good + "?"], [good, "SCRIPT ERROR: stopped"]):
                with self.subTest(name=name, rejected=rejected):
                    self.assertTrue(fixture_errors(name, rejected))

    def test_planning_and_fog_need_exact_completion(self):
        for path, prefix, ok in [
            ("game/player_ui_view_model_test", "[player-ui-view-model]", " PASS"),
            ("ui/cell_hover_view_model_test", "[cell-hover-view-model]", " PASS"),
            ("ui/cell_hover_card_test", "[cell-hover-card]", " PASS"),
            ("family/family_registry_ui_test", "family registry:", " 0 failures"),
            ("family/family_branch_base_rules_test", "family branch base rules:", " 26 checks, 0 failures"),
            ("family/family_build_presentation_test", "family copy:", " 1075 tier statements, 0 failures"),
            ("family/family_planning_continuity_test", "family planning continuity:", " 0 failures"),
        ]:
            name = path.split("/")[-1]
            good = prefix + ok
            self.assertEqual(TESTS.count(f"tests/{path}.gd"), 1)
            self.assertFalse(fixture_errors(name, [good]))
            for bad in ([], [good, good], [good + "?"], [prefix + " FAIL", good], [good, "SCRIPT ERROR: stopped"]):
                with self.subTest(name=name, rejected=bad):
                    self.assertTrue(fixture_errors(name, bad))

    def test_windows_artifact_inventory_requires_git(self):
        from runtime_test_hygiene import untracked
        with patch("runtime_test_hygiene.os.name", "nt"), \
                patch("runtime_test_hygiene.shutil.which", return_value=None), \
                self.assertRaises(FileNotFoundError):
            untracked(".")

    def test_inventory_handles_spaces_and_newlines(self):
        from runtime_test_hygiene import untracked
        with patch("runtime_test_hygiene.subprocess.check_output", return_value=b"file a\0b\nc\0"):
            self.assertEqual(untracked("."), {"file a", "b\nc"})

    def test_military_native_trace_requires_bridge_and_checkpoint_proof(self):
        native = dict(trace=[{"cash": 45}], ok=True, money_delta=0, construction_bridge=True,
                      checks=dict.fromkeys(range(8), True), deferred_checks=dict.fromkeys(range(6), True),
                      continuation=[dict(day=d, conserved=True) for d in range(1, 9)])
        trace = [dict(stage="opening"), dict(stage="return:applied"),
                 dict(stage="native_production_methods", result=native)]
        trace.extend(dict(day=d, stage="actual_deferred_bridge", report={"maintenance_ms": 1, "booked_upkeep": 0})
                     for d in range(14))
        self.assertEqual(projection(trace)["daily"][0]["report"], {"booked_upkeep": 0})
        for changed in (dict(construction_bridge=False), dict(checks={}), dict(continuation=[]), dict(money_delta=1)):
            with self.subTest(changed=changed), patch.dict(native, changed), self.assertRaises(ValueError):
                projection(trace)
        for broken in (trace[1:], trace[:-1], trace + [trace[2]]):
            with self.assertRaises(ValueError):
                projection(broken)

    def test_military_receipts_refuse_incomplete_or_double_counted_days(self):
        def sample():
            days = [dict(day=d, cash=10000 - 6*d, wages=1, orders=5, goods=10, paid=[1, 2, 3],
                         window=[min(30, d)*n for n in (1, 2, 3)]) for d in range(1, 72)]
            return dict(checkpoint=56, restored=True, daily=days, paid=[71, 142, 213],
                        construction=[dict(day=10, id=1, cash=3, goods=4)])
        self.assertEqual(world_projection([sample()], True)["paid"], [71, 142, 213])
        for malformed in ([], [sample(), sample()], [None]):
            with self.assertRaises(ValueError):
                world_projection(malformed, True)
        for corrupt in (lambda w: w.update(restored=False), lambda w: w["daily"].pop(),
                        lambda w: w["construction"].clear(), lambda w: w["construction"][0].update(cash=0),
                        lambda w: w["construction"].extend(w["construction"]),
                        lambda w: w["daily"][56].update(day=56), lambda w: w["daily"][56].update(orders=6),
                        lambda w: w["daily"][56].update(window=[31, 62, 93]),
                        lambda w: w["daily"][56].update(idle=True), lambda w: w.update(paid=[71, 142, 0])):
            world = sample()
            corrupt(world)
            with self.subTest(line=corrupt.__code__.co_firstlineno), self.assertRaises(ValueError):
                world_projection([world], True)

    def test_candidate_requires_absolute_external_path(self):
        from run_regression_checks import ROOT
        with self.assertRaises(argparse.ArgumentTypeError):
            candidate_path("relative.json")
        with self.assertRaises(argparse.ArgumentTypeError):
            candidate_path(str(ROOT / "candidate.json"))
        with tempfile.TemporaryDirectory() as directory:
            outside = Path(directory).resolve()
            self.assertEqual(candidate_path(str(outside / "candidate.json")), outside / "candidate.json")
            (outside / "alias").symlink_to(ROOT, target_is_directory=True)
            with self.assertRaises(argparse.ArgumentTypeError):
                candidate_path(str(outside / "alias/candidate.json"))

    def test_missing_or_malformed_comparison_is_rejected_before_running(self):
        parser = argparse.ArgumentParser()
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "candidate.json"
            for content in (None, "{", "[]", "{}", "null"):
                if content is not None:
                    path.write_text(content)
                with self.subTest(content=content), patch("sys.stderr"), self.assertRaises(SystemExit):
                    load_comparison(parser, path)

    def test_first_difference_identifies_day_domain_and_field(self):
        expected = {"days": [{"day": 1, "domain_hashes": {"COUNTRY": {"hash": "abc"}}}]}
        actual = {"days": [{"day": 1, "domain_hashes": {"COUNTRY": {"hash": "abd"}}}]}
        self.assertEqual(difference(expected, actual), {
            "path": "result.days[0].domain_hashes.COUNTRY.hash", "expected": "abc", "actual": "abd"})

    def test_golden_result_rejects_failed_missing_duplicate_and_malformed_evidence(self):
        for lines, code in [([], 0), (["GOLDEN_RESULT={}"], 0),
                            (["GOLDEN_RESULT={"], 0),
                            (["GOLDEN_RESULT={\"days\": []}"] * 2, 0),
                            (["GOLDEN_RESULT={\"days\": []}", "[FAIL] invariant"], 0),
                            (["GOLDEN_RESULT={\"days\": []}"], 1)]:
            with self.subTest(lines=lines, code=code):
                self.assertTrue(read_result(lines, "GOLDEN_RESULT=", code)[1])

    def test_declared_negative_builder_diagnostic(self):
        name = "ideology_effect_override_test"
        diagnostic = EXPECTED_ERRORS[name][0]
        self.assertEqual(fixture_errors(name, [diagnostic]), [])
        self.assertTrue(fixture_errors("another_fixture", [diagnostic]))

    def test_declared_diagnostic_must_occur_exactly_once(self):
        name = "ideology_effect_override_test"
        diagnostic = EXPECTED_ERRORS[name][0]
        self.assertTrue(fixture_errors(name, []))
        self.assertTrue(fixture_errors(name, [diagnostic, diagnostic]))

    def test_declared_diagnostic_does_not_hide_other_failures(self):
        name = "ideology_effect_override_test"
        diagnostic = EXPECTED_ERRORS[name][0]
        for error in ["SCRIPT ERROR: aborted", "ERROR: unexpected", "[FAIL] assertion",
                      "WARNING: ObjectDB instances leaked at exit"]:
            with self.subTest(error=error):
                self.assertTrue(fixture_errors(name, [diagnostic, error]))

    def test_loading_failure_requires_exact_declared_path_and_all_errors(self):
        name = "loading_snapshot_cancel_test"
        path = "user://loading_snapshot_cleanup_12345/broken.tres"
        declaration = "[loading-snapshot-cancel] broken_resource=" + path
        parse = f"ERROR: {path}:1 - Parse Error: Expected '['."
        failed = f"ERROR: Failed loading resource: {path}."
        load = f"ERROR: Error loading resource: '{path}'."
        valid = [declaration, parse, failed, load]
        self.assertEqual(fixture_errors(name, valid), [])
        self.assertTrue(fixture_errors("another_fixture", valid))
        for lines in ([], valid[1:], valid[:-1], valid[::2],
                      valid + [parse], valid + [load], valid + [declaration],
                      [declaration.replace("12345", "12346"), parse, failed, load],
                      [line.replace(path, "user://unrelated.tres") for line in valid]):
            with self.subTest(lines=lines):
                self.assertTrue(fixture_errors(name, lines))
        for extra in ("SCRIPT ERROR: aborted", "ERROR: unexpected", "FAIL: assertion",
                      "WARNING: ObjectDB instances leaked at exit"):
            with self.subTest(extra=extra):
                self.assertTrue(fixture_errors(name, valid + [extra]))

    def test_complete_result(self):
        self.assertEqual(read_evidence(['RESULT={"cash": 12}'], "RESULT=", 0),
                         ({"cash": 12}, []))

    def test_assertion_failure_despite_zero_exit(self):
        _, errors = read_evidence(['RESULT={"cash": 12}', "[FAIL] ledger"], "RESULT=", 0)
        self.assertTrue(errors)

    def test_script_error_and_leak(self):
        for message in ["SCRIPT ERROR: failed", "ERROR: failed",
                        "WARNING: ObjectDB instances leaked at exit"]:
            with self.subTest(message=message):
                _, errors = read_evidence(['RESULT={"cash": 12}', message], "RESULT=", 0)
                self.assertTrue(errors)

    def test_missing_or_duplicate_result(self):
        for lines in [[], ['RESULT={"cash": 12}', 'RESULT={"cash": 12}']]:
            self.assertIsNone(read_evidence(lines, "RESULT=", 0)[0])

    def test_bad_json_empty_or_failed_process(self):
        for payload in ["{", "{}", "[]", "null"]:
            self.assertTrue(read_evidence(["RESULT=" + payload], "RESULT=", 0)[1])
        self.assertTrue(read_evidence(['RESULT={"cash": 12}'], "RESULT=", 1)[1])

    def test_receipts_and_every_saved_byte_digest_are_compared(self):
        expected = dict(receipts=[dict(quantity=2, cash=8)], country_sha256="abc",
                        economy_sha256="def", restored_economy_sha256="ghi")
        for field in expected:
            changed = expected | {field: [] if field == "receipts" else "changed"}
            with self.subTest(field=field):
                self.assertIsNotNone(difference(expected, changed))


if __name__ == "__main__":
    unittest.main()
