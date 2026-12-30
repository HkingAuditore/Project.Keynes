#include "advisory_council.h"

#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <algorithm>
#include <map>
#include <vector>

namespace pk {
using namespace godot;

namespace {

constexpr int MAX_HINTS = 3;

struct CandidateHint {
    int priority = 0;
    int order = 0;
    Dictionary payload;
};

Dictionary make_hint(const String &id, const String &domain, int priority,
        const String &reason, const String &action, int64_t cell = -1,
        int64_t subject = -1, const Dictionary &meta = Dictionary()) {
    Dictionary hint;
    hint["id"] = id;
    hint["domain"] = domain;
    hint["priority"] = priority;
    hint["reason"] = reason;
    hint["action"] = action;
    hint["cell"] = cell;
    hint["subject"] = subject;
    if (!meta.is_empty()) hint["meta"] = meta;
    return hint;
}

} // namespace

Dictionary AdvisoryCouncil::evaluate(int64_t owner, int64_t date, int64_t year_days,
        const Dictionary &facts) {
    Dictionary result;
    result["country"] = owner;
    result["day"] = date;
    result["year_length"] = year_days > 0 ? year_days : 365;
    const bool politics = bool(facts.get("politics", false));
    const bool military = bool(facts.get("military", false));
    const bool diplomacy = bool(facts.get("diplomacy", false));
    const String war_status = facts.get("war_status", "");
    result["politics"] = politics;
    result["military"] = military;
    result["diplomacy"] = diplomacy;
    result["war_status"] = war_status;
    result["can_build_civil"] = bool(facts.get("can_build_civil", true));

    std::vector<CandidateHint> candidates;
    int next_order = 0;
    auto push = [&](int priority, const Dictionary &hint) {
        candidates.push_back({priority, next_order++, hint});
    };

    const int64_t capital = int64_t(facts.get("capital", -1));

    // Rule 1: Era reward pending or ready to advance.
    const bool reward_pending = bool(facts.get("reward_pending", false));
    const String era_status = facts.get("era_status", "");
    if (reward_pending) {
        push(100, make_hint("era:reward", "era", 100, "reward", "era"));
    } else if (era_status == "ready") {
        push(95, make_hint("era:ready", "era", 95, "ready", "era"));
    }

    // Rule 2: Research queue idle or war_bands available to study.
    const Dictionary studies = facts.get("studies", Dictionary());
    const PackedInt32Array research_options = facts.get("research_options", PackedInt32Array());
    const int64_t war_tech = int64_t(facts.get("war_tech", -1));
    const int64_t primary_tech = int64_t(facts.get("research", -1));
    if (!military && war_status == "available" && war_tech >= 0) {
        push(90, make_hint("science:war", "science", 90, "war_available", "technology", -1, war_tech));
    } else if (studies.is_empty() && primary_tech >= 0) {
        push(85, make_hint("science:idle:" + String::num_int64(primary_tech), "science", 85,
            "idle", "technology", -1, primary_tech));
    }

    // Rule 3: Research funded but zero spent last epoch (missing producer or materials).
    const Dictionary research_source = facts.get("research_source", Dictionary());
    if (!studies.is_empty() && !research_source.is_empty()) {
        const int64_t source_cell = int64_t(research_source.get("cell", capital));
        const int64_t source_type = int64_t(research_source.get("type", -1));
        if (source_cell >= 0 && source_type >= 0) {
            const bool has_quote = research_source.has("quote");
            Dictionary meta;
            if (has_quote) {
                meta["quote"] = research_source["quote"];
            } else {
                meta["good"] = research_source.get("good", -1);
                meta["missing"] = research_source.get("missing", 0);
            }
            push(80, make_hint("science:supply:" + String::num_int64(source_type), "science", 80,
                has_quote ? "supply_build" : "supply_material",
                has_quote ? "producer" : "market", source_cell, source_type, meta));
        }
    }

    // Rule 4: Focus city severe market shortage (>= 25% unmet demand).
    const Dictionary shortage = facts.get("shortage", Dictionary());
    const int64_t shortage_cell = int64_t(shortage.get("cell", capital));
    if (shortage_cell >= 0 && !shortage.is_empty() && int64_t(shortage.get("good", -1)) >= 0) {
        const int64_t good_id = int64_t(shortage["good"]);
        Dictionary meta;
        meta["percent"] = shortage.get("percent", 0);
        push(75, make_hint("money:shortage:" + String::num_int64(good_id), "money", 75,
            "shortage", "market", shortage_cell, good_id, meta));
    }

    // Rule 5: Focus city unemployed > 0 and vacancies == 0 (shortage-aware build/expand,
    // respecting whether the current political regime allows direct civil construction).
    const int64_t work_cell = int64_t(facts.get("work_cell", capital));
    const int64_t unemployed = int64_t(facts.get("unemployed", 0));
    const int64_t vacancies = int64_t(facts.get("vacancies", 0));
    const int64_t jobs = int64_t(facts.get("jobs", 0));
    const int64_t total_pop = int64_t(facts.get("total_population", 0));
    const bool can_build_civil = bool(facts.get("can_build_civil", true));
    const int64_t employment_type = can_build_civil ? int64_t(facts.get("employment_type", -1)) : -1;
    const int64_t finance_type = can_build_civil ? int64_t(facts.get("finance_type", -1)) : -1;
    const bool employment_is_new = can_build_civil && bool(facts.get("employment_is_new", false));
    if (work_cell >= 0 && unemployed > 0 && vacancies <= 0) {
        const int64_t pick = employment_type >= 0 ? employment_type : finance_type;
        const bool is_new = employment_type >= 0 && employment_is_new;
        Dictionary meta;
        meta["unemployed"] = unemployed;
        meta["jobs"] = jobs;
        meta["vacancies"] = vacancies;
        if (total_pop > 0) meta["total_population"] = total_pop;
        meta["can_build"] = can_build_civil;
        if (pick >= 0) meta["building_type"] = pick;
        if (is_new) meta["is_new"] = true;
        if (pick >= 0 && pick == employment_type) {
            const int64_t seats = int64_t(facts.get("employment_seats", 0));
            if (seats > 0) meta["seats"] = seats;
            const int64_t sg = int64_t(facts.get("employment_shortage_good", -1));
            const int64_t sp = int64_t(facts.get("employment_shortage_percent", 0));
            if (sg >= 0 && sp > 0) {
                meta["shortage_good"] = sg;
                meta["shortage_percent"] = sp;
            }
        }
        const String reason = !can_build_civil ? String("unemployed_restricted")
            : (pick < 0 ? String("unemployed")
            : (is_new ? String("build_industry") : String("expand_industry")));
        const String action = !can_build_civil ? String("industry")
            : (pick >= 0 ? String("build_pick") : String("buildings"));
        if (!can_build_civil && diplomacy) meta["has_diplomacy"] = true;
        push(70, make_hint("work:jobs:" + String::num_int64(work_cell) + ":" + String::num_int64(pick), "work", 70,
            reason, action, work_cell, pick, meta));
    }

    // Rule 6: Colonizable frontier cell available (higher priority before 2nd settlement).
    const Array frontier = facts.get("frontier", Array());
    if (capital >= 0 && !frontier.is_empty()) {
        const Dictionary site = frontier[0];
        const int64_t target = int64_t(site.get("cell", -1));
        if (target >= 0) {
            Dictionary meta;
            meta["travel"] = site.get("travel", 0);
            meta["source"] = site.get("source", capital);
            meta["maximum"] = site.get("maximum", 0);
            const int prio = politics ? 50 : 65;
            push(prio, make_hint((politics ? "land:expand:" : "land:second:") + String::num_int64(target),
                "land", prio, politics ? "expand" : "second", "site", target, -1, meta));
        }
    }

    std::stable_sort(candidates.begin(), candidates.end(),
        [](const CandidateHint &a, const CandidateHint &b) {
            return a.priority != b.priority ? a.priority > b.priority : a.order < b.order;
        });

    const Dictionary speakers = facts.get("speakers", Dictionary());
    const Dictionary city_names = facts.get("city_names", Dictionary());
    std::map<int64_t, int> used_speakers;
    auto hint_cell = [&](const Dictionary &hint) -> int64_t {
        if (String(hint.get("domain", "")) == "land") {
            const Dictionary meta = hint.get("meta", Dictionary());
            return int64_t(meta.get("source", capital));
        }
        const int64_t cell = int64_t(hint.get("cell", -1));
        return cell >= 0 ? cell : capital;
    };
    auto pick_city_name = [&](const Dictionary &hint) -> String {
        if (city_names.is_empty()) return String();
        const int64_t target_cell = hint_cell(hint);
        if (target_cell >= 0 && city_names.has(target_cell)) {
            const String name = String(city_names[target_cell]).strip_edges();
            if (!name.is_empty()) return name;
        }
        if (capital >= 0 && city_names.has(capital))
            return String(city_names[capital]).strip_edges();
        return String();
    };
    auto pick_speaker = [&](const Dictionary &hint) -> Dictionary {
        if (speakers.is_empty()) return Dictionary();
        const int64_t target_cell = hint_cell(hint);
        int64_t resolved_cell = -1;
        Array roster;
        if (target_cell >= 0 && speakers.has(target_cell)) {
            roster = speakers[target_cell];
            resolved_cell = target_cell;
        }
        if (roster.is_empty() && capital >= 0 && speakers.has(capital)) {
            roster = speakers[capital];
            resolved_cell = capital;
        }
        if (roster.is_empty() || resolved_cell < 0) return Dictionary();
        const int idx = used_speakers[resolved_cell]++ % int(roster.size());
        const Variant item = roster[idx];
        return item.get_type() == Variant::DICTIONARY ? Dictionary(item) : Dictionary();
    };

    Array hints;
    const size_t limit = std::min<size_t>(candidates.size(), MAX_HINTS);
    for (size_t i = 0; i < limit; ++i) {
        Dictionary payload = candidates[i].payload;
        const String city = pick_city_name(payload);
        if (!city.is_empty()) payload["city"] = city;
        const Dictionary speaker = pick_speaker(payload);
        if (!speaker.is_empty()) payload["speaker"] = speaker;
        hints.push_back(payload);
    }
    result["hints"] = hints;

    // Lightweight in-place recommendations for Technology and Industry views.
    Dictionary tech_picks;
    tech_picks["war_tech"] = war_tech;
    tech_picks["war_status"] = war_status;
    PackedInt32Array recommended;
    if (primary_tech >= 0) recommended.push_back(int32_t(primary_tech));
    for (int i = 0; i < research_options.size(); ++i) {
        if (!recommended.has(research_options[i])) recommended.push_back(research_options[i]);
    }
    tech_picks["recommended"] = recommended;
    result["tech_picks"] = tech_picks;

    Dictionary industry_picks;
    industry_picks["cell"] = work_cell >= 0 ? work_cell : capital;
    industry_picks["employment_type"] = employment_type;
    industry_picks["finance_type"] = finance_type;
    result["industry_picks"] = industry_picks;

    // Keep frontier & research_source minimal metadata for safe route re-validation.
    result["frontier"] = frontier;
    if (!research_source.is_empty()) result["research_source"] = research_source;
    return result;
}

void AdvisoryCouncil::commit(int64_t owner, int64_t date, int64_t year_days,
        const Dictionary &facts) {
    publication = evaluate(owner, date, year_days, facts);
}

} // namespace pk
