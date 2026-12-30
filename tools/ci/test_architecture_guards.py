#!/usr/bin/env python3
"""Exercise rejection paths with isolated source trees, never mutate the repo."""
import tempfile
import sys
import unittest
from pathlib import Path

sys.dont_write_bytecode = True

import check_cpp_deps as deps
import check_size_ratchet as size
import check_runtime_advancers as advancers
import check_runtime_switches as switches
import check_committed_views as views
import check_save_contracts as saves
import check_module_contracts as modules
import check_resolve_apply as resolve_apply
import check_module_api as module_api
import check_skill_mirrors as skill_mirrors
import world_ext_bindings
import check_world_ext_bindings as binding_guard
import check_script_native_access as script_access
from cpp_source import read_cpp_source
import runtime_test_hygiene as hygiene
import subprocess
import os
import json
import shutil


def compile_native_check(exe: Path, *sources: str, threaded: bool = False) -> Path:
    """Build the same assertion-enabled check on CI and Windows developer shells."""
    root = resolve_apply.ROOT / 'gdext'
    files = [str(root / source) for source in sources]
    if os.name == 'nt':
        exe = exe.with_suffix('.exe')
    msvc = shutil.which('cl.exe') if os.name == 'nt' else None
    if msvc:
        cmd = [msvc, '/nologo', '/std:c++17', '/EHsc', '/utf-8', '/UNDEBUG',
               '/I' + str(root / 'src'), *files, '/Fe:' + str(exe)]
    else:
        compiler = shutil.which('clang++') or shutil.which('g++')
        if compiler is None:
            raise RuntimeError('Requires clang++, g++ or an MSVC developer shell')
        cmd = [compiler, '-std=c++17', '-UNDEBUG', *(['-pthread'] if threaded else []),
               '-I' + str(root / 'src'), *files, '-o', str(exe)]
    subprocess.run(cmd, cwd=exe.parent, check=True)
    return exe


class GuardsTest(unittest.TestCase):
    def test_trade_local_routes(self):
        with tempfile.TemporaryDirectory() as directory:
            exe = compile_native_check(Path(directory) / 'trade-local-routes',
                                       'tests/trade_local_routes_test.cpp')
            subprocess.run([str(exe)], check=True)

    def test_trade_inbound(self):
        with tempfile.TemporaryDirectory() as directory:
            exe = compile_native_check(Path(directory) / 'trade-inbound',
                                       'tests/trade_inbound_test.cpp')
            subprocess.run([str(exe)], check=True)

    def test_economy_market_singleton(self):
        with tempfile.TemporaryDirectory() as directory:
            exe = compile_native_check(Path(directory) / 'market-singleton',
                                       'tests/economy_market_singleton_test.cpp')
            subprocess.run([str(exe)], check=True)

    def test_economy_paged_state(self):
        with tempfile.TemporaryDirectory() as directory:
            exe = compile_native_check(Path(directory) / 'economy-paged-state',
                                       'tests/economy_paged_state_test.cpp',
                                       'src/runtime_switch_registry.cpp', threaded=True)
            subprocess.run([str(exe)], check=True)

    def test_trigger_empty_keys(self):
        with tempfile.TemporaryDirectory() as directory:
            exe = Path(directory) / 'trigger-empty-keys'
            exe = compile_native_check(exe, 'tests/runtime_trigger_empty_keys_test.cpp')
            subprocess.run([str(exe)], check=True)

    def test_runtime_checkpoint_wire(self):
        with tempfile.TemporaryDirectory() as directory:
            exe = Path(directory) / 'runtime-checkpoint-wire'
            exe = compile_native_check(exe, 'tests/runtime_checkpoint_wire_test.cpp')
            subprocess.run([str(exe)], check=True)

    def test_country_research_column_hash(self):
        with tempfile.TemporaryDirectory() as directory:
            exe = Path(directory) / 'country-research-column-hash'
            exe = compile_native_check(exe, 'tests/country_research_column_hash_test.cpp')
            subprocess.run([str(exe)], check=True)

    def test_country_column_memo(self):
        with tempfile.TemporaryDirectory() as directory:
            exe = Path(directory) / 'country-column-memo'
            exe = compile_native_check(exe, 'tests/country_column_memo_test.cpp')
            subprocess.run([str(exe)], check=True)

    def test_country_tax_column_hash(self):
        with tempfile.TemporaryDirectory() as directory:
            exe = Path(directory) / 'country-tax-column-hash'
            exe = compile_native_check(exe, 'tests/country_tax_column_hash_test.cpp')
            subprocess.run([str(exe)], check=True)

    def test_production_market_tasks(self):
        with tempfile.TemporaryDirectory() as directory:
            exe = Path(directory) / 'production-market-tasks'
            exe = compile_native_check(exe, 'tests/economy_production_tasks_test.cpp', threaded=True)
            subprocess.run([str(exe)], check=True)

    def test_runtime_perf_diagnostics(self):
        with tempfile.TemporaryDirectory() as directory:
            exe = Path(directory) / 'runtime-perf-diagnostics'
            exe = compile_native_check(exe, 'tests/runtime_perf_diagnostics_test.cpp', threaded=True)
            subprocess.run([str(exe)], check=True, timeout=10)

    def test_control_wakeup_check_to_wait_transition(self):
        with tempfile.TemporaryDirectory() as directory:
            exe = Path(directory) / 'control-wakeup-test'
            exe = compile_native_check(exe, 'tests/runtime_control_wakeup_test.cpp', threaded=True)
            subprocess.run([str(exe)], check=True, timeout=10)

    def test_resolve_apply_actual_source_negatives(self):
        data=json.loads((resolve_apply.ROOT/resolve_apply.REGISTRY).read_text())
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory)
            paths={x['source'] for x in data['resolve']+data['apply']+data['retained_soft_paths']} | {'gdext/src/native_simulation_host.cpp'}
            for path in paths:
                target=root/path; target.parent.mkdir(parents=True,exist_ok=True)
                target.write_text(read_cpp_source(resolve_apply.ROOT / path))
            self.assertFalse(resolve_apply.violations(root,data))
            for row in data['resolve']:
                p=root/row['source']; original=p.read_text()
                p.write_text(original.replace(row['entry'], 'raw_admission'))
                self.assertTrue(resolve_apply.violations(root,data)); p.write_text(original)
            for row in data['apply']:
                p=root/row['source']; original=p.read_text()
                p.write_text(original.replace(row['function'], 'MovedApply::missing_owner', 1))
                self.assertIn('missing Apply surface '+row['source'], resolve_apply.violations(root,data))
                p.write_text(original)
                start=original.index('{',original.index(row['function']))+1
                if row['function'] == 'MilitaryCore::reconcile_receipts':
                    p.write_text(original[:start]+'_last_day = 0;'+original[start:])
                    self.assertIn('Apply writes read-only input _last_day', resolve_apply.violations(root,data))
                    p.write_text(original)
                    for mutation in ('_policies.clear();', '_policies[slot].target = 1;',
                                     '_policies[slot].paid.front().add({r.committed_amount, 0, 0});'):
                        p.write_text(original[:start]+mutation+original[start:])
                        self.assertIn('Apply outside military receipt ledger '+row['source'], resolve_apply.violations(root,data))
                        p.write_text(original)
                for mutation in (row['readonly_members'][0]+' = {};', '_foreign_store.cash = 1;', 'alias->collect_fiscal_cash();',
                                 'auto fn = &NativeCountryRuntime::reserve_fiscal_cash;'):
                    p.write_text(original[:start]+mutation+original[start:])
                    self.assertTrue(resolve_apply.violations(root,data)); p.write_text(original)
            p=root/'gdext/src/native_simulation_host.cpp'; original=p.read_text()
            p.write_text(original.replace('"country POD, peer intents"', '"country POD, peer intents, foreign cash"'))
            self.assertTrue(resolve_apply.violations(root,data)); p.write_text(original)
            p=root/'gdext/src/native_simulation_stage_trigger_input.cpp'; original=p.read_text()
            p.write_text(original.replace('trigger_error == "ack_rejected"', 'trigger_error == "ack_rejected" || trigger_error == "invalid_everything"'))
            self.assertTrue(resolve_apply.violations(root,data)); p.write_text(original)
            p=root/'gdext/src/new.cpp'; p.write_text('bool Rogue::queue_command(int x) { return true; }')
            self.assertTrue(resolve_apply.violations(root,data))

    def test_trace_paths_and_artifact_detection(self):
        env=hygiene.trace_environment({'PK_SIM_DAY_TRACE':'1'},Path('/tmp/keynes-arch-phase1'),'test')
        self.assertTrue(Path(env['PK_SIM_DAY_TRACE']).is_absolute())
        self.assertEqual(hygiene.unexpected_artifacts({'old.bin'},{'old.bin','1','1.continuation','new.cpp'}),['1','1.continuation'])
        with tempfile.TemporaryDirectory() as directory:
            exe=Path(directory)/'contract-test'
            exe = compile_native_check(exe, 'tests/runtime_resolve_contract_test.cpp',
                                       'src/runtime_switch_registry.cpp')
            subprocess.run([str(exe)],check=True)

    def test_freeze_registration_and_stage_order_reject_new_bypasses(self):
        data = json.loads((modules.ROOT / modules.REGISTRY).read_text())
        self.assertFalse(modules.stage_order_violations(data))
        broken = json.loads(json.dumps(data))
        broken["modules"][2]["reads"] = "climate, economy, visual"
        self.assertTrue(modules.stage_order_violations(broken))
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for module, source in modules.FREEZE_READS.items():
                target = root / source
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text("freeze_reads.register_read(RuntimeDomainId::%s, version, day, generation);" % module.upper())
            self.assertFalse(modules.freeze_read_violations(root))
            (root / modules.FREEZE_READS["economy"]).write_text("return true;")
            self.assertTrue(modules.freeze_read_violations(root))

    def test_committed_view_rejects_real_bypass_and_missing_version_check(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "gdext/src/native_simulation_stage_economy.cpp"
            source.parent.mkdir(parents=True)
            good = "copy_committed_view(); assert(_climate_authority.observe_economy_view(climate_view));"
            source.write_text(good)
            source.with_name("native_simulation_host_country_stage.cpp").write_text("copy_country_ai_economy_view(); assert(economy_view.observe(_country_ai_economy_view_version));")
            event_source = source.with_name("native_simulation_host_trigger.cpp")
            event_good = "copy_committed_view(); assert(_events_authority.observe_trigger_view(events_view));"
            event_source.write_text(event_good)
            opinion_good = "void execute_ideology_worker_stage() { auto view = copy_economy_opinion_view(day); assert(view.observe(_opinion_view_version)); }"
            annual_good = "void commit_annual_worker_day() { copy_annual_country_view(); assert(country_view.observe(_annual_country_view_version)); auto view = copy_annual_ideology_view(); assert(view.observe(_annual_ideology_view_version)); }"
            source.with_name("annual_development_host.cpp").write_text(annual_good)
            source.with_name("native_simulation_host_ideology.cpp").write_text("copy_committed_view(); assert(_modifier_pod_authority.observe_committed_view(modifier_view));" + opinion_good)
            source.with_name("native_simulation_host_modifier.cpp").write_text("copy_committed_view(); assert(_effect_pod_authority.observe_committed_view(effect_view));")
            source.with_name("economy_runtime_family_effect_inputs_metrics.cpp").write_text("void refresh_class_opinion_metrics() { copy_lineage_opinion_view(); assert(view.observe(_lineage_opinion_view_version)); }")
            self.assertFalse(views.violations(root))
            for bypass in ["const auto &s = _climate_authority.store();",
                           "auto &owner = _climate_authority; owner.store();",
                           "auto method = &RuntimeClimateAuthority::store;",
                           "_climate_authority.planned_store();"]:
                source.write_text(good + bypass)
                self.assertTrue(views.violations(root))
            source.write_text(good)
            for bypass in ["_events_authority.snapshot();",
                           "auto &owner = _events_authority; owner.snapshot();",
                           "auto method = &RuntimeEventsAuthority::snapshot;"]:
                event_source.write_text(event_good + bypass)
                self.assertTrue(views.violations(root))
            event_source.write_text("copy_committed_view();")
            self.assertTrue(views.violations(root))
            event_source.write_text(event_good)
            source.write_text("copy_committed_view();")
            self.assertTrue(views.violations(root))
            ideology_source = source.with_name("native_simulation_host_ideology.cpp")
            modifier_source = source.with_name("native_simulation_host_modifier.cpp")
            ideology_source.write_text("copy_committed_view(); assert(_modifier_pod_authority.observe_committed_view(modifier_view));" + opinion_good)
            modifier_source.write_text("copy_committed_view(); assert(_effect_pod_authority.observe_committed_view(effect_view));")
            source.write_text(good)
            source.with_name("economy_runtime_family_effect_inputs.cpp").write_text("void refresh_class_opinion_metrics() { copy_lineage_opinion_view(); assert(view.observe(_lineage_opinion_view_version)); }")
            self.assertFalse(views.violations(root))
            ideology_source.write_text("_modifier_pod_authority.snapshot().buckets;")
            self.assertTrue(views.violations(root))
            ideology_source.write_text("copy_committed_view(); assert(_modifier_pod_authority.observe_committed_view(modifier_view));" + opinion_good)
            modifier_source.write_text("_effect_pod_authority.snapshot().instances;")
            self.assertTrue(views.violations(root))
            for path, owner, owner_type in [
                (ideology_source, "_modifier_pod_authority", "RuntimeModifierPodAuthority"),
                (modifier_source, "_effect_pod_authority", "RuntimeEffectPodAuthority")]:
                ideology_source.write_text("copy_committed_view(); assert(_modifier_pod_authority.observe_committed_view(modifier_view));" + opinion_good)
                modifier_source.write_text("copy_committed_view(); assert(_effect_pod_authority.observe_committed_view(effect_view));")
                original = path.read_text()
                for bypass in [f"{owner} . snapshot ( );",
                               f"auto &borrowed = {owner}; borrowed.snapshot();",
                               f"auto method = &{owner_type}::snapshot;"]:
                    path.write_text(original + bypass)
                    self.assertTrue(views.violations(root), bypass)
                path.write_text(original)
                source.with_name("economy_runtime_family_effect_inputs.cpp").write_text("void refresh_class_opinion_metrics() { copy_lineage_opinion_view(); assert(view.observe(_lineage_opinion_view_version)); }")
            self.assertFalse(views.violations(root))


    def test_lineage_opinion_bypasses(self):
        good = "auto view = copy_lineage_opinion_view(); assert(view.observe(_lineage_opinion_view_version));"
        self.assertFalse(views.lineage_opinion_violations(good))
        for bad in ["country_class_opinion_snapshot();", "auto &alias = _class_opinion_buffers;", "auto method = &NativeEconomyRuntime::country_class_opinion_snapshot;"]:
            self.assertTrue(views.lineage_opinion_violations(good + bad))
        self.assertTrue(views.lineage_opinion_violations("copy_lineage_opinion_view();"))

    def test_published_view_bypasses(self):
        opinion = "auto v = copy_economy_opinion_view(day); assert(v.observe(_opinion_view_version));"
        annual = "auto v = copy_annual_ideology_view(); assert(v.observe(_annual_ideology_view_version));"
        self.assertFalse(views.published_view_violations(opinion, annual))
        for bypass in ["std::atomic_load(&_ideology_opinion_snapshot);",
                       "auto &alias = _ideology_opinion_snapshot; std::atomic_load(&alias);",
                       "auto member = &NativeSimulationHost::_ideology_opinion_snapshot;",
                       "auto &alias = _ideology_reference_opinions;"]:
            self.assertTrue(views.published_view_violations(opinion + bypass, annual))
        for bypass in ["ideology_pod_snapshot();", "auto &alias = _ideology_snapshot;",
                       "auto member = &NativeSimulationHost::ideology_pod_snapshot;",
                       "auto &alias = _ideology_pod_authority; alias.snapshot();"]:
            self.assertTrue(views.published_view_violations(opinion, annual + bypass))
        self.assertTrue(views.published_view_violations("copy_economy_opinion_view(day);", annual))
        self.assertTrue(views.published_view_violations(opinion, "copy_annual_ideology_view();"))

    def test_annual_country_view_negatives(self):
        good="copy_annual_country_view(); assert(country_view.observe(_annual_country_view_version));"
        self.assertFalse(views.annual_country_violations(good))
        for bad in ("country_asset_snapshot();", "auto &a=_country_snapshot;", "auto p=&NativeSimulationHost::country_asset_snapshot;"):
            self.assertTrue(views.annual_country_violations(good+bad))

    def test_country_ai_view_and_contract_negatives(self):
        good = "copy_country_ai_economy_view(); assert(economy_view.observe(_country_ai_economy_view_version));"
        good_wrapped = "copy_country_ai_economy_view();\nassert(!economy_view.data ||\n    economy_view.observe(\n        _country_ai_economy_view_version));"
        self.assertFalse(views.country_ai_violations(good))
        self.assertFalse(views.country_ai_violations(good_wrapped))
        self.assertTrue(views.country_ai_violations("copy_country_ai_economy_view();"))
        self.assertTrue(views.country_ai_violations("copy_country_ai_economy_view(); economy_view.observe(_country_ai_economy_view_version);"))
        for bad in ("runtime->country_ai_digest();", "auto p=&NativeEconomyRuntime::country_ai_digest;", "auto &a=runtime; a.country_ai_digest();"):
            self.assertTrue(views.country_ai_violations(good + bad))
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory)
            for relative in (saves.BASE+'save_modules/country_state.gd', saves.BASE+'save_modules/economy_state.gd', saves.BASE+'world_state_modules.gd'):
                target=root/relative;target.parent.mkdir(parents=True,exist_ok=True)
                shutil.copy2(saves.ROOT/relative,target)
            self.assertFalse(saves.violations(root))
            path=root/(saves.BASE+'save_modules/country_state.gd');original=path.read_text()
            for bad in ('context.economy.restore_ecp2(bytes)', 'var alias=context.economy; alias.capture_ecp2(0)', 'Callable(context.economy, "restore_ecp2")', 'var bytes = sections.ecp2', 'var a = sections; var bytes = a["ecp2"]'):
                path.write_text(original+'\n'+bad+'\n');self.assertTrue(saves.violations(root))
            path.write_text(original)
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory);data=json.loads((modules.ROOT/modules.REGISTRY).read_text())
            for relative in [modules.HEADER]+[e['source'] for e in data['reviewed_reads']]:
                target = root / relative
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(read_cpp_source(modules.ROOT / relative))
            self.assertFalse(modules.violations(root,data))
            data['modules'][8]['reads']='country, modifier'
            (root/modules.HEADER).write_text(modules.render(data))
            self.assertTrue(modules.violations(root,data))
            data=json.loads((modules.ROOT/modules.REGISTRY).read_text());(root/modules.HEADER).write_text(modules.render(data))
            path=root/data['reviewed_reads'][0]['source'];path.write_text(path.read_text()+'\ncopy_economy_opinion_view();\n')
            self.assertTrue(modules.violations(root,data))

    def test_size_growth_new_file_reduction_and_exclusions(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            leaf = root / "Project/project-keynes/scripts/leaf.gd"
            leaf.parent.mkdir(parents=True)
            leaf.write_text("pass\n" * 780)
            baseline = size.measure(root)
            self.assertFalse(size.violations(baseline, baseline))
            leaf.write_text("pass\n" * 790)
            self.assertEqual(len(size.violations(size.measure(root), baseline)), 1)
            current = size.measure(root)
            current[leaf.relative_to(root).as_posix()]["limit"] = 1000
            self.assertEqual(len(size.violations(current, baseline)), 1)
            leaf.write_text("pass\n" * 779)
            self.assertFalse(size.violations(size.measure(root), baseline))
            leaf.with_name("new.gd").write_text("pass\n" * 800)
            self.assertEqual(len(size.violations(size.measure(root), baseline)), 1)
            for folder in ("tests", "addons", "generated"):
                excluded = root / "Project/project-keynes" / folder / "big.gd"
                excluded.parent.mkdir(parents=True)
                excluded.write_text("pass\n" * 9999)
            self.assertEqual(len(size.measure(root)), 2)

    def run_size_guard(self, root, *args, env=None):
        return subprocess.run(
            [sys.executable, size.__file__, "--root", str(root),
             "--baseline", str(root / "baseline.json"), *args],
            capture_output=True, text=True, env=env,
        )

    def test_size_growth_and_github_error_annotation(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            leaf = root / "Project/project-keynes/scripts/leaf.gd"
            leaf.parent.mkdir(parents=True)
            leaf.write_text("pass\n" * 790)
            name = leaf.relative_to(root).as_posix()
            (root / "baseline.json").write_text(json.dumps(
                {"version": 1, "files": {name: {"lines": 780, "limit": 799}}}))
            message = (f"{name} grew 780 -> 790 lines (threshold 799); "
                       "split it before adding more, see docs/architecture/development-guide.md")
            env = os.environ.copy()
            env.pop("GITHUB_ACTIONS", None)
            for github in (None, "false", "true"):
                with self.subTest(github=github):
                    if github is not None:
                        env["GITHUB_ACTIONS"] = github
                    result = self.run_size_guard(root, env=env)
                    expected = []
                    if github == "true":
                        expected.append(f"::error file={name}::{message}")
                    expected.extend([
                        "size ratchet: 1 files, 1 violations, 0 growth warnings",
                        f"{name}: 790 lines > 780 (threshold 799)",
                    ])
                    self.assertEqual(result.returncode, 1, result.stderr)
                    self.assertEqual(result.stdout.splitlines(), expected)

    def test_size_baselined_file_with_no_growth_passes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            leaf = root / "Project/project-keynes/scripts/leaf.gd"
            leaf.parent.mkdir(parents=True)
            leaf.write_text("pass\n" * 780)
            (root / "baseline.json").write_text(json.dumps(
                {"version": 1, "files": size.measure(root)}))

            result = self.run_size_guard(root)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.splitlines(), [
                "size ratchet: 1 files, 0 violations, 0 growth warnings",
            ])

    def test_size_baselined_file_with_one_added_line_fails(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            leaf = root / "Project/project-keynes/scripts/leaf.gd"
            leaf.parent.mkdir(parents=True)
            leaf.write_text("pass\n" * 780)
            (root / "baseline.json").write_text(json.dumps(
                {"version": 1, "files": size.measure(root)}))
            with leaf.open("a") as source:
                source.write("\n")

            result = self.run_size_guard(root)
            self.assertEqual(result.returncode, 1, result.stderr)
            self.assertIn("leaf.gd: 781 lines > 780 (threshold 799)", result.stdout)

    def test_size_baseline_write_leaves_file_unchanged_when_nothing_tightens(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            leaf = root / "Project/project-keynes/scripts/game/game_save_coordinator.gd"
            leaf.parent.mkdir(parents=True)
            leaf.write_text("pass\n" * 700)
            path = root / "baseline.json"
            path.write_text(json.dumps({"version": 1, "files": size.measure(root)}))
            before = path.read_bytes()

            new_file = leaf.with_name("new.gd")
            new_file.write_text("pass\n" * 800)
            result = self.run_size_guard(root, "--write-baseline")
            self.assertEqual(result.returncode, 1, result.stderr)
            self.assertIn("new.gd: 800 lines > 799 (threshold)", result.stdout)
            self.assertIn("split the file", result.stdout)
            self.assertEqual(path.read_bytes(), before)

            new_file.unlink()
            leaf.write_text("pass\n" * 701)
            result = self.run_size_guard(root, "--write-baseline")
            self.assertEqual(result.returncode, 1, result.stderr)
            self.assertIn("game_save_coordinator.gd: 701 lines > 700 (baseline)", result.stdout)
            self.assertEqual(path.read_bytes(), before)

    def test_size_baseline_write_tightens_despite_growth_and_new_oversize(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            scripts = root / "Project/project-keynes/scripts"
            shrinking = scripts / "geography/map_generator.gd"
            growing = scripts / "rendering/map_baker.gd"
            removed = scripts / "game/game_save_coordinator.gd"
            for source in (shrinking, growing, removed):
                source.parent.mkdir(parents=True)
                source.write_text("pass\n" * 700)
            path = root / "baseline.json"
            path.write_text(json.dumps({"version": 1, "files": size.measure(root)}))
            shrinking.write_text("pass\n" * 699)
            growing.write_text("pass\n" * 701)
            removed.unlink()
            (scripts / "new.gd").write_text("pass\n" * 800)

            result = self.run_size_guard(root, "--write-baseline")
            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("map_baker.gd: 701 lines > 700 (baseline)", result.stdout)
            self.assertIn("new.gd: 800 lines > 799 (threshold)", result.stdout)
            self.assertEqual(json.loads(path.read_text()), {
                "version": 1, "files": {
                    growing.relative_to(root).as_posix(): {"lines": 700, "limit": 600},
                    shrinking.relative_to(root).as_posix(): {"lines": 699, "limit": 600},
                },
            })
            self.assertIn("baseline entries lowered=1, dropped=1", result.stdout)

    def test_size_baseline_write_lowers_and_drops_entries(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            leaf = root / "Project/project-keynes/scripts/game/game_save_coordinator.gd"
            leaf.parent.mkdir(parents=True)
            other = leaf.with_name("world_runtime_host.gd")
            for source in (leaf, other):
                source.write_text("pass\n" * 700)
            path = root / "baseline.json"
            path.write_text(json.dumps({"version": 1, "files": size.measure(root)}))
            leaf.write_text("pass\n" * 699)
            other.write_text("pass\n" * 600)
            result = self.run_size_guard(root, "--write-baseline")
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertEqual(json.loads(path.read_text()), {
                "version": 1, "files": {
                    leaf.relative_to(root).as_posix(): {"lines": 699, "limit": 600},
                },
            })
            self.assertIn("baseline entries lowered=1, dropped=1", result.stdout)

    def test_size_all_scanned_source_kinds_reject_the_800th_line(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "baseline.json").write_text(json.dumps({"version": 1, "files": {}}))
            sources = (
                "Project/project-keynes/scripts/leaf.gd",
                "gdext/src/leaf.cpp",
                "gdext/src/leaf.h",
                "gdext/src/leaf.inc",
            )
            for name in sources:
                source = root / name
                source.parent.mkdir(parents=True, exist_ok=True)
                source.write_text("// comment\n" * 799)
            accepted = self.run_size_guard(root)
            self.assertEqual(accepted.returncode, 0, accepted.stdout + accepted.stderr)
            for name in sources:
                with (root / name).open("a") as source:
                    source.write("\n")
            refused = self.run_size_guard(root)
            self.assertEqual(refused.returncode, 1, refused.stdout + refused.stderr)
            self.assertIn("4 files, 4 violations", refused.stdout)
            for name in sources:
                self.assertIn(f"{name}: 800 lines > 799", refused.stdout)

    def test_size_stale_baseline_cannot_waive_the_hard_cap(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            name = "gdext/src/native_simulation_host.cpp"
            source = root / name
            source.parent.mkdir(parents=True)
            source.write_text("// comment\n" * 800)
            baseline = root / "baseline.json"
            baseline.write_text(json.dumps({
                "version": 1, "files": {name: {"lines": 850, "limit": 600}},
            }))

            checked = self.run_size_guard(root)
            self.assertEqual(checked.returncode, 1, checked.stdout + checked.stderr)
            self.assertIn(f"{name}: 800 lines > 799", checked.stdout)
            written = self.run_size_guard(root, "--write-baseline")
            self.assertEqual(written.returncode, 1, written.stdout + written.stderr)
            self.assertIn(f"{name}: 800 lines > 799", written.stdout)
            self.assertEqual(json.loads(baseline.read_text())["files"][name], {
                "lines": 799, "limit": 600,
            })

    def test_foreign_include_and_type_increases_are_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "gdext/src/economy_runtime.cpp"
            source.parent.mkdir(parents=True)
            source.write_text('#include "country_runtime.h"\nNativeCountryRuntime *country;\n')
            baseline = deps.measure(root)
            self.assertEqual(len(baseline), 2)
            source.write_text(source.read_text() + 'NativeCountryRuntime *second;\n')
            self.assertEqual(len(deps.violations(deps.measure(root), baseline)), 1)
            source.write_text('NativeCountryRuntime *country;\n')
            self.assertFalse(deps.violations(deps.measure(root), baseline))
            source.write_text('#include "military_runtime.h"\n')
            self.assertEqual(len(deps.violations(deps.measure(root), baseline)), 1)
            source.write_text('// NativeCountryRuntime\n/* #include "country_runtime.h" */\n'
                              'const char *s = "NativeCountryRuntime";\n'
                              'const char *raw = R"x(\n#include "country_runtime.h"\nNativeCountryRuntime\n)x";\n')
            self.assertFalse(deps.measure(root))

    def test_migrated_treasury_reads_cannot_bypass_view(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "gdext/src/economy_runtime.cpp"
            source.parent.mkdir(parents=True)
            source.write_text("_country_runtime->read_view().total_cash();\n")
            self.assertFalse(deps.measure(root))
            for method in ("total_cash", "cash_for_slot", "total_good"):
                source.write_text(f"_country_runtime -> {method} ();\n")
                errors = deps.violations(deps.measure(root), {})
                self.assertEqual(len(errors), 1)
                self.assertIn(f"direct_read:{method}", errors[0])

    def test_fiscal_return_cannot_bypass_intent_and_other_writes_cannot_grow(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "gdext/src/economy_runtime_military_view.cpp"
            source.parent.mkdir(parents=True)
            source.write_text("_country_runtime->reserve_fiscal_cash();\n")
            baseline = deps.measure_country_writes(root)
            self.assertTrue(deps.country_write_errors(root, baseline))
            source.write_text(source.read_text() * 2)
            self.assertTrue(deps.country_write_errors(root, baseline))
            source.write_text("auto port = _country_runtime->fiscal_return_port(); port.submit(intent);\n")
            self.assertFalse(deps.country_write_errors(root, baseline))
            self.assertFalse(deps.measure(root))
            for call in ("_country_runtime->begin_economy_fiscal_return(1, 2)",
                         "alias->begin_economy_fiscal_return(1, 2)",
                         "alias->begin_economy_fiscal_reserve(1, 2)",
                         "&NativeCountryRuntime::begin_economy_fiscal_collect",
                         "&NativeCountryRuntime::begin_economy_fiscal_return"):
                source.write_text(call + ";\n")
                self.assertTrue(deps.country_write_errors(root, baseline))
            source.write_text('// begin_economy_fiscal_return\n')
            self.assertFalse(deps.country_write_errors(root, baseline))

    def test_all_migrated_writes_reject_aliases_and_military_exception_cannot_move(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "gdext/src/economy_runtime.cpp"
            source.parent.mkdir(parents=True)
            for method in deps.COUNTRY_WRITE_CALLS:
                for call in (f"alias->{method}()", f"&NativeCountryRuntime::{method}"):
                    source.write_text(call + ";\n")
                    self.assertTrue(deps.country_write_errors(root, {}), call)
            source.write_text("_country_runtime->fiscal_return_port().apply(id);\n")
            self.assertFalse(deps.country_write_errors(root, {}))

    def test_fiscal_completion_cannot_bypass_intent(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "gdext/src/economy_runtime.cpp"
            source.parent.mkdir(parents=True)
            source.write_text("bool NativeEconomyRuntime::coordinate_country_fiscal_transaction() {\n"
                              "alias->commit_economy_asset_transaction();\n}\n")
            self.assertTrue(deps.country_write_errors(root, {}))

    def test_procurement_cannot_bypass_intent(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "gdext/src/economy_runtime_procurement.cpp"
            source.parent.mkdir(parents=True)
            for method in ("begin_economy_good_from_market", "commit_economy_asset_transaction",
                           "acknowledge_economy_asset_peer_applied"):
                for call in (f"_country_runtime->{method}()", f"alias->{method}()",
                             f"&NativeCountryRuntime::{method}"):
                    source.write_text(call + ";\n")
                    self.assertTrue(deps.country_write_errors(root, deps.measure_country_writes(root)))
            source.write_text("auto port = _country_runtime->procurement_port(); port.submit(intent);\n")
            self.assertFalse(deps.country_write_errors(root, {}))
            self.assertFalse(deps.measure(root))

    def test_header_relocation_requires_matching_reduction(self):
        header = "gdext/src/economy_runtime.h"
        source = header + "|economy->country|include:country_ai_core.h"
        target = "gdext/src/economy_runtime_country_ai.cpp|economy->country|include:country_ai_core.h"
        baseline = {"version": 1, "references": {source: 1}}
        # A pure addition fails even if called a relocation.
        with self.assertRaises(ValueError):
            deps.updated_baseline({source: 1, target: 1}, baseline, {target: header})
        with self.assertRaises(ValueError):
            deps.updated_baseline({target: 1}, baseline, {})
        moved = deps.updated_baseline({target: 1}, baseline, {target: header})
        self.assertEqual(moved["metrics"]["header_exposed"], 0)
        self.assertEqual(moved["metrics"]["total"], 1)
        self.assertEqual(moved["relocations"][target]["moved_from"], header)
        self.assertFalse(deps.baseline_errors(moved))
        self.assertFalse(deps.violations({target: 1}, moved["references"]))
        # Tightening must preserve provenance; later pure growth still fails.
        tightened = deps.updated_baseline({}, moved, {})
        self.assertEqual(tightened["relocations"], moved["relocations"])
        with self.assertRaises(ValueError):
            deps.updated_baseline({target: 2}, moved, {})
        with self.assertRaises(ValueError):
            deps.updated_baseline({target: 1}, baseline, {target: "gdext/src/other.h"})
        second = target.replace("_country_ai.cpp", "_configuration.cpp")
        with self.assertRaises(ValueError):
            deps.updated_baseline({target: 1, second: 1}, baseline,
                                  {target: header, second: header})
        wrong_symbol = target.replace("country_ai_core.h", "country_runtime.h")
        with self.assertRaises(ValueError):
            deps.updated_baseline({wrong_symbol: 1}, baseline, {wrong_symbol: header})

    def test_responsibility_header_move_preserves_owner_and_requires_reduction(self):
        original = "gdext/src/modifier_runtime.h"
        edge = "|modifier->country|type:CountryState"
        source = original + edge
        target = "gdext/src/modifier_runtime_country_state.h" + edge
        baseline = {"version": 1, "references": {source: 1}}

        moved = deps.updated_baseline({target: 1}, baseline, {target: original})
        self.assertEqual(moved["metrics"]["header_exposed"], 1)
        self.assertFalse(deps.baseline_errors(moved))

        for wrong_path in ("gdext/src/modifier_country_state.h",
                           "gdext/src/modifier_runtime_family_state.h",
                           "gdext/src/internal/modifier_runtime_country_state.h"):
            with self.subTest(path=wrong_path), self.assertRaises(ValueError):
                deps.updated_baseline({wrong_path + edge: 1}, baseline, {wrong_path + edge: original})
        with self.assertRaises(ValueError):
            deps.updated_baseline({source: 1, target: 1}, baseline, {target: original})
        with self.assertRaises(ValueError):
            deps.updated_baseline({target: 1}, baseline, {
                target: {"moved_from": original, "mode": "duplicate"},
            })

    def test_cpp_source_reader_expands_sibling_fragments_in_order(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory) / "owner"
            root.mkdir()
            source = root / "runtime.cpp"
            (root / "runtime_section_publish.inc").write_text(
                'prepare();\n#include "publication_body.inc"\npublish();\n')
            (root / "publication_body.inc").write_text("commit();\n")
            (root.parent / "runtime_section_external.inc").write_text("foreign();\n")
            source.write_text(
                '#include "runtime_section_publish.inc"\n'
                '#include "../runtime_section_external.inc"\n'
                '/*\n#include "runtime_section_missing.inc"\n*/\n'
                'auto text = R"doc(\n#include "runtime_section_in_text.inc"\n)doc";\n'
            )
            code = read_cpp_source(source)
            self.assertRegex(code, r"prepare\(\);\s+commit\(\);\s+publish\(\);")
            self.assertNotIn("foreign();", code)
            self.assertIn('#include "runtime_section_missing.inc"', code)
            self.assertIn('#include "runtime_section_in_text.inc"', code)
            (root / "publication_body.inc").unlink()
            with self.assertRaisesRegex(FileNotFoundError, "publication_body.inc"):
                read_cpp_source(source)
            (root / "publication_body.inc").write_text('#include "runtime_section_publish.inc"\n')
            with self.assertRaisesRegex(ValueError, "Circular C\\+\\+ source fragment"):
                read_cpp_source(source)

    def test_economy_cpp_relocation_requires_same_symbol_reduction(self):
        origin = "gdext/src/economy_runtime.cpp"
        source = origin + "|economy->country|type:NativeCountryRuntime"
        target = source.replace("economy_runtime.cpp", "economy_runtime_orders.cpp")
        second = target.replace("_orders.cpp", "_payments.cpp")
        baseline = {"version": 1, "references": {source: 2}}
        moved = deps.updated_baseline({source: 1, target: 1}, baseline, {target: origin})
        self.assertEqual(moved["metrics"]["total"], 2)
        self.assertEqual(moved["metrics"]["header_exposed"], 0)
        self.assertFalse(deps.baseline_errors(moved))
        # Copies, extra references, duplicate spending and unreviewed moves fail.
        for current, moves in (
                ({source: 2, target: 1}, {target: origin}),
                ({source: 1, target: 2}, {target: origin}),
                ({source: 1, target: 1, second: 1}, {target: origin, second: origin}),
                ({target: 2}, {})):
            with self.assertRaises(ValueError):
                deps.updated_baseline(current, baseline, moves)
        for invalid in ("gdext/other/economy_runtime.cpp", "gdext/src/country_runtime.cpp",
                        "gdext/src/economy_runtime_orders.cpp"):
            with self.assertRaises(ValueError):
                deps.updated_baseline({target: 2}, baseline, {target: invalid})
        for invalid_target in (target.replace("orders.cpp", "orders.h"),
                               target.replace("economy_runtime_orders", "economy_orders"),
                               target.replace("NativeCountryRuntime", "CountryTransaction")):
            with self.assertRaises(ValueError):
                deps.updated_baseline({invalid_target: 2}, baseline, {invalid_target: origin})
        # Declared provenance must also remain valid when loading the baseline.
        moved["references"][source] = 2
        moved["metrics"] = deps.metrics(moved["references"])
        self.assertTrue(deps.baseline_errors(moved))

    def test_internal_header_move_is_not_copy_or_new_dependency(self):
        origin = "gdext/src/economy_runtime.h"
        source = origin + "|economy->family|type:FamilyStore"
        target = source.replace("economy_runtime.h", "economy_runtime_internal_state.h")
        base = {"version": 1, "references": {source: 2}}
        result = deps.updated_baseline({target: 2}, base, {target: origin})
        self.assertEqual(result["metrics"]["header_exposed"], 2)
        for counts in ({source: 2, target: 2}, {target: 3}):
            with self.assertRaises(ValueError):
                deps.updated_baseline(counts, base, {target: origin})
        for wrong in (target.replace("internal_state", "other"),
                      target.replace("economy_runtime_internal", "country_internal")):
            with self.assertRaises(ValueError):
                deps.updated_baseline({wrong: 2}, base, {wrong: origin})

    def test_family_cpp_relocation_preserves_owner_and_reduction(self):
        origin = "gdext/src/economy_runtime_family_buff.cpp"
        source = origin + "|family->effect|type:EffectInputConsumers"
        target = source.replace("family_buff.cpp", "family_effect_inputs.cpp")
        second = target.replace("family_effect_inputs.cpp", "family_metrics.cpp")
        baseline = {"version": 1, "references": {source: 2}}
        moved = deps.updated_baseline({source: 1, target: 1}, baseline, {target: origin})
        self.assertEqual(moved["metrics"]["total"], 2)
        self.assertEqual(moved["metrics"]["header_exposed"], 0)
        self.assertEqual(moved["relocations"][target]["moved_from"], origin)
        self.assertFalse(deps.baseline_errors(moved))
        for current, moves in (
                ({source: 2, target: 1}, {target: origin}),
                ({source: 1, target: 2}, {target: origin}),
                ({source: 1, target: 1, second: 1},
                 {target: origin, second: origin}),
                ({target: 2}, {})):
            with self.subTest(current=current):
                with self.assertRaises(ValueError):
                    deps.updated_baseline(current, baseline, moves)
        for wrong in (
                target.replace("economy_runtime_family_effect_inputs", "economy_runtime_orders"),
                target.replace("economy_runtime_family_effect_inputs", "effect_runtime_inputs"),
                target.replace("gdext/src/", "gdext/other/"),
                target.replace("family_effect_inputs.cpp", "family_effect_inputs.h"),
                target.replace("EffectInputConsumers", "EffectMetricOverrideSet")):
            with self.subTest(target=wrong):
                with self.assertRaises(ValueError):
                    deps.updated_baseline({wrong: 2}, baseline, {wrong: origin})
        # A later baseline edit cannot erase the original source-reduction
        # requirement after this move has been accepted.
        moved["references"][source] = 2
        moved["metrics"] = deps.metrics(moved["references"])
        self.assertTrue(deps.baseline_errors(moved))

    def test_economy_leaf_reads_and_public_header_regressions(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "gdext/src/economy_runtime_procurement.cpp"
            source.parent.mkdir(parents=True)
            for method in ("has_technology", "copy_economy_snapshot", "state_hash",
                           "sample_economy_goods_audit", "new_unreviewed_query"):
                source.write_text(f"_country_runtime -> {method} ();\n")
                self.assertTrue(deps.violations(deps.measure(root), {}))
            source.write_text("country_reads().copy_economy_snapshot(snapshot);\n")
            self.assertFalse(deps.measure(root))
            header = source.with_suffix(".h")
            for include in ("country_ai_core.h", "country_runtime.h"):
                header.write_text(f'#include "{include}"\n')
                self.assertTrue(deps.violations(deps.measure(root), {}))

    def test_read_contract_is_counted_and_cannot_inflate_budgets(self):
        header = "gdext/src/economy_runtime.h|economy->country|type:NativeCountryRuntime"
        cpp = "gdext/src/economy_runtime.cpp|economy->country|type:NativeCountryRuntime"
        view = "gdext/src/economy_runtime.h|economy->country|include:country_read_view.h"
        baseline = {"version": 1, "references": {header: 1, cpp: 2}}
        contracted = deps.updated_baseline({cpp: 2}, baseline, {}, {view: 1})
        self.assertEqual(contracted["metrics"]["header_exposed"], 1)
        self.assertEqual(contracted["metrics"]["total"], 3)
        with self.assertRaises(ValueError):
            deps.updated_baseline({header: 1}, baseline, {}, {view: 1})
        with self.assertRaises(ValueError):
            deps.updated_baseline({cpp: 2}, baseline, {}, {view: 2})
        forged = view.replace("country_read_view.h", "country_runtime.h")
        with self.assertRaises(ValueError):
            deps.updated_baseline({cpp: 2}, baseline, {}, {forged: 1})
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "gdext/src/economy_runtime.h"
            source.parent.mkdir(parents=True)
            source.write_text('#include "country_read_view.h"\nCountryReadView view;\n')
            self.assertFalse(deps.measure(root))
            self.assertEqual(deps.metrics(deps.measure(root, include_contracts=True))["total"], 2)

    def test_module_api_rejects_new_internal_includes_and_stale_entries(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            src = root / "gdext/src"
            src.mkdir(parents=True)
            (src / "economy_api.h").write_text('#include <cstdint>\n#include "country_api.h"\nstruct EconomyApi {};\n')
            (src / "economy_runtime.h").write_text('#include "economy_api.h"\n')
            (src / "economy_runtime_market.cpp").write_text('#include "economy_runtime.h"\n')
            (src / "native_simulation_host.cpp").write_text('#include "economy_runtime.h"\n')
            (src / "ideology_runtime.cpp").write_text('#include "economy_runtime.h"\n')
            (src / "modifier_runtime.cpp").write_text('#include "economy_api.h"\n// #include "economy_runtime.h"\n')
            contract = {"module": "economy", "api_headers": ["economy_api.h"],
                        "internal_header_patterns": ["economy_runtime*.h"],
                        "owner_file_patterns": ["economy_*", "runtime_economy_*"],
                        "composition_roots": {"native_simulation_host.cpp": "host owns runtime"},
                        "legacy_includers": ["ideology_runtime.cpp"]}
            self.assertEqual(module_api.check_contract(root, contract), [])
            # A new peer reaching into internals is rejected.
            (src / "trigger_runtime.cpp").write_text('#include "economy_runtime_internal_state_members.h"\n')
            self.assertEqual(len(module_api.check_contract(root, contract)), 1)
            (src / "trigger_runtime.cpp").unlink()
            # Migrating a legacy peer without shrinking the list is rejected.
            (src / "ideology_runtime.cpp").write_text('#include "economy_api.h"\n')
            errors = module_api.check_contract(root, contract)
            self.assertTrue(any("stale entry ideology_runtime.cpp" in e for e in errors))
            contract["legacy_includers"] = []
            self.assertEqual(module_api.check_contract(root, contract), [])
            # The API header must not pull in internals.
            (src / "economy_api.h").write_text('#include "economy_runtime_internal_market_types.h"\n')
            self.assertEqual(len(module_api.check_contract(root, contract)), 1)
            (src / "economy_api.h").write_text('struct EconomyApi {};\n')
            # A composition root needs a written reason.
            contract["composition_roots"]["native_simulation_host.cpp"] = " "
            self.assertEqual(len(module_api.check_contract(root, contract)), 1)

    def test_module_api_forbidden_owner_includes_ratchet(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            src = root / "gdext/src"
            src.mkdir(parents=True)
            (src / "economy_api.h").write_text("struct EconomyApi {};\n")
            owner = src / "economy_runtime.cpp"
            owner.write_text('#include "native_simulation_host.h"\n')
            contract = {"module": "economy", "api_headers": ["economy_api.h"],
                        "internal_header_patterns": ["economy_runtime*.h"],
                        "owner_file_patterns": ["economy_*"],
                        "composition_roots": {}, "legacy_includers": [],
                        "forbidden_owner_includes": {
                            "patterns": ["native_simulation_host*.h"], "allowed": {}}}
            # A newly forbidden owner include is rejected.
            errors = module_api.check_contract(root, contract)
            self.assertTrue(any("forbidden owner header" in e for e in errors))
            # A temporary exception is accepted only with a reason.
            contract["forbidden_owner_includes"]["allowed"] = {
                "economy_runtime.cpp": "legacy host dependency pending port migration"}
            self.assertEqual(module_api.check_contract(root, contract), [])
            # Removing the include makes the exception stale.
            owner.write_text("struct EconomyRuntime {};\n")
            errors = module_api.check_contract(root, contract)
            self.assertTrue(any("stale forbidden owner entry" in e for e in errors))
            # An active exception without a reason is rejected.
            owner.write_text('#include "native_simulation_host.h"\n')
            contract["forbidden_owner_includes"]["allowed"]["economy_runtime.cpp"] = " "
            errors = module_api.check_contract(root, contract)
            self.assertTrue(any("forbidden owner entry economy_runtime.cpp lacks a reason" in e
                                for e in errors))
            # Owner API headers and angle-bracket includes cannot bypass the rule.
            contract["forbidden_owner_includes"]["allowed"] = {}
            owner.write_text('// #include "native_simulation_host.h"\n')
            (src / "economy_api.h").write_text(
                '#include <native_simulation_host_support.h>\n')
            errors = module_api.check_contract(root, contract)
            self.assertEqual(len(errors), 1)
            self.assertIn("economy_api.h includes forbidden owner header", errors[0])

    def test_module_api_shared_contract_headers_must_stay_leaf(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            src = root / "gdext/src"
            src.mkdir(parents=True)
            (src / "metric_mask.h").write_text('#include <cstdint>\nclass MetricMask {};\n')
            (src / "economy_api.h").write_text('#include <cstdint>\n#include "metric_mask.h"\nstruct EconomyApi {};\n')
            contract = {"module": "economy", "api_headers": ["economy_api.h"],
                        "internal_header_patterns": ["economy_runtime*.h"],
                        "owner_file_patterns": ["economy_*"], "composition_roots": {}, "legacy_includers": []}
            shared = {"metric_mask.h": "leaf value type"}
            # Unregistered: the API header may not include it.
            self.assertEqual(len(module_api.check_contract(root, contract)), 1)
            self.assertEqual(module_api.check_contract(root, contract, shared), [])
            self.assertEqual(module_api.check_shared(root, shared), [])
            # A shared header that grows an internal include is rejected.
            (src / "metric_mask.h").write_text('#include "economy_runtime.h"\nclass MetricMask {};\n')
            self.assertEqual(len(module_api.check_shared(root, shared)), 1)
            (src / "metric_mask.h").write_text('class MetricMask {};\n')
            # Reasons are mandatory and entries must exist.
            self.assertEqual(len(module_api.check_shared(root, {"metric_mask.h": " "})), 1)
            self.assertEqual(len(module_api.check_shared(root, {"missing.h": "x"})), 1)

    def test_module_api_angle_brackets_do_not_hide_project_headers(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            src = root / "gdext/src"
            src.mkdir(parents=True)
            (src / "economy_api.h").write_text('#include <cstdint>\n')
            (src / "economy_runtime.h").write_text('#pragma once\n')
            (src / "country_runtime.h").write_text('#pragma once\n')
            peer = src / "world_runtime_query.cpp"
            contract = {"module": "economy", "api_headers": ["economy_api.h"],
                        "internal_header_patterns": ["economy_runtime*.h"],
                        "owner_file_patterns": ["economy_*"],
                        "composition_roots": {}, "legacy_includers": []}
            for include in ['"economy_runtime.h"', '<economy_runtime.h>',
                            '<./economy_runtime.h>']:
                peer.write_text('#include ' + include + '\n')
                self.assertTrue(module_api.check_contract(root, contract), include)
            peer.write_text('#include <economy_api.h>\n')
            self.assertEqual(module_api.check_contract(root, contract), [])
            (src / "economy_api.h").write_text('#include <country_runtime.h>\n')
            self.assertTrue(module_api.check_contract(root, contract))
            (src / "metric_mask.h").write_text('#include <country_runtime.h>\n')
            self.assertTrue(module_api.check_shared(root, {"metric_mask.h": "value contract"}))
            (src / "metric_mask.h").write_text('#include <cstdint>\n')
            self.assertEqual(module_api.check_shared(root, {"metric_mask.h": "value contract"}), [])

    def test_api_header_references_are_contracts_but_forward_handles_are_not(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            src = root / "gdext/src"
            src.mkdir(parents=True)
            (src / "economy_api.h").write_text(
                "class NativeEconomyRuntime;\nstruct EconomyApi { struct EffectCommand { int x; }; };\n")
            (src / "modifier_runtime.cpp").write_text(
                '#include "economy_api.h"\nEconomyApi::EffectCommand c;\nNativeEconomyRuntime *rt;\n')
            debt = deps.measure(root)
            self.assertEqual(list(debt), ["gdext/src/modifier_runtime.cpp|modifier->economy|type:NativeEconomyRuntime"])
            everything = deps.measure(root, include_contracts=True)
            self.assertIn("gdext/src/modifier_runtime.cpp|modifier->economy|include:economy_api.h", everything)
            # A foreign internal include inside an API header stays debt.
            (src / "economy_api.h").write_text('#include "country_runtime.h"\nstruct EconomyApi {};\n')
            self.assertIn("gdext/src/economy_api.h|economy->country|include:country_runtime.h", deps.measure(root))
            symbols = deps.api_symbols(root)
            forged = {"version": 1, "references": {},
                      "contract_references": {"gdext/src/modifier_runtime.cpp|modifier->economy|include:economy_runtime.h": 1}}
            self.assertTrue(deps.baseline_errors(forged, symbols))

    def test_template_parameters_are_not_foreign_type_definitions(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            src = root / "gdext/src"
            src.mkdir(parents=True)
            (src / "economy_variable_record_codec.h").write_text(
                "template<class A, class B> void f(const std::pair<A, B> &value) {}\n"
                "template<class T> struct Record final : Base<T> { int x; };\n"
                "enum class Mode : int { ON };\nstruct ARealType {};\n")
            (src / "military_core_selftest.cpp").write_text(
                "const int32_t A = cell_at(5, 5); int B = A; ARealType real; Record row; Mode mode;\n")
            edges = deps.measure(root)
            prefix = "gdext/src/military_core_selftest.cpp|military->economy|type:"
            self.assertNotIn(prefix + "A", edges)
            self.assertNotIn(prefix + "B", edges)
            for name in ("ARealType", "Record", "Mode"):
                self.assertIn(prefix + name, edges)

    def test_military_core_rejects_foreign_and_godot_headers(self):
        contract = json.loads((module_api.CONTRACT_DIR / "military.json").read_text())
        contract["composition_roots"] = {}
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            src = root / "gdext/src"
            src.mkdir(parents=True)
            (src / "military_bridge.h").write_text('#include <cstdint>\n')
            owner = src / "military_core.cpp"
            owner.write_text('#include "military_bridge.h"\n#include <vector>\n')
            self.assertEqual(module_api.check_contract(root, contract), [])
            for target in ('"economy_runtime.h"', '<economy_runtime.h>',
                           '<godot_cpp/variant/dictionary.hpp>', '"godot_cpp/variant/dictionary.hpp"'):
                with self.subTest(target=target):
                    owner.write_text('#include ' + target + '\n')
                    errors = module_api.check_contract(root, contract)
                    self.assertEqual(len(errors), 1)
                    self.assertIn("forbidden owner header", errors[0])
            # Every migrated adapter must remain outside each peer's exceptions.
            adapters = ("world_ext_military.cpp", "world_ext_military_cell_stats.cpp",
                        "world_ext_economy_military.cpp")
            for module in ("economy", "country", "modifier"):
                peer = json.loads((module_api.CONTRACT_DIR / (module + ".json")).read_text())
                for adapter in adapters:
                    self.assertNotIn(adapter, peer["composition_roots"])
                    self.assertNotIn(adapter, peer["legacy_includers"])

    def test_shared_nested_names_do_not_invent_dependencies(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            folder = root / "gdext/src"
            folder.mkdir(parents=True)
            for domain in ("country", "economy"):
                (folder / f"{domain}_runtime.h").write_text(
                    f"class Native{domain.title()}Runtime {{ struct Command {{ int x; }}; Command command; }};\n")
            self.assertFalse(deps.measure(root))

    def test_switch_registry_rejects_raw_reads_unknown_names_and_dynamic_faults(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            folder = root / "gdext/src"
            folder.mkdir(parents=True)
            for relative in (switches.HEADER, switches.IMPLEMENTATION):
                (root / relative).write_text((switches.ROOT / relative).read_text())
            source = folder / "probe.cpp"
            baseline = {"raw_getenv": {}, "dynamic_faults": {}}
            for valid in ('pk::runtime_switch_value(pk::RuntimeSwitch::PK_GOLDEN_DOMAINS);',
                          'try_fault_injection("day.plan.before");',
                          '// getenv("FAKE")\nconst char *s = "try_fault_injection(fake)";'):
                source.write_text(valid)
                self.assertFalse(switches.inspect(root, baseline)[0])
            for invalid in ('std::getenv("PK_GOLDEN_DOMAINS");', 'auto read = &std::getenv;',
                            'pk::runtime_switch_value(pk::RuntimeSwitch::PK_UNREGISTERED);',
                            'pk::runtime_switch_value(other);',
                            'try_fault_injection("new.unregistered.point");',
                            'try_fault_injection(new_dynamic_name);'):
                source.write_text(invalid)
                self.assertTrue(switches.inspect(root, baseline)[0], invalid)
            source.write_text("")
            host = folder / "native_simulation_host.cpp"
            host.write_text('const char *runtime_domain_fault_tag(int domain) noexcept {\n'
                            'return "unregistered_domain";\n}\n')
            self.assertTrue(switches.inspect(root, baseline)[0])
            host.unlink()
            header = root / switches.HEADER
            header.write_text(header.read_text().replace("    COUNT", "    PK_UNREGISTERED,\n    COUNT"))
            self.assertTrue(switches.inspect(root, baseline)[0])

    def test_advancer_inventory_rejects_missing_fields_methods_and_header(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            host = root / advancers.HOST
            host.parent.mkdir(parents=True)
            host.write_text("var _runtime_known_cursor: int = 0\nfunc known(): pass\n")
            registry = {"version": 1, "advancers": [{
                "id": "known", "thread": "main", "reads": "committed state",
                "writes": "mirror", "trigger": "frame", "source": advancers.HOST,
                "entrypoint": "known", "host_fields": ["_runtime_known_cursor"],
                "host_methods": []}]}
            baseline = {"version": 1, "unregistered_fields": [], "unregistered_methods": []}
            header = root / advancers.HEADER
            header.parent.mkdir(parents=True)
            header.write_text(advancers.render_header(registry))
            self.assertFalse(advancers.violations(root, registry, baseline))
            original = host.read_text()
            host.write_text(original + "var _runtime_unregistered_cursor: int = 0\n")
            self.assertIn("unregistered fields: _runtime_unregistered_cursor",
                          advancers.violations(root, registry, baseline))
            # Existing debt may disappear; a different field may never replace it.
            baseline["unregistered_fields"] = ["_runtime_unregistered_cursor"]
            self.assertFalse(advancers.violations(root, registry, baseline))
            host.write_text(original)
            self.assertFalse(advancers.violations(root, registry, baseline))
            host.write_text(original + "var _runtime_new_pending_target_day: int = -1\n")
            self.assertIn("unregistered fields: _runtime_new_pending_target_day",
                          advancers.violations(root, registry, baseline))
            host.write_text(original + "func _drain_runtime_new_commits(): pass\n")
            self.assertIn("unregistered methods: _drain_runtime_new_commits",
                          advancers.violations(root, registry, baseline))
            host.write_text(original + '# var _runtime_fake_cursor = 0\n'
                            + 'var note = "var _runtime_fake_cursor = 0"\n')
            self.assertFalse(advancers.violations(root, registry, baseline))
            header.write_text(header.read_text() + "// drift\n")
            self.assertTrue(advancers.violations(root, registry, baseline))

    def test_replay_entrypoints_pin_cadence(self):
        root = Path(__file__).resolve().parents[2]
        marker = 'replay_cadence.gd").install'
        for relative in (
            "Project/project-keynes/tests/runtime/golden_day_hash_test.gd",
            "Project/project-keynes/tests/runtime/golden_external_advancers_test.gd",
            "Project/project-keynes/tests/runtime/committed_view_replay_test.gd",
        ):
            self.assertIn(marker, (root / relative).read_text(), relative)

    def test_save_section_contract_rejects_missing_guard_and_order(self):
        registry_path = saves.ROOT / "tools/ci/cpp_save_section_contracts.json"
        registry = json.loads(registry_path.read_text())
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "tools/ci").mkdir(parents=True)
            (root / "tools/ci/cpp_save_section_contracts.json").write_text(
                json.dumps(registry))
            for row in registry["sections"]:
                for field in ("source", "version_source"):
                    relative = row[field]
                    target = root / relative
                    target.parent.mkdir(parents=True, exist_ok=True)
                    original = saves.ROOT / relative
                    content = (read_cpp_source(original)
                               if target.suffix in {".cpp", ".h", ".inc"}
                               else original.read_text(encoding="utf-8"))
                    target.write_text(content, encoding="utf-8")
            self.assertFalse(saves.cpp_section_violations(root))
            for field, value, message in (("domain", "undeclared", "unique domains"),
                                          ("source", "missing.cpp", "missing save owner source")):
                invalid = json.loads(json.dumps(registry))
                council = next(row for row in invalid["sections"] if row["domain"] == "council")
                council[field] = value
                (root / "tools/ci/cpp_save_section_contracts.json").write_text(json.dumps(invalid))
                self.assertTrue(any(message in e for e in saves.cpp_section_violations(root)))
            broken = json.loads(json.dumps(registry))
            country = next(row for row in broken["sections"] if row["domain"] == "country")
            technology = next(row for row in broken["sections"]
                              if row["domain"] == "technology")
            country["version"] = 17
            technology["version"] = 17
            (root / "tools/ci/cpp_save_section_contracts.json").write_text(
                json.dumps(broken))
            version_errors = saves.cpp_section_violations(root)
            self.assertIn(
                "country version mismatch: registry 17 != source 22", version_errors)
            self.assertIn(
                "technology version mismatch: registry 17 != source 22", version_errors)
            (root / "tools/ci/cpp_save_section_contracts.json").write_text(
                json.dumps(registry))
            broken = json.loads(json.dumps(registry))
            broken["sections"][0].pop("version_source")
            (root / "tools/ci/cpp_save_section_contracts.json").write_text(
                json.dumps(broken))
            self.assertIn("climate missing version source: ",
                          saves.cpp_section_violations(root))
            broken = json.loads(json.dumps(registry))
            broken["sections"][0]["version_token"] = "MISSING_CLIMATE_SECTION_ABI"
            (root / "tools/ci/cpp_save_section_contracts.json").write_text(
                json.dumps(broken))
            self.assertIn("climate version token has no literal: MISSING_CLIMATE_SECTION_ABI",
                          saves.cpp_section_violations(root))
            (root / "tools/ci/cpp_save_section_contracts.json").write_text(
                json.dumps(registry))
            broken = json.loads(json.dumps(registry))
            family = next(row for row in broken["sections"] if row["domain"] == "family")
            economy = next(row for row in broken["sections"] if row["domain"] == "economy")
            family["version"] = economy["version"] + 1
            (root / "tools/ci/cpp_save_section_contracts.json").write_text(json.dumps(broken))
            self.assertIn("same tag has inconsistent versions", saves.cpp_section_violations(root))
            broken = json.loads(json.dumps(registry))
            broken["restore_order"] = list(reversed(broken["restore_order"]))
            (root / "tools/ci/cpp_save_section_contracts.json").write_text(
                json.dumps(broken))
            self.assertTrue(saves.cpp_section_violations(root))
            broken = json.loads(json.dumps(registry))
            broken["sections"][0]["tokens"].append("missing_version_reject_guard")
            (root / "tools/ci/cpp_save_section_contracts.json").write_text(
                json.dumps(broken))
            self.assertTrue(saves.cpp_section_violations(root))


    def test_skill_sources_reject_missing_manifests_and_tracked_mirrors(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            subprocess.run(["git", "init", "-q", str(root)], check=True)
            self.assertEqual(skill_mirrors.check(root), (0, ["no tracked skills/<name>/SKILL.md files"]))

            source = root / "skills/example/SKILL.md"
            source.parent.mkdir(parents=True)
            source.write_text("# Example\n")
            subprocess.run(["git", "-C", str(root), "add", "skills"], check=True)
            self.assertEqual(skill_mirrors.check(root), (1, []))

            mirror = root / ".agents/skills/example/SKILL.md"
            mirror.parent.mkdir(parents=True)
            mirror.write_text("# Example\n")
            self.assertEqual(skill_mirrors.check(root), (1, []))
            subprocess.run(["git", "-C", str(root), "add", "-f", ".agents"], check=True)
            mirror.unlink()
            source.unlink()
            count, problems = skill_mirrors.check(root)
            self.assertEqual(count, 1)
            self.assertEqual(problems, [
                "tracked tool mirror: .agents/skills/example/SKILL.md; edit the source in skills/",
                "skill source missing from checkout: skills/example/SKILL.md",
            ])

    def script_access_tree(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        src = root / "gdext/src"
        src.mkdir(parents=True)
        (root / "tools/ci").mkdir(parents=True)
        (src / "world_ext.h").write_text("class DCWorldExt {};\n")
        modules = {"economy": ["world_ext_economy.cpp"], "country": ["world_ext_country.cpp"]}
        for module, names in (("economy", ["alpha", "native_only"]), ("country", ["beta"])):
            (src / f"world_ext_{module}.cpp").write_text(
                "\n".join(f"int DCWorldExt::{name}() {{ return 0; }}" for name in names))
            (src / f"world_ext_bind_{module}.cpp").write_text(
                "\n".join(f'ClassDB::bind_method(D_METHOD("{name}"), &DCWorldExt::{name});' for name in names))
            (root / script_access.PROJECT / f"scripts/{module}").mkdir(parents=True)
        (root / world_ext_bindings.TABLE).write_text(json.dumps({
            "bind_file_pattern": "gdext/src/world_ext_bind_{module}.cpp", "modules": modules,
            "script_dirs": {m: [f"scripts/{m}"] for m in modules}}))
        (root / script_access.BASELINE).write_text("{}\n")
        return root

    def write_access_script(self, root, file, source):
        path = root / script_access.PROJECT / file
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(source)
        return path

    def access_cli(self, root, *args):
        return subprocess.run([sys.executable, str(world_ext_bindings.ROOT / "tools/ci/check_script_native_access.py"),
                               "--root", str(root), *args], capture_output=True, text=True)

    def test_script_native_access_repository_baseline(self):
        result = self.access_cli(world_ext_bindings.ROOT)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("0 problems", result.stdout)

    def test_script_native_access_ratchet_and_write_cannot_increase(self):
        root = self.script_access_tree()
        path = self.write_access_script(root, "scripts/ui/probe.gd", "ext.alpha()\n")
        file = path.relative_to(root).as_posix()
        baseline_path = root / script_access.BASELINE
        baseline_path.write_text(json.dumps({file: {"economy": 1}}))
        self.assertEqual(self.access_cli(root).returncode, 0)
        frozen = baseline_path.read_text()
        path.write_text('ext.alpha()\next.call("alpha")\n')
        for args in ((), ("--write-baseline",)):
            result = self.access_cli(root, *args)
            self.assertEqual(result.returncode, 1)
            self.assertIn("economy: 2 > baseline 1", result.stderr)
            self.assertEqual(baseline_path.read_text(), frozen)
        path.write_text("ext.beta()\n")
        result = self.access_cli(root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("country: 1 > baseline 0", result.stderr)
        path.write_text("")
        result = self.access_cli(root)
        self.assertEqual(result.returncode, 0)
        self.assertIn("can tighten baseline", result.stdout)
        self.assertEqual(self.access_cli(root, "--write-baseline").returncode, 0)
        self.assertEqual(json.loads(baseline_path.read_text()), {})
        path.write_text("ext.alpha()\n")
        baseline_path.unlink()
        self.assertEqual(self.access_cli(root).returncode, 1)
        self.assertEqual(self.access_cli(root, "--write-baseline").returncode, 0)
        self.assertEqual(json.loads(baseline_path.read_text()), {file: {"economy": 1}})
        other = self.write_access_script(root, "scripts/ui/new.gd", "ext.alpha()\n")
        self.assertIn(other.relative_to(root).as_posix(), self.access_cli(root).stderr)

    def test_script_native_access_allowed_directory_and_facade_boundary(self):
        root = self.script_access_tree()
        self.write_access_script(root, "scripts/economy/nested/client.gd", 'ext.alpha()\next.callv("alpha", [])\n')
        self.assertEqual(self.access_cli(root).returncode, 0)
        self.write_access_script(root, "scripts/economy/economy_facade.gd", 'ext.alpha()\next.has_method("beta")\n')
        refs, problems, _ = script_access.inspect(root)
        self.assertEqual(problems, [])
        self.assertEqual(script_access.measure(refs), {
            script_access.PROJECT + "/scripts/economy/economy_facade.gd": {"country": 1}})
        self.assertEqual(self.access_cli(root).returncode, 1)
        dirs = {"visual": ["scripts/rendering"], "bake_encoders": ["scripts/rendering/bakers"]}
        self.assertTrue(script_access.allowed("scripts/rendering/bakers/client.gd", "visual", dirs))
        self.assertFalse(script_access.allowed("scripts/rendering/bakers/atlas_facade.gd", "visual", dirs))
        self.assertTrue(script_access.allowed("scripts/rendering/bakers/atlas_facade.gd", "bake_encoders", dirs))
        self.assertFalse(script_access.allowed("scripts/rendering_extra/client.gd", "visual", dirs))
        self.assertTrue(script_access.allowed("scripts/main.gd", "demo", {"demo": ["scripts/main.gd"]}))
        self.assertFalse(script_access.allowed("scripts/main_other.gd", "demo", {"demo": ["scripts/main.gd"]}))
        shared = {"core": ["scripts/game"], "runtime": ["scripts/game"]}
        self.assertTrue(script_access.allowed("scripts/game/runtime_facade.gd", "runtime", shared))
        self.assertFalse(script_access.allowed("scripts/game/runtime_facade.gd", "core", shared))
        self.assertFalse(script_access.allowed("scripts/game/unknown_facade.gd", "core", shared))

    def test_script_native_access_receiver_rules_and_all_literal_forms(self):
        root = self.script_access_tree()
        source = '''func alpha(): pass
func beta(): pass
var created := ClassDB.instantiate("DCWorldExt")
var typed: DCWorldExt
func check(param: DCWorldExt):
    created.alpha()
    typed.alpha()
    param.alpha()
    self._data_core_world_ext.alpha()
    host.world_ext.alpha()
    _ext.alpha()
    world.alpha()
    dc.alpha()
    ext_obj.alpha()
    ext.has_method("alpha")
    ext.call('alpha', 1)
    ext.callv(&"alpha", [])
    Callable(self.world_ext, "alpha")
    Callable(
        created,
        &"alpha"
    )
    created.call_deferred("alpha")
    facade.alpha()
    facade.call("alpha")
    Callable(facade, "alpha")
    var named = "alpha"
    facade.native_only()
    facade.call("native_only")
    var deferred_name = "native_only"
'''
        self.write_access_script(root, "scripts/ui/client.gd", source)
        refs, problems, _ = script_access.inspect(root)
        self.assertEqual(problems, [])
        self.assertEqual(len(refs), 22)
        self.assertEqual(sum(r.a for r in refs), 15)
        self.assertEqual(sum(r.b for r in refs), 3)
        self.assertEqual(sum(not r.counted for r in refs), 4)
        self.assertEqual(sum(r.counted for r in refs), 18)
        self.assertEqual(sum(r.kind == "string" and r.a for r in refs), 6)

    def test_script_native_access_excludes_comments_quoted_code_and_test_definitions(self):
        root = self.script_access_tree()
        for folder in ("tests", "addons", ".godot", "scripts/nested/tests"):
            self.write_access_script(root, folder + "/ignored.gd", "func native_only(): pass\next.alpha()\n")
        self.write_access_script(root, "scripts/ui/client.gd", '''# ext.alpha() and "native_only"
var code = "facade.alpha() and func native_only():"
var doc = """ext.beta()
func native_only(): pass
"""
var escaped = "a \\" native_only" # ext.beta()
facade.native_only()
''')
        refs, problems, files = script_access.inspect(root)
        self.assertEqual(problems, [])
        self.assertEqual(files, 1)
        self.assertEqual([(r.name, r.a, r.b) for r in refs], [("native_only", False, True)])

    def test_script_native_access_rejects_bad_directory_registration(self):
        root = self.script_access_tree()
        path = root / world_ext_bindings.TABLE
        table = json.loads(path.read_text())
        for entries in (None, [], ["scripts/missing"], ["../outside"], ["/absolute"]):
            with self.subTest(entries=entries):
                table["script_dirs"]["economy"] = entries
                path.write_text(json.dumps(table))
                self.assertEqual(self.access_cli(root).returncode, 1)
        self.assertTrue(script_access.baseline_errors({"file": {"economy": -1}}))
        self.assertTrue(script_access.baseline_errors({"file": {"economy": True}}))
        self.assertTrue(script_access.baseline_errors([]))

    def test_world_ext_binding_guard_repository(self):
        self.assertEqual(binding_guard.violations(world_ext_bindings.ROOT), [])

    def test_world_ext_binding_guard_rejects_misplaced_and_entry_bindings(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            src = root / "gdext/src"
            src.mkdir(parents=True)
            (root / "tools/ci").mkdir(parents=True)
            (root / world_ext_bindings.TABLE).write_text(json.dumps({
                "bind_entry": "gdext/src/world_ext_bind_methods.cpp",
                "bind_file_pattern": "gdext/src/world_ext_bind_{module}.cpp",
                "modules": {"core": ["world_ext.h"], "a": ["world_ext_a.cpp"]}}))
            (src / "world_ext.h").write_text("class DCWorldExt {};\n")
            (src / "world_ext_a.cpp").write_text("int DCWorldExt::alpha(int x) { return x; }\n")
            entry = src / "world_ext_bind_methods.cpp"
            original = ("void DCWorldExt::_bind_methods() {\n"
                        "    _bind_core_methods();\n    _bind_a_methods();\n}\n")
            entry.write_text(original)
            binding = '    ClassDB::bind_method(D_METHOD("alpha", "x"), &DCWorldExt::alpha, DEFVAL(0));\n'
            core, a = src / "world_ext_bind_core.cpp", src / "world_ext_bind_a.cpp"
            core.write_text("void DCWorldExt::_bind_core_methods() {}\n")
            a.write_text("void DCWorldExt::_bind_a_methods() {\n" + binding + "}\n")
            self.assertEqual(binding_guard.violations(root), [])
            self.assertEqual(world_ext_bindings.inventory(root)[0][0]["bind_file"],
                             "gdext/src/world_ext_bind_a.cpp")
            # Move rather than copy it: uniqueness alone cannot catch this error.
            a.write_text("void DCWorldExt::_bind_a_methods() {}\n")
            core.write_text("void DCWorldExt::_bind_core_methods() {\n" + binding + "}\n")
            self.assertTrue(any("belongs to module a" in p for p in binding_guard.violations(root)))
            core.write_text("void DCWorldExt::_bind_core_methods() {}\n")
            entry.write_text(original.replace("    _bind_core_methods();", binding + "    _bind_core_methods();"))
            self.assertTrue(any("bind_method must only" in p for p in binding_guard.violations(root)))
            # Exercise the CLI's nonzero exit and actionable diagnostic too.
            result = subprocess.run([sys.executable, str(world_ext_bindings.ROOT / "tools/ci/check_world_ext_bindings.py"),
                                     "--root", str(root)], capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("bind_method must only", result.stderr)
            entry.write_text(original.replace("    _bind_a_methods();", "    // _bind_a_methods();"))
            self.assertTrue(any("called 0 times" in p for p in binding_guard.violations(root)))
            entry.write_text(original.replace("    _bind_a_methods();", "    _bind_a_methods(); _bind_a_methods();"))
            self.assertTrue(any("called 2 times" in p for p in binding_guard.violations(root)))
            entry.write_text(original)
            a.unlink()
            self.assertTrue(any("missing module binding file" in p for p in binding_guard.violations(root)))
            a.write_text("void DCWorldExt::_bind_a_methods() {}\n")
            (src / "world_ext_bind_extra.cpp").write_text("// no bindings\n")
            self.assertTrue(any("unexpected module binding file" in p for p in binding_guard.violations(root)))

    def test_world_ext_binding_inventory_maps_every_binding(self):
        def tree(table_modules, extra_cpp=""):
            tmp = tempfile.TemporaryDirectory()
            root = Path(tmp.name)
            (root / "gdext/src").mkdir(parents=True)
            (root / "tools/ci").mkdir(parents=True)
            (root / "gdext/src/world_ext.h").write_text("class DCWorldExt { int inline_one() const { return 1; } };\n")
            (root / "gdext/src/world_ext_a.cpp").write_text(
                "int DCWorldExt::alpha(int x) {\n    return x;\n}\n" + extra_cpp)
            (root / "gdext/src/world_ext_bind_a.cpp").write_text(
                'void DCWorldExt::_bind_a_methods() {\n'
                '    ClassDB::bind_method(D_METHOD("alpha", "x"), &DCWorldExt::alpha, DEFVAL(0));\n'
                '    ClassDB::bind_method(\n        D_METHOD("inline_one"),\n        &DCWorldExt::inline_one);\n}\n')
            (root / "tools/ci/world_ext_binding_modules.json").write_text(json.dumps({
                "bind_entry": "gdext/src/world_ext_bind_methods.cpp",
                "bind_file_pattern": "gdext/src/world_ext_bind_{module}.cpp", "modules": table_modules,
                "test_only": [], "keep_unreferenced": {}}))
            (root / "gdext/src/world_ext_bind_core.cpp").write_text('void DCWorldExt::_bind_core_methods() {}\n')
            return tmp, root

        tmp, root = tree({"core": ["world_ext.h"], "a": ["world_ext_a.cpp"]})
        with tmp:
            bindings, problems = world_ext_bindings.inventory(root)
            self.assertEqual(problems, [])
            by_name = {b["name"]: b for b in bindings}
            self.assertEqual(by_name["alpha"]["module"], "a")
            self.assertEqual(by_name["alpha"]["args"], ["x"])
            self.assertEqual(by_name["alpha"]["defaults"], 1)
            self.assertEqual(by_name["inline_one"]["file"], "world_ext.h")
        tmp, root = tree({"core": ["world_ext.h"]})
        with tmp:
            self.assertTrue(any("not assigned" in p for p in world_ext_bindings.inventory(root)[1]))
        tmp, root = tree({"core": ["world_ext.h"], "a": ["world_ext_a.cpp", "world_ext_gone.cpp"]})
        with tmp:
            self.assertTrue(any("missing file" in p for p in world_ext_bindings.inventory(root)[1]))

if __name__ == "__main__":
    unittest.main()
