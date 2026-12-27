#include "world_ext.h"
#include "country_ai_runtime.h"
#include "country_core_apply.h"

#include <godot_cpp/variant/utility_functions.hpp>

#include <algorithm>
#include <array>
#include <limits>
#include <string>
#include <vector>

namespace pk {

using namespace godot;

bool DCWorldExt::runtime_country_ai_self_test() const {
    const auto fail = [](const char *what) {
        UtilityFunctions::printerr(String("[country ai self-test] ") + String(what));
        return false;
    };
    CountryAiPrediction buffer{};
    buffer[4]=buffer[5]=buffer[20]=buffer[21]=1;
    if (!country_ai_guarded_forecast(1,buffer) || country_ai_guarded_forecast(0,buffer))
        return fail("guarded_score");
    for (int offset : {0,16}) for (int k=0;k<6;++k) {
        auto unsafe=buffer;
        unsafe[offset+k]=k==1 ? 1 : k>=4 ? 0 : -1;
        if (country_ai_guarded_forecast(1,unsafe)) return fail("guarded_safety_veto");
    }
    // Curves and utility composition.
    CountryAiCurve linear;
    linear.x0 = 0; linear.x1 = 100;
    if (country_ai_eval_curve(linear, 50) != COUNTRY_AI_Q16 / 2) return fail("linear_mid");
    if (country_ai_eval_curve(linear, -5) != 0 || country_ai_eval_curve(linear, 500) != COUNTRY_AI_Q16)
        return fail("linear_clamp");
    CountryAiCurve inverse = linear;
    inverse.y0_q16 = COUNTRY_AI_Q16; inverse.y1_q16 = 0;
    if (country_ai_eval_curve(inverse, 100) != 0) return fail("inverse");
    const int32_t ones[3] = {COUNTRY_AI_Q16, COUNTRY_AI_Q16, COUNTRY_AI_Q16};
    if (country_ai_combine_scores(ones, 3) != COUNTRY_AI_Q16) return fail("combine_one");
    const int32_t zero[2] = {COUNTRY_AI_Q16, 0};
    if (country_ai_combine_scores(zero, 2) != 0) return fail("combine_zero_veto");
    std::array<int32_t, COUNTRY_AI_DOMAIN_COUNT> weights{};
    if (!country_ai_normalize_weights({{1, 1, 1, 0}}, weights) ||
        weights[0] + weights[1] + weights[2] + weights[3] != 10000 || weights[3] != 0)
        return fail("weights_sum");

    // Synthetic world: 2 countries (slot 0 = player, excluded), 4 techs.
    RuntimeCountryPodCatalog pod;
    pod.catalog_hash = 77;
    pod.technology_count = 4;
    pod.technology_words = 1;
    pod.research_conditions_complete = true;
    pod.technology_costs = {10, 20, 30, 50};
    pod.technology_domains = {0, 1, 2, 0};
    pod.technology_flags = {0, 0, 0, 0};
    pod.prerequisite_offsets = {0, 0, 1, 2, 2};
    pod.prerequisites = {0, 1};
    pod.milestone_offsets = {0, 0, 0, 0, 2};
    pod.milestone_candidates = {1, 2};
    pod.milestone_required_counts = {0, 0, 0, 1};
    pod.entry_milestone_indices = {-1, -1, -1, -1};
    pod.research_condition_offsets = {0, 0, 0, 0, 0};
    RuntimeCountryPodSnapshot state;
    state.cell_count = 6;
    state.country_count = 2;
    state.technology_words = 1;
    state.technology_count = 4;
    state.catalog_hash = 77;
    state.country_active = {1, 1};
    state.country_generation = {1, 1};
    state.territory_count = {1, 2};
    state.country_cash = {1000000, 1000000};
    state.cell_country_slot = {0, 1, 1, -1, -1, -1};
    state.territory_offsets = {0, 1, 3};
    state.territory_cells = {0, 1, 2};
    state.country_technologies = {1, 1};
    state.country_discovered = {0xf, 0xf};
    state.country_pending_technologies = {0, 0};
    state.research_queues.assign(2 * 4 * 8, -1);
    state.research_queue_lengths.assign(8, 0);
    state.research_weights_bp = {2500, 2500, 2500, 2500, 2500, 2500, 2500, 2500};
    state.research_auto_purchase = {0, 0};
    state.country_tax_defaults.assign(10, 0);
    state.country_tax_default_modes.assign(10, 0);
    state.country_state_version = {0, 0};
    state.research_deferred_points = {0, 0};
    state.is_water = {0, 0, 0, 0, 0, 1};
    CountryAiCatalog catalog;
    catalog.seed = 9;
    CountryAiPersonality personality;
    personality.tax_min_bp = {{0, 0, 0, 0, 0}};
    personality.tax_max_bp = {{2000, 2000, 2000, 0, 0}};
    personality.tax_initial_bp = {{500, 300, 400, 0, 0}};
    catalog.personalities.push_back(personality);
    for (CountryAiAgendaDef &agenda : catalog.agendas) agenda.consideration_count = 0;
    CountryAiEconomyDigest digest;
    CountryAiEconomyRow row;
    row.country_handle = (uint64_t{1} << 32) | 1u;
    row.population = 100;
    row.satisfaction_q16 = COUNTRY_AI_Q16 * 3 / 4;
    digest.rows.push_back(row);
    const std::vector<int32_t> neighbors = {
        1, -1, -1, -1, -1, -1,  0, 2, -1, -1, -1, -1,  1, 3, -1, -1, -1, -1,
        2, 4, -1, -1, -1, -1,  3, 5, -1, -1, -1, -1,  4, -1, -1, -1, -1, -1};
    const auto run = [&](CountryAiRuntime &runtime, std::vector<CountryAiCommand> &out_commands) {
        std::string error;
        if (!runtime.configure(catalog, error)) return false;
        runtime.set_mode(CountryAiMode::ACTIVE);
        runtime.set_excluded_handles({(uint64_t{1} << 32) | 0u});
        runtime.set_topology(neighbors, {});
        if (!runtime.plan(1, state, pod, &digest, out_commands)) return false;
        runtime.commit(1);
        return true;
    };
    {
        CountryAiRuntime unarmed;
        std::string error;
        std::vector<CountryAiCommand> none;
        unarmed.configure(catalog, error);
        unarmed.set_mode(CountryAiMode::ACTIVE);
        if (unarmed.due(1) || unarmed.plan(1, state, pod, &digest, none))
            return fail("unarmed_planned");
    }
    CountryAiRuntime a, b;
    std::vector<CountryAiCommand> ca, cb;
    if (!run(a, ca) || !run(b, cb)) return fail("plan_failed");
    if (ca.empty()) return fail("no_commands");
    bool enqueue_tech1 = false;
    for (const CountryAiCommand &c : ca) {
        if (c.target_handle != ((uint64_t{1} << 32) | 1u)) return fail("player_controlled");
        enqueue_tech1 = enqueue_tech1 || (c.opcode == 6 && c.aux == 1 && c.domain == 1);
        RuntimeCountryPodPlan plan;
        RuntimeCountryPodSnapshot scratch = state;
        std::string error;
        const RuntimeCountryCommand rc = CountryAiRuntime::to_runtime_command(c, 1, 0);
        if (!country_core_apply_command(scratch, pod, rc, plan, error))
            return fail((std::string("command_invalid:") + error).c_str());
    }
    if (!enqueue_tech1) return fail("goal_path_missing");
    if (a.report().command_hash != b.report().command_hash || a.state_hash() != b.state_hash())
        return fail("nondeterministic");
    const std::vector<uint8_t> blob = a.encode();
    CountryAiRuntime c;
    std::string error;
    c.configure(catalog, error);
    c.set_topology(neighbors, {});
    if (!c.restore(blob.data(), blob.size(), error)) return fail(error.c_str());
    if (c.state_hash() != a.state_hash()) return fail("restore_hash");
    for (size_t offset : {size_t(4),size_t(8),size_t(9),size_t(13),blob.size()-1}) {
        auto corrupt=blob;
        corrupt[offset]^=1;
        if (c.restore(corrupt.data(),corrupt.size(),error) || c.encode()!=blob)
            return fail("pkai_corrupt_or_partial_install");
    }
    {
        AiExperiment missing;
        missing.policy=AiPolicy::HYBRID;
        if (c.configure(catalog,error,missing) || c.encode()!=blob) return fail("missing_model");
    }
    {
        CountryAiCatalog other = catalog;
        other.seed = catalog.seed + 1;
        CountryAiRuntime mismatched;
        mismatched.configure(other, error);
        mismatched.set_topology(neighbors, {});
        if (mismatched.restore(blob.data(), blob.size(), error) || error != "catalog_hash_mismatch")
            return fail("catalog_mismatch_accepted");
    }
    std::vector<CountryAiCommand> next_a, next_c;
    c.set_mode(CountryAiMode::ACTIVE);
    c.set_topology(neighbors, {});
    const bool planned_a = a.plan(4, state, pod, &digest, next_a);
    const bool planned_c = c.plan(4, state, pod, &digest, next_c);
    if (!planned_a || planned_a != planned_c || next_a.size() != next_c.size())
        return fail("restore_divergence");
    a.commit(4);
    c.commit(4);
    if (a.state_hash() != c.state_hash()) return fail("restore_state_divergence");

    // Compare isolated complete bundles. Day 49: tax + research + land due.
    {
        auto environment=digest;
        environment.rows[0].population=300;
        environment.rows[0].family_count=3;
        environment.rows[0].essentials_q16=COUNTRY_AI_Q16;
        environment.cell_population={0,250,50,0,0,0};
        for (int arm=0;arm<=1;++arm) {
            CountryAiRuntime branch;
            AiExperiment experiment;
            experiment.day=49; experiment.slot=1; experiment.action=arm;
            branch.set_topology(neighbors,{});
            if (!branch.configure(catalog,error,experiment) || !branch.restore(blob.data(),blob.size(),error))
                return fail("branch_configure");
            branch.set_mode(CountryAiMode::ACTIVE);
            std::vector<CountryAiCommand> cmds;
            if (!branch.plan(49,state,pod,&environment,cmds)) return fail("branch_plan");
            const auto committed=branch.commit(49);
            const auto records=branch.drain_records(8);
            if (records.size()!=1 || records[0].experiment_trace.empty()) return fail("branch_trace");
            if (!arm && (!cmds.empty() || !committed.procurement.empty() || !committed.colonization.empty()))
                return fail("unchosen_action_leak");
            if (arm && (cmds.empty() || committed.colonization.size()!=1)) return fail("branch_baseline");
        }
    }
    // Food subsidy: on above the hungry threshold, only on food building
    // types, applied as ordinary overrides, and cleared once hunger recedes.
    {
        constexpr int32_t inherit = std::numeric_limits<int32_t>::min();
        RuntimeCountryPodSnapshot fed = state;
        fed.building_type_count = 3;
        fed.country_business_tax_overrides.assign(6, inherit);
        fed.country_business_tax_mode_overrides.assign(6, inherit);
        CountryAiEconomyDigest hungry = digest;
        hungry.food_building_types = {1, 0, 1};
        hungry.rows[0].hungry_share_q16 = COUNTRY_AI_Q16 / 4;
        CountryAiRuntime s;
        std::vector<CountryAiCommand> cmds;
        s.configure(catalog, error);
        s.set_mode(CountryAiMode::ACTIVE);
        s.set_excluded_handles({(uint64_t{1} << 32) | 0u});
        if (!s.plan(1, fed, pod, &hungry, cmds)) return fail("subsidy_first_plan");
        s.commit(1);
        if (!s.plan(4, fed, pod, &hungry, cmds)) return fail("subsidy_plan");
        s.commit(4);
        int32_t on = 0;
        RuntimeCountryPodPlan plan;
        for (uint32_t i = 0; i < cmds.size(); ++i) {
            if (cmds[i].opcode != 12) continue;
            if (cmds[i].tax_kind != 2 || cmds[i].tax_item == 1 ||
                cmds[i].tax_rate_bp != catalog.subsidy_food_rate_bp)
                return fail("subsidy_command_shape");
            if (!country_core_apply_command(fed, pod, CountryAiRuntime::to_runtime_command(cmds[i], 4, i),
                                            plan, error))
                return fail((std::string("subsidy_apply:") + error).c_str());
            ++on;
        }
        if (on != 2 || fed.country_business_tax_overrides[3] != catalog.subsidy_food_rate_bp ||
            fed.country_business_tax_overrides[4] != inherit)
            return fail("subsidy_not_applied");
        // In the hysteresis band a targeted business cut and clearing
        // existing food overrides may be compared as one complete bundle.
        // Probe first without selecting it, then replay that exact arm.
        auto joint = [&](int day, int business_bp, int arm, int &index) {
            auto snapshot=fed;
            snapshot.country_tax_defaults[COUNTRY_AI_TAX_KIND_COUNT+2]=business_bp;
            auto env=hungry;
            env.rows[0].hungry_share_q16=(catalog.subsidy_on_hungry_share_q16+
                                         catalog.subsidy_off_hungry_share_q16)/2;
            AiExperiment exp;
            exp.day=day; exp.slot=1; exp.action=arm;
            CountryAiRuntime branch;
            branch.set_topology(neighbors,{});
            if (!branch.configure(catalog,error,exp) || !branch.restore(blob.data(),blob.size(),error)) return false;
            branch.set_mode(CountryAiMode::ACTIVE);
            std::vector<CountryAiCommand> commands;
            if (!branch.plan(day,snapshot,pod,&env,commands)) return false;
            branch.commit(day);
            const auto records=branch.drain_records(8);
            if (records.size()!=1) return false;
            const auto &trace=records[0].experiment_trace;
            const auto pos=trace.find(";6 ");
            const int count=int(std::count(trace.begin(),trace.end(),';'));
            if (count<1 || count>16) return false;
            index=pos==std::string::npos ? -1 : int(std::count(trace.begin(),trace.begin()+pos,';'));
            if (!arm) return commands.empty();
            if (index!=arm) return false;
            int cuts=0,cleared=0;
            for (const auto &cmd:commands) {
                if (cmd.opcode==11 && cmd.tax_kind==2 && cmd.tax_rate_bp==business_bp-200) ++cuts;
                if (cmd.opcode==13 && cmd.tax_kind==2) ++cleared;
            }
            return cuts==1 && cleared==2;
        };
        int option=-1,selected=-1;
        if (!joint(49,1000,0,option) || option<1 || !joint(49,1000,option,selected))
            return fail("joint_business_subsidy");
        if (!joint(4,1000,0,option) || option!=-1 || !joint(49,0,0,option) || option!=-1)
            return fail("joint_business_ineligible");
        hungry.rows[0].hungry_share_q16 = 0;
        if (!s.plan(9, fed, pod, &hungry, cmds)) return fail("subsidy_off_plan");
        s.commit(9);
        int32_t off = 0;
        for (uint32_t i = 0; i < cmds.size(); ++i) {
            if (cmds[i].opcode != 13) continue;
            if (!country_core_apply_command(fed, pod, CountryAiRuntime::to_runtime_command(cmds[i], 9, i),
                                            plan, error))
                return fail((std::string("subsidy_clear:") + error).c_str());
            ++off;
        }
        if (off != 2 || fed.country_business_tax_overrides[3] != inherit)
            return fail("subsidy_not_cleared");
    }
    // Political regime advancement + treasury-sponsored civil construction.
    {
        CountryAiCatalog bad = catalog;
        bad.treasury_build_days = 0;
        if (country_ai_validate_catalog(bad, error)) return fail("bad_treasury_days_accepted");
        bad = catalog;
        bad.treasury_build_budget_share_bp = 10001;
        if (country_ai_validate_catalog(bad, error)) return fail("bad_treasury_share_accepted");
        bad = catalog;
        bad.treasury_build_max_per_eval = 9;
        if (country_ai_validate_catalog(bad, error)) return fail("bad_treasury_max_accepted");
        bad = catalog;
        bad.production_output_factor_q16 = COUNTRY_AI_Q16 - 1;
        if (country_ai_validate_catalog(bad, error)) return fail("bad_prod_factor_low_accepted");
        bad = catalog;
        bad.production_output_factor_q16 = COUNTRY_AI_Q16 * 10 + 1;
        if (country_ai_validate_catalog(bad, error)) return fail("bad_prod_factor_high_accepted");

        RuntimeCountryPodCatalog rpod = pod;
        rpod.political_regime_ids = {"early_clan", "local_council", "classical_liberalism"};
        rpod.political_regime_capability_bits = {
            CountryApi::CAP_TREASURY_CONSTRUCTION, 0u, CountryApi::CAP_DOMESTIC_FREE_MIGRATION};
        rpod.political_regime_required_technology_ids = {-1, 1, 2};

        RuntimeCountryPodSnapshot rstate = state;
        rstate.country_political_regime_ids = {0, 0};
        rstate.country_political_regime_capabilities = {
            CountryApi::CAP_TREASURY_CONSTRUCTION, CountryApi::CAP_TREASURY_CONSTRUCTION};

        CountryAiEconomyDigest rdig = digest;
        rdig.rows[0].essentials_q16 = COUNTRY_AI_Q16;
        rdig.rows[0].hungry_share_q16 = 0;
        CountryAiTreasuryBuildCandidate c_econ;
        c_econ.country_handle = (uint64_t{1} << 32) | 1u;
        c_econ.cell = 1;
        c_econ.type_id = 2;
        c_econ.cash_required = 100000;
        c_econ.score = 9000;
        c_econ.is_food = 0;
        CountryAiTreasuryBuildCandidate c_food;
        c_food.country_handle = (uint64_t{1} << 32) | 1u;
        c_food.cell = 2;
        c_food.type_id = 0;
        c_food.cash_required = 80000;
        c_food.score = 5000;
        c_food.is_food = 1;
        rdig.treasury_build_candidates = {c_econ, c_food};

        CountryAiCatalog rcat = catalog;
        rcat.treasury_build_days = 5;
        rcat.production_output_factor_q16 = COUNTRY_AI_Q16 * 3 / 2;
        CountryAiRuntime r;
        std::vector<CountryAiCommand> cmds;
        if (!r.configure(rcat, error)) return fail("regime_configure");
        r.set_mode(CountryAiMode::ACTIVE);
        r.set_excluded_handles({(uint64_t{1} << 32) | 0u});
        // Day 1 (first think): tech 1 not completed, must NOT switch regime.
        if (!r.plan(1, rstate, rpod, &rdig, cmds)) return fail("regime_plan_day1");
        for (const auto &cmd : cmds)
            if (cmd.opcode == CountryApi::COMMAND_SET_POLITICAL_REGIME)
                return fail("regime_switched_while_locked");
        auto res1 = r.commit(1);
        if (!res1.construction.empty()) return fail("construction_on_first_day");
        if (!res1.family_preferences_changed || res1.family_preferences.size() != 1u ||
            res1.family_preferences[0].country_handle != ((uint64_t{1} << 32) | 1u) ||
            res1.family_preferences[0].production_output_factor_q16 != COUNTRY_AI_Q16 * 3 / 2)
            return fail("ai_production_factor_not_propagated");

        // Day 4: (4 + 1) % 5 == 0 -> treasury build due; picks highest-score non-food when not hungry.
        if (!r.plan(4, rstate, rpod, &rdig, cmds)) return fail("build_plan_day4");
        auto res4 = r.commit(4);
        if (res4.construction.size() != 1u || res4.construction[0].type_id != 2 ||
            res4.construction[0].cell != 1 || res4.construction[0].day != 5 ||
            static_cast<int64_t>(res4.construction[0].sequence) < 0)
            return fail("treasury_build_econ_pick");

        // Day 9: hungry -> prioritizes food candidate despite lower raw score.
        rdig.rows[0].hungry_share_q16 = COUNTRY_AI_Q16 / 4;
        if (!r.plan(9, rstate, rpod, &rdig, cmds)) return fail("build_plan_day9");
        auto res9 = r.commit(9);
        if (res9.construction.size() != 1u || res9.construction[0].type_id != 0 ||
            res9.construction[0].cell != 2)
            return fail("treasury_build_food_priority");

        // Day 14: cash below floor -> refuses treasury build.
        rstate.country_cash[1] = 0;
        if (!r.plan(14, rstate, rpod, &rdig, cmds)) return fail("build_plan_day14");
        auto res14 = r.commit(14);
        if (!res14.construction.empty()) return fail("treasury_build_zero_cash_not_refused");

        RuntimeCountryPodSnapshot lib_state = rstate;
        // Day 34 (strategy_days=30 elapsed): tech 1 completed -> switches to local_council.
        rstate.country_cash[1] = 1000000;
        rstate.country_technologies[1] |= (uint64_t{1} << 1);
        if (!r.plan(34, rstate, rpod, &rdig, cmds)) return fail("regime_plan_day34");
        bool switched_council = false;
        RuntimeCountryPodPlan rplan;
        for (uint32_t i = 0; i < cmds.size(); ++i) {
            if (cmds[i].opcode != CountryApi::COMMAND_SET_POLITICAL_REGIME) continue;
            if (cmds[i].stable_id != "local_council") return fail("regime_wrong_target_council");
            if (!country_core_apply_command(rstate, rpod,
                    CountryAiRuntime::to_runtime_command(cmds[i], 34, i), rplan, error))
                return fail((std::string("regime_apply_council:") + error).c_str());
            switched_council = true;
        }
        r.commit(34);
        if (!switched_council || rstate.country_political_regime_ids[1] != 1 ||
            (rstate.country_political_regime_capabilities[1] & CountryApi::CAP_TREASURY_CONSTRUCTION) != 0u)
            return fail("regime_council_not_applied");

        // Day 39: after switching to local_council (no CAP_TREASURY_CONSTRUCTION), no treasury build.
        if (!r.plan(39, rstate, rpod, &rdig, cmds)) return fail("build_plan_day39");
        auto res39 = r.commit(39);
        if (!res39.construction.empty()) return fail("treasury_build_after_leaving_clan");

        // Both laws require a technology and have equal rank. Unlocking a
        // peer must not churn the incumbent law during the next review.
        rstate.country_technologies[1] |= (uint64_t{1} << 2);
        if (!r.plan(64, rstate, rpod, &rdig, cmds)) return fail("regime_plan_day64");
        for (const auto &cmd : cmds)
            if (cmd.opcode == CountryApi::COMMAND_SET_POLITICAL_REGIME)
                return fail("regime_switched_equal_rank");
        r.commit(64);

        // Independent branch from the original clan: only tech 2 unlocks.
        // Verify the alternative is actually emitted and applied, too.
        CountryAiRuntime lib;
        if (!lib.configure(rcat, error)) return fail("regime_lib_configure");
        lib.set_mode(CountryAiMode::ACTIVE);
        lib.set_excluded_handles({(uint64_t{1} << 32) | 0u});
        lib_state.country_cash[1] = 1000000;
        lib_state.country_technologies[1] |= (uint64_t{1} << 2);
        if (!lib.plan(64, lib_state, rpod, &rdig, cmds)) return fail("regime_lib_plan_day64");
        RuntimeCountryPodPlan lib_plan;
        bool switched_lib = false;
        for (uint32_t i = 0; i < cmds.size(); ++i) {
            if (cmds[i].opcode != CountryApi::COMMAND_SET_POLITICAL_REGIME) continue;
            if (cmds[i].stable_id != "classical_liberalism") return fail("regime_wrong_target_lib");
            if (!country_core_apply_command(lib_state, rpod,
                    CountryAiRuntime::to_runtime_command(cmds[i], 64, i), lib_plan, error))
                return fail((std::string("regime_apply_lib:") + error).c_str());
            switched_lib = true;
        }
        lib.commit(64);
        if (!switched_lib || lib_state.country_political_regime_ids[1] != 2)
            return fail("regime_lib_not_applied");
    }
    return true;
}

} // namespace pk
