#include "advisory_council.h"

#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>

namespace pk {
using namespace godot;

Dictionary run_council_tests() {
    Dictionary out;
    Array errors;
    auto check = [&](bool ok, const char *name) {
        if (!ok) errors.push_back(String::utf8(name));
    };

    // 1. Quiet state produces zero hints and clean access flags.
    {
        Dictionary facts;
        facts["capital"] = 10;
        facts["politics"] = true;
        facts["military"] = true;
        facts["diplomacy"] = false;
        facts["unemployed"] = 0;
        facts["vacancies"] = 5;
        Dictionary studies;
        studies[1] = Dictionary();
        facts["studies"] = studies;
        const Dictionary frame = AdvisoryCouncil::evaluate(7, 12, 365, facts);
        check(int64_t(frame["country"]) == 7 && int64_t(frame["day"]) == 12, "quiet_header");
        check(bool(frame["politics"]) && bool(frame["military"]) && !bool(frame["diplomacy"]), "quiet_access");
        check(Array(frame["hints"]).is_empty(), "quiet_no_hints");
    }

    // 2. Priority ordering and Top-3 cap across all 6 triggers.
    {
        Dictionary facts;
        facts["capital"] = 10;
        facts["politics"] = false;
        facts["military"] = false;
        facts["diplomacy"] = true;
        facts["reward_pending"] = true;
        facts["era_status"] = "ready";
        facts["war_tech"] = 4;
        facts["war_status"] = "available";
        facts["research"] = 4;
        Dictionary studies;
        studies[2] = Dictionary();
        facts["studies"] = studies;
        Dictionary source;
        source["cell"] = 10;
        source["type"] = 9;
        source["quote"] = 50000;
        facts["research_source"] = source;
        Dictionary shortage;
        shortage["good"] = 3;
        shortage["percent"] = 42;
        facts["shortage"] = shortage;
        facts["unemployed"] = 25;
        facts["vacancies"] = 0;
        facts["employment_type"] = 6;
        facts["finance_type"] = 8;
        Dictionary site;
        site["cell"] = 11;
        site["source"] = 10;
        site["travel"] = 9;
        site["maximum"] = 30;
        Array frontier;
        frontier.push_back(site);
        facts["frontier"] = frontier;

        const Dictionary frame = AdvisoryCouncil::evaluate(7, 20, 365, facts);
        const Array hints = frame["hints"];
        check(hints.size() == 3, "top3_cap");
        check(String(Dictionary(hints[0])["id"]) == "era:reward", "top1_era_reward");
        check(String(Dictionary(hints[1])["id"]) == "science:war", "top2_science_war");
        check(String(Dictionary(hints[2])["id"]) == "science:supply:9", "top3_science_supply");
        const Dictionary industry_picks = frame["industry_picks"];
        check(int64_t(industry_picks["employment_type"]) == 6 && int64_t(industry_picks["finance_type"]) == 8,
            "industry_picks_exposed");
    }

    // 3. Lower-priority triggers surface on non-capital focus city & new-build pick.
    {
        Dictionary facts;
        facts["capital"] = 10;
        facts["politics"] = false;
        facts["military"] = true;
        facts["work_cell"] = 22;
        facts["unemployed"] = 18;
        facts["vacancies"] = 0;
        facts["employment_type"] = 5;
        facts["employment_is_new"] = true;
        Dictionary studies;
        studies[1] = Dictionary();
        facts["studies"] = studies;
        Dictionary shortage;
        shortage["good"] = 2;
        shortage["cell"] = 22;
        shortage["percent"] = 35;
        facts["shortage"] = shortage;
        Dictionary site;
        site["cell"] = 14;
        site["source"] = 10;
        site["travel"] = 7;
        site["maximum"] = 20;
        Array frontier;
        frontier.push_back(site);
        facts["frontier"] = frontier;
        Dictionary speakers;
        Array cap_speakers;
        Dictionary cap_a; cap_a["person"] = String::utf8("林知远"); cap_a["family"] = String::utf8("洛川林氏");
        cap_speakers.push_back(cap_a);
        speakers[int64_t(10)] = cap_speakers;
        Array out_speakers;
        Dictionary out_a; out_a["person"] = String::utf8("陈景明"); out_a["family"] = String::utf8("青溪陈氏");
        Dictionary out_b; out_b["person"] = String::utf8("周承安"); out_b["family"] = String::utf8("青溪周氏");
        out_speakers.push_back(out_a);
        out_speakers.push_back(out_b);
        speakers[int64_t(22)] = out_speakers;
        facts["speakers"] = speakers;
        Dictionary city_names;
        city_names[int64_t(10)] = String::utf8("洛川");
        city_names[int64_t(22)] = String::utf8("青溪");
        facts["city_names"] = city_names;

        const Dictionary frame = AdvisoryCouncil::evaluate(7, 25, 365, facts);
        const Array hints = frame["hints"];
        check(hints.size() == 3, "mid_triggers_count");
        check(String(Dictionary(hints[0])["id"]) == "money:shortage:2" && int64_t(Dictionary(hints[0])["cell"]) == 22, "shortage_first");
        check(String(Dictionary(hints[1])["id"]) == "work:jobs:22:5" && String(Dictionary(hints[1])["action"]) == "build_pick", "work_new_build_second");
        check(String(Dictionary(hints[2])["id"]) == "land:second:14", "land_third");
        check(String(Dictionary(hints[0]).get("city", "")) == String::utf8("青溪"), "shortage_carries_city_name");
        check(String(Dictionary(hints[2]).get("city", "")) == String::utf8("洛川"), "land_carries_source_city_name");
        check(String(Dictionary(Dictionary(hints[0]).get("speaker", Dictionary())).get("person", "")) == String::utf8("陈景明"), "shortage_uses_city_speaker_1");
        check(String(Dictionary(Dictionary(hints[1]).get("speaker", Dictionary())).get("person", "")) == String::utf8("周承安"), "work_rotates_city_speaker_2");
        check(String(Dictionary(Dictionary(hints[2]).get("speaker", Dictionary())).get("person", "")) == String::utf8("林知远"), "land_uses_source_cell_speaker");
    }

    // 4. Research idle trigger when queue is empty and war_bands is not available.
    {
        Dictionary facts;
        facts["capital"] = 10;
        facts["research"] = 12;
        PackedInt32Array opts;
        opts.push_back(12);
        opts.push_back(13);
        facts["research_options"] = opts;
        const Dictionary frame = AdvisoryCouncil::evaluate(7, 30, 365, facts);
        const Array hints = frame["hints"];
        check(hints.size() == 1 && String(Dictionary(hints[0])["id"]) == "science:idle:12", "science_idle");
        const Dictionary picks = frame["tech_picks"];
        check(PackedInt32Array(picks["recommended"]).has(13), "tech_picks_has_options");
    }

    // 5. Existing-industry expand routes to cell build_pick and carries macro+micro metadata.
    {
        Dictionary facts;
        facts["capital"] = 10;
        facts["can_build_civil"] = true;
        facts["unemployed"] = 13;
        facts["vacancies"] = 0;
        facts["jobs"] = 40;
        facts["employment_type"] = 5;
        facts["employment_is_new"] = false;
        facts["employment_seats"] = 6;
        facts["employment_shortage_good"] = 3;
        facts["employment_shortage_percent"] = 22;
        Dictionary studies;
        studies[1] = Dictionary();
        facts["studies"] = studies;
        const Dictionary frame = AdvisoryCouncil::evaluate(7, 32, 365, facts);
        const Array hints = frame["hints"];
        check(hints.size() == 1, "expand_count");
        const Dictionary h = hints[0];
        const Dictionary meta = h["meta"];
        check(String(h["reason"]) == "expand_industry" && String(h["action"]) == "build_pick", "expand_routes_to_build_pick");
        check(int64_t(meta["jobs"]) == 40 && int64_t(meta["seats"]) == 6 && int64_t(meta["shortage_percent"]) == 22, "expand_macro_micro_meta");
        check(bool(frame["can_build_civil"]), "frame_exposes_can_build_civil_true");
    }

    // 6. Regime without civil construction routes unemployed to industry without build picks.
    {
        Dictionary facts;
        facts["capital"] = 10;
        facts["diplomacy"] = true;
        facts["can_build_civil"] = false;
        facts["unemployed"] = 15;
        facts["vacancies"] = 0;
        facts["jobs"] = 30;
        facts["employment_type"] = 5;
        facts["finance_type"] = 6;
        Dictionary studies;
        studies[1] = Dictionary();
        facts["studies"] = studies;
        const Dictionary frame = AdvisoryCouncil::evaluate(7, 35, 365, facts);
        const Array hints = frame["hints"];
        check(hints.size() == 1, "restricted_count");
        const Dictionary h = hints[0];
        const Dictionary meta = h["meta"];
        const Dictionary picks = frame["industry_picks"];
        check(!bool(frame["can_build_civil"]), "frame_exposes_can_build_civil_false");
        check(String(h["reason"]) == "unemployed_restricted" && String(h["action"]) == "industry", "restricted_routes_to_industry");
        check(int64_t(h["subject"]) == -1 && bool(meta["has_diplomacy"]), "restricted_carries_diplomacy_without_build_pick");
        check(int64_t(picks["employment_type"]) == -1 && int64_t(picks["finance_type"]) == -1, "restricted_clears_industry_build_picks");
    }

    // 7. Missing discovered natural resource: unowned recommends site colonization (and deduplicates frontier).
    {
        Dictionary facts;
        facts["capital"] = 10;
        facts["politics"] = true;
        facts["military"] = true;
        facts["diplomacy"] = true;
        Dictionary studies;
        studies[1] = Dictionary();
        facts["studies"] = studies;
        Dictionary disc;
        disc["resource_id"] = "iron_ore";
        disc["resource_index"] = 7;
        disc["cell"] = 42;
        disc["source"] = 10;
        disc["owned"] = false;
        disc["travel"] = 6;
        disc["maximum"] = 25;
        facts["resource_discovery"] = disc;
        Dictionary site;
        site["cell"] = 42;
        site["source"] = 10;
        site["travel"] = 6;
        site["maximum"] = 25;
        Array frontier;
        frontier.push_back(site);
        facts["frontier"] = frontier;
        const Dictionary frame = AdvisoryCouncil::evaluate(7, 40, 365, facts);
        const Array hints = frame["hints"];
        check(hints.size() == 1, "resource_colonize_dedupes_same_frontier_cell");
        const Dictionary h = hints[0];
        check(String(h["id"]) == "land:resource_colonize:iron_ore" &&
              String(h["reason"]) == "resource_colonize" &&
              String(h["action"]) == "site" &&
              int64_t(h["cell"]) == 42, "resource_colonize_payload");
        check(!Dictionary(frame.get("resource_discovery", Dictionary())).is_empty(),
            "resource_colonize_exposes_metadata");
    }

    // 8. Missing discovered natural resource on foreign cell recommends trade (or geography if diplomacy locked).
    {
        Dictionary facts;
        facts["capital"] = 10;
        facts["politics"] = true;
        facts["military"] = true;
        facts["diplomacy"] = true;
        Dictionary studies;
        studies[1] = Dictionary();
        facts["studies"] = studies;
        Dictionary disc;
        disc["resource_id"] = "salt";
        disc["resource_index"] = 12;
        disc["cell"] = 88;
        disc["source"] = 10;
        disc["owned"] = true;
        disc["owner"] = int64_t(123456);
        facts["resource_discovery"] = disc;
        const Dictionary frame_open = AdvisoryCouncil::evaluate(7, 41, 365, facts);
        const Dictionary h_open = Array(frame_open["hints"])[0];
        check(String(h_open["id"]) == "land:resource_trade:salt" &&
              String(h_open["reason"]) == "resource_trade" &&
              String(h_open["action"]) == "trade_country" &&
              int64_t(h_open["subject"]) == 123456 &&
              int64_t(h_open["cell"]) == 88, "resource_trade_routes_to_diplomacy");

        facts["diplomacy"] = false;
        const Dictionary frame_locked = AdvisoryCouncil::evaluate(7, 42, 365, facts);
        const Dictionary h_locked = Array(frame_locked["hints"])[0];
        check(String(h_locked["action"]) == "geography", "resource_trade_falls_back_when_diplomacy_locked");
    }

    // 9. Stratum unrest (protest=2, demonstration=3, rebellion=4) priorities & routing.
    {
        Dictionary facts;
        facts["capital"] = 10;
        facts["politics"] = true;
        facts["military"] = true;
        facts["diplomacy"] = true;
        Dictionary studies;
        studies[1] = Dictionary();
        facts["studies"] = studies;
        Dictionary unrest;
        unrest["cell"] = 31;
        unrest["profession"] = 2;
        unrest["profession_id"] = "peasant";
        unrest["stage"] = 3;
        unrest["org_percent"] = 72;
        unrest["sat_percent"] = 24;
        facts["unrest"] = unrest;
        Dictionary shortage;
        shortage["good"] = 3;
        shortage["percent"] = 40;
        facts["shortage"] = shortage;
        const Dictionary frame = AdvisoryCouncil::evaluate(7, 45, 365, facts);
        const Array hints = frame["hints"];
        check(hints.size() == 2, "unrest_and_shortage_count");
        const Dictionary top = hints[0];
        check(String(top["id"]) == "people:unrest:31:3" &&
              String(top["reason"]) == "stratum_unrest" &&
              String(top["action"]) == "population" &&
              int64_t(top["cell"]) == 31 &&
              int64_t(top["priority"]) == 88, "unrest_demo_outranks_shortage");
        // Rebellion outranks demonstration.
        unrest["stage"] = 4;
        facts["unrest"] = unrest;
        const Dictionary reb = Array(AdvisoryCouncil::evaluate(7, 46, 365, facts)["hints"])[0];
        check(int64_t(reb["priority"]) == 92, "unrest_rebellion_priority_92");
        // Stage 1 (mild discontent) does not emit an alert.
        unrest["stage"] = 1;
        facts["unrest"] = unrest;
        const Dictionary calm = Array(AdvisoryCouncil::evaluate(7, 47, 365, facts)["hints"])[0];
        check(String(calm["reason"]) == "shortage", "unrest_stage_1_ignored");
    }

    // 10. Investment stalled, price high/low, and export advantage ordering & routing.
    {
        Dictionary facts;
        facts["capital"] = 10;
        facts["politics"] = true;
        facts["military"] = true;
        facts["diplomacy"] = true;
        Dictionary studies;
        studies[1] = Dictionary();
        facts["studies"] = studies;
        Dictionary inv;
        inv["cell"] = 10;
        inv["reason"] = 9; // TARGET_MARGIN
        inv["blocked_units"] = 6;
        inv["total_units"] = 8;
        inv["percent"] = 75;
        facts["investment_stalled"] = inv;
        Dictionary pa;
        pa["cell"] = 10;
        pa["good"] = 5;
        pa["high"] = true;
        pa["percent"] = 68;
        pa["price"] = 16800;
        pa["anchor"] = 10000;
        facts["price_alert"] = pa;
        Dictionary exp;
        exp["cell"] = 10;
        exp["partner_cell"] = 55;
        exp["owner"] = int64_t(777);
        exp["good"] = 4;
        exp["spread_percent"] = 42;
        exp["local_price"] = 10000;
        exp["foreign_price"] = 14200;
        facts["export_advantage"] = exp;
        const Dictionary frame = AdvisoryCouncil::evaluate(7, 50, 365, facts);
        const Array hints = frame["hints"];
        check(hints.size() == 3, "econ_signals_top3");
        check(String(Dictionary(hints[0])["reason"]) == "investment_stalled" &&
              String(Dictionary(hints[0])["action"]) == "industry", "investment_stalled_first");
        check(String(Dictionary(hints[1])["reason"]) == "price_high" &&
              String(Dictionary(hints[1])["action"]) == "market", "price_high_second");
        check(String(Dictionary(hints[2])["reason"]) == "export_advantage" &&
              String(Dictionary(hints[2])["action"]) == "trade_country" &&
              int64_t(Dictionary(hints[2])["subject"]) == 777, "export_adv_third_diplomacy");

        // Price low & diplomacy-locked export advantage fallback to local market.
        pa["high"] = false;
        pa["percent"] = 40;
        facts["price_alert"] = pa;
        facts["diplomacy"] = false;
        const Array hints2 = AdvisoryCouncil::evaluate(7, 51, 365, facts)["hints"];
        check(String(Dictionary(hints2[1])["reason"]) == "price_low", "price_low_reason");
        check(String(Dictionary(hints2[2])["action"]) == "market" &&
              int64_t(Dictionary(hints2[2])["subject"]) == 4, "export_adv_fallback_market");
    }

    out["ok"] = errors.is_empty();
    out["errors"] = errors;
    return out;
}

} // namespace pk
