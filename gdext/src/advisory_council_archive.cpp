#include "advisory_council.h"

#include <algorithm>
#include <cmath>
#include <map>
#include <set>
#include <utility>

namespace pk {
using namespace godot;
namespace {
// PKSV's variant codec never needs an object, a callable or a resource here.
bool safe_value(const Variant &v, int depth, int64_t &budget) {
    if (depth > 8 || --budget < 0) return false;
    switch (v.get_type()) {
        case Variant::INT: case Variant::BOOL: return true;
        case Variant::FLOAT: return std::isfinite(double(v));
        case Variant::STRING: return String(v).length() <= 512;
        case Variant::PACKED_INT32_ARRAY: return PackedInt32Array(v).size() <= 65536;
        case Variant::PACKED_INT64_ARRAY: return PackedInt64Array(v).size() <= 4;
        case Variant::ARRAY: {
            const Array a = v;
            for (int i = 0; i < a.size(); ++i) if (!safe_value(a[i], depth + 1, budget)) return false;
            return true;
        }
        case Variant::DICTIONARY: {
            const Dictionary d = v;
            const Array keys = d.keys();
            for (int i = 0; i < keys.size(); ++i) {
                if (keys[i].get_type() != Variant::STRING && keys[i].get_type() != Variant::INT) return false;
                if (!safe_value(keys[i], depth + 1, budget) || !safe_value(d[keys[i]], depth + 1, budget)) return false;
            }
            return true;
        }
        default: return false;
    }
}
bool fields(const Dictionary &d, Variant::Type type, std::initializer_list<const char *> keys) {
    for (const auto key : keys) if (!d.has(key) || d[key].get_type() != type) return false;
    return true;
}
bool valid_person(const Dictionary &d) {
    return fields(d, Variant::INT, {"stable_id", "family_handle", "profession_id", "age", "building_type_id", "job_kind"}) &&
        fields(d, Variant::STRING, {"surname", "given_name", "work"}) && int64_t(d["age"]) >= 0;
}
bool optional_fields(const Dictionary &d, Variant::Type type, std::initializer_list<const char *> keys) {
    for (const auto key : keys) if (d.has(key) && d[key].get_type() != type) return false;
    return true;
}
bool valid_arguments(const Dictionary &d) {
    if (!optional_fields(d, Variant::INT, {"offer_id", "tax_item", "domain"}) ||
            !optional_fields(d, Variant::STRING, {"law"}) || !optional_fields(d, Variant::PACKED_INT32_ARRAY, {"weights"}) ||
            !optional_fields(d, Variant::DICTIONARY, {"allocation"})) return false;
    if (d.has("weights")) {
        const PackedInt32Array weights = d["weights"];
        if (weights.size() != 4) return false;
        int64_t sum = 0;
        for (int i = 0; i < weights.size(); ++i) {
            if (bool(d.get("ok", String(d.get("status", "")) != "rejected")) && weights[i] < 0) return false;
            sum += weights[i];
        }
        if (bool(d.get("ok", String(d.get("status", "")) != "rejected")) && sum != 10000) return false;
    }
    if (d.has("allocation")) {
        const Dictionary a = d["allocation"];
        for (const char *key : {"treasury_share_bp", "research_share_bp", "era_share_bp", "colonization_share_bp"})
            if (!fields(a, Variant::INT, {key}) || int64_t(a[key]) < -1 || int64_t(a[key]) > 10000) return false;
    }
    return true;
}
bool valid_study(const Dictionary &d) {
    return fields(d, Variant::INT, {"position", "domain", "points", "cost"}) &&
        int64_t(d["position"]) >= 1 && int64_t(d["position"]) <= 8 && int64_t(d["domain"]) >= 0 &&
        int64_t(d["points"]) >= 0 && int64_t(d["cost"]) > 0;
}
bool valid_option(const Dictionary &option) {
    if (!fields(option, Variant::INT, {"seats", "quote", "materials"}) ||
        int64_t(option["seats"]) < 0 || int64_t(option["quote"]) < 0 || int64_t(option["materials"]) < 0) return false;
    return true;
}
bool valid_construction(Dictionary row, int64_t version) {
    const bool building = row["kind"] == "build";
    const bool quantities = row.has("ordered_units") || row.has("accepted_units");
    if (!building && row["kind"] != "demolish")
        return !quantities && !row.has("completed_units") && !row.has("legacy_order");
    if (version < 3) {
        if (quantities || row.has("completed_units") || row.has("legacy_order")) return false;
        row["legacy_order"] = true;
        return true;
    }
    if (row.has("completed_units") && (!building || !row.has("first_output_day") ||
            !fields(row, Variant::INT, {"completed_units"}) || int64_t(row["completed_units"]) <= 0)) return false;
    if (row.has("legacy_order")) return !quantities && fields(row, Variant::BOOL, {"legacy_order"}) && bool(row["legacy_order"]);
    if (!fields(row, Variant::INT, {"ordered_units", "accepted_units"}) || int64_t(row["ordered_units"]) <= 0) return false;
    const int64_t accepted = row["accepted_units"];
    if (row["status"] == "rejected") return !accepted && !row.has("first_output_day") && !row.has("completed_units");
    if (accepted <= 0 || accepted > int64_t(row["ordered_units"])) return false;
    if (!building) return !row.has("first_output_day");
    const bool delivered = row["status"] == "operating" || row["status"] == "check_sales" || row["status"] == "reviewed";
    return accepted == int64_t(row["ordered_units"]) && delivered == row.has("first_output_day") &&
        delivered == row.has("completed_units") && (!delivered || accepted == int64_t(row["completed_units"]));
}
bool cash_vector(const Dictionary &d, const char *key, int size) {
    if (!fields(d, Variant::PACKED_INT64_ARRAY, {key})) return false;
    const PackedInt64Array values = d[key];
    if (values.size() != size) return false;
    for (int i = 0; i < size; ++i) if (values[i] < 0) return false;
    return true;
}
bool valid_policy(const Dictionary &d) {
    for (const char *key : {"treasury_share_bp", "research_share_bp", "era_share_bp", "colonization_share_bp"})
        if (!fields(d, Variant::INT, {key}) || int64_t(d[key]) < -1 || int64_t(d[key]) > 10000) return false;
    return int64_t(d["treasury_share_bp"]) >= 0 && int64_t(d["research_share_bp"]) >= 0;
}
bool valid_source(const Dictionary &d) {
    if (!fields(d, Variant::INT, {"type", "cell"}) || int64_t(d["type"]) < 0 || int64_t(d["type"]) > INT32_MAX ||
            int64_t(d["cell"]) < 0 || int64_t(d["cell"]) > INT32_MAX) return false;
    if (d.has("quote")) return fields(d, Variant::INT, {"quote"}) && int64_t(d["quote"]) >= 0 && !d.has("good") && !d.has("missing");
    return fields(d, Variant::INT, {"good", "missing"}) && int64_t(d["good"]) >= 0 && int64_t(d["good"]) <= INT32_MAX &&
        int64_t(d["missing"]) > 0;
}
bool valid_shortage(const Dictionary &d) {
    return fields(d, Variant::INT, {"good", "percent"}) && int64_t(d["good"]) >= 0 && int64_t(d["good"]) <= INT32_MAX &&
        int64_t(d["percent"]) >= 25 && int64_t(d["percent"]) <= 100;
}
bool valid_budget(Dictionary row, int64_t version) {
    const bool budget = row["kind"] == "budget";
    const String status = row["status"];
    if (row.has("prior_shortage") && (version < 4 || (!budget && row["kind"] != "tax") ||
            !fields(row, Variant::DICTIONARY, {"prior_shortage"}) || !valid_shortage(row["prior_shortage"]))) return false;
    if (row.has("research_source") && (version < 4 || !budget || status != "budget_settled" ||
            !fields(row, Variant::DICTIONARY, {"research_source"}) || !valid_source(row["research_source"]) ||
            !cash_vector(row, "daily", 4) || PackedInt64Array(row["daily"])[1] <= 0 || !cash_vector(row, "budget_paid", 3) ||
            PackedInt64Array(row["budget_paid"])[0] != 0)) return false;
    const bool evidence = row.has("budget_day") || row.has("applied_day") || row.has("applied") || row.has("daily") ||
        row.has("next_sample") || row.has("budget_paid");
    if (!budget) return !evidence && !row.has("allocation");
    if (status == "rejected") return !evidence && !bool(row["open"]);
    if (!fields(row, Variant::DICTIONARY, {"allocation"}) || !valid_policy(row["allocation"]) || int64_t(row["sequence"]) <= 0) return false;
    if (version < 4) {
        if (status != "effective" || bool(row["open"]) || evidence) return false;
        row["status"] = "budget_legacy";
        return true;
    }
    if (status == "budget_legacy") return !evidence && !bool(row["open"]);
    if (!fields(row, Variant::INT, {"budget_day"}) || int64_t(row["budget_day"]) < 0 ||
            int64_t(row["budget_day"]) > int64_t(row["start"])) return false;
    const bool settled = status == "budget_settled", applied = settled || status == "budget_active";
    if (!applied && status != "budget_wait" && status != "replaced") return false;
    if (bool(row["open"]) != (status == "budget_wait" || status == "budget_active") || applied != row.has("applied") ||
            applied != row.has("applied_day") || applied != row.has("daily") || settled != row.has("budget_paid") ||
            settled != row.has("next_sample")) return false;
    if (!applied) return true;
    if (!fields(row, Variant::INT, {"applied_day"}) || int64_t(row["applied_day"]) < int64_t(row["budget_day"]) ||
            int64_t(row["applied_day"]) > int64_t(row["date"]) || !cash_vector(row, "daily", 4) ||
            !fields(row, Variant::DICTIONARY, {"applied"}) || !valid_policy(row["applied"])) return false;
    const Dictionary request = row["allocation"], result = row["applied"];
    if (int64_t(result["research_share_bp"]) + std::max<int64_t>(0, result["era_share_bp"]) +
            std::max<int64_t>(0, result["colonization_share_bp"]) > 10000) return false;
    for (const char *key : {"treasury_share_bp", "research_share_bp", "era_share_bp", "colonization_share_bp"})
        if (int64_t(request[key]) >= 0 && request[key] != result[key]) return false;
    return !settled || (fields(row, Variant::INT, {"next_sample"}) && int64_t(row["next_sample"]) > int64_t(row["applied_day"]) &&
            int64_t(row["next_sample"]) <= int64_t(row["date"]) && cash_vector(row, "budget_paid", 3));
}
bool valid_reports(const Dictionary &d, int64_t version, int64_t day) {
    for (const char *key : {"era_hint", "budget_report", "fiscal_report", "shortage"}) {
        if (!d.has(key)) continue;
        if (version < 4 || d[key].get_type() != Variant::DICTIONARY) return false;
    }
    const Dictionary budget = d.get("budget_report", Dictionary());
    if (d.has("budget_report") && (!fields(budget, Variant::INT, {"sample", "limit", "research_limit"}) || int64_t(budget["limit"]) < 0 ||
            int64_t(budget["research_limit"]) < 0 || int64_t(budget["research_limit"]) > int64_t(budget["limit"]) ||
            int64_t(budget["sample"]) < 0 || int64_t(budget["sample"]) > day || budget.has("from") != budget.has("paid") ||
            (budget.has("from") && (!fields(budget, Variant::INT, {"from"}) || int64_t(budget["from"]) < 0 ||
             int64_t(budget["from"]) >= int64_t(budget["sample"]) || !cash_vector(budget, "paid", 3))))) return false;
    if (budget.has("source") && (!fields(budget, Variant::DICTIONARY, {"source"}) || !valid_source(budget["source"]) ||
            !budget.has("paid") || PackedInt64Array(budget["paid"])[0] != 0 || int64_t(budget["research_limit"]) == 0)) return false;
    const Dictionary cash = d.get("fiscal_report", Dictionary());
    if (d.has("fiscal_report") && (!fields(cash, Variant::INT, {"sample", "collected", "paid"}) || int64_t(cash["sample"]) < 0 ||
            int64_t(cash["sample"]) > day || int64_t(cash["collected"]) < 0 || int64_t(cash["paid"]) < 0)) return false;
    const Dictionary shortage = d.get("shortage", Dictionary());
    if (!shortage.is_empty() && !valid_shortage(shortage)) return false;
    const Dictionary hint = d.get("era_hint", Dictionary());
    if (hint.is_empty()) return true;
    if (!fields(hint, Variant::STRING, {"key"})) return false;
    const String key = hint["key"], phase = d.get("era_status", "");
    if (key == "reward") return phase == "purchasing" && fields(hint, Variant::STRING, {"text"});
    if (key == "goods") return (phase == "ready" || phase == "paused" || phase == "purchasing") &&
        fields(hint, Variant::STRING, {"label"}) && fields(hint, Variant::INT, {"missing"}) && int64_t(hint["missing"]) > 0;
    if (phase != "locked") return false;
    if (key == "tech") return fields(hint, Variant::INT, {"current", "target", "missing"}) && int64_t(hint["current"]) >= 0 &&
        int64_t(hint["target"]) >= int64_t(hint["current"]) && int64_t(hint["missing"]) == int64_t(hint["target"]) - int64_t(hint["current"]);
    return (key == "population" || key == "buildings" || key == "trade") && fields(hint, Variant::STRING, {"label", "text"});
}
bool valid_facts(const Dictionary &d) {
    if (!optional_fields(d, Variant::DICTIONARY, {"strength"})) return false;
    const Dictionary strength = d.get("strength", Dictionary());
    if (!strength.is_empty() && !fields(strength, Variant::INT, {"soldiers", "training", "target_heads", "enlisting",
            "mobilization", "target_mode", "target_value", "levy"})) return false;
    if (!optional_fields(d, Variant::DICTIONARY, {"studies"}) ||
        !optional_fields(d, Variant::PACKED_INT32_ARRAY, {"research_options"})) return false;
    const PackedInt32Array options = d.get("research_options", PackedInt32Array());
    if (options.size() > 3) return false;
    for (int i = 0; i < options.size(); ++i) if (options[i] < 0) return false;
    const Dictionary studies = d.get("studies", Dictionary());
    const Array study_ids = studies.keys();
    for (int i = 0; i < study_ids.size(); ++i) {
        const auto id = study_ids[i];
        if (id.get_type() != Variant::INT || int64_t(id) < 0 || studies[id].get_type() != Variant::DICTIONARY ||
                !valid_study(studies[id])) return false;
    }
    if (!optional_fields(d, Variant::INT, {"capital", "unemployed", "vacancies", "war_tech", "research", "met",
            "required", "cash", "settlement", "era_progress"}) || !optional_fields(d, Variant::STRING, {"war_status", "era_status"}) ||
        !optional_fields(d, Variant::BOOL, {"reward_pending"}) || int64_t(d.get("era_progress", 0)) < 0 ||
        int64_t(d.get("era_progress", 0)) > 100 ||
        !optional_fields(d, Variant::DICTIONARY, {"industry", "lanes"}) || !optional_fields(d, Variant::ARRAY, {"frontier"})) return false;
    const String war = d.get("war_status", "");
    const int64_t technology = d.get("war_tech", -1);
    if ((war.is_empty() && technology != -1) || (!war.is_empty() && (technology < 0 || technology > INT32_MAX ||
            (war != "available" && war != "queued" && war != "activating")))) return false;
    const String era = d.get("era_status", "");
    if (!era.is_empty() && era != "locked" && era != "ready" && era != "max" && era != "purchasing" &&
            era != "paused" && era != "completing") return false;
    const Array sites = d.get("frontier", Array());
    if (sites.size() > 4) return false;
    std::set<int64_t> targets;
    for (int i = 0; i < sites.size(); ++i) {
        if (sites[i].get_type() != Variant::DICTIONARY ||
            !fields(sites[i], Variant::INT, {"cell", "source", "travel", "maximum"})) return false;
        const Dictionary site = sites[i];
        if (int64_t(site["cell"]) < 0 || int64_t(site["cell"]) > INT32_MAX || !targets.insert(site["cell"]).second ||
            int64_t(site["source"]) < 0 || int64_t(site["travel"]) < 1 || int64_t(site["maximum"]) < 1) return false;
    }
    const Dictionary industry = d.get("industry", Dictionary());
    const Array cells = industry.keys();
    for (int i = 0; i < cells.size(); ++i) {
        if (cells[i].get_type() != Variant::INT || industry[cells[i]].get_type() != Variant::DICTIONARY) return false;
        const Dictionary groups = industry[cells[i]];
        const Array types = groups.keys();
        for (int j = 0; j < types.size(); ++j) {
            if (types[j].get_type() != Variant::INT || groups[types[j]].get_type() != Variant::DICTIONARY ||
                !fields(groups[types[j]], Variant::INT, {"count", "output", "sold", "filled", "retained", "stamp"}) ||
                !fields(groups[types[j]], Variant::STRING, {"id"})) return false;
            const Dictionary stats = groups[types[j]];
            if (!optional_fields(stats, Variant::BOOL, {"eligible"}) || !optional_fields(stats, Variant::STRING, {"blocked"}) ||
                !optional_fields(stats, Variant::INT, {"seats", "product", "processor", "stock", "demand", "market", "quote", "materials"}) ||
                (stats.has("stock") && !fields(stats, Variant::INT, {"market", "product", "demand"})) ||
                (bool(stats.get("eligible", false)) && !valid_option(stats))) return false;
        }
    }
    const Dictionary lanes = d.get("lanes", Dictionary());
    const Array kinds = lanes.keys();
    for (int i = 0; i < kinds.size(); ++i)
        if (kinds[i].get_type() != Variant::INT || lanes[kinds[i]].get_type() != Variant::DICTIONARY ||
            !fields(lanes[kinds[i]], Variant::INT, {"amount", "base"})) return false;
    return true;
}
bool valid_kind(const String &value) {
    for (auto kind : {"expedition", "cancel", "tax", "build", "demolish", "research", "remove", "research_policy",
            "regime", "capital", "district", "era", "budget", "family", "military", "diplomacy", "war", "peace",
            "ideology", "narrative", "trade", "reward", "law", "office", "sales"}) if (value == kind) return true;
    return false;
}
bool valid_terminal(const String &kind, const String &status) {
    if (status == "rejected") return kind != "sales" && kind != "office";
    auto one_of = [&](std::initializer_list<const char *> names) {
        for (const char *name : names) if (status == name) return true;
        return false;
    };
    if (kind == "expedition") return one_of({"available", "CLAIMED", "RELOCATED", "RETURNED", "CANCELLED",
        "PREPARING_ABORTED", "PREPARING_UNBUILDABLE", "PREPARING_POPULATION_INSUFFICIENT", "PREPARING_PAYLOAD_INVALID", "PREPARING_TARGET_LOST"});
    if (kind == "office") return one_of({"retired", "appointed", "reassigned", "departed", "died"});
    if (kind == "sales") return one_of({"sales_unknown", "sales_reviewed", "sales_cleared", "stock_rising"});
    if (kind == "build") return one_of({"unobserved", "check_sales", "reviewed"});
    if (kind == "demolish") return status == "removed";
    if (kind == "research") return one_of({"learned", "removed", "available"});
    if (kind == "tax") return one_of({"effective", "replaced", "settled", "no_sample"});
    if (kind == "budget") return one_of({"effective", "budget_legacy", "budget_settled", "replaced"});
    if (kind == "family") return one_of({"founded", "not_founded", "effective"});
    if (kind == "era") return one_of({"advanced", "available", "progress", "effective"});
    if (kind == "reward") return one_of({"awaiting", "effective"});
    if (kind == "trade" || kind == "diplomacy") return one_of({"contact", "responded", "effective", "received", "paid", "signed",
        "unconfirmed", "envoy_declined"});
    if (kind == "war" || kind == "peace") return one_of({"declared", "ended", "refused", "unconfirmed", "declined", "signed", "responded", "effective"});
    if (kind == "military") return one_of({"unlocked", "responded", "unavailable", "issued", "arrived", "deployed", "withdrawal_ended",
        "holding", "patrolling", "formed", "trained", "trained_part", "course_lost", "effective", "replaced", "unconfirmed",
        "redirected", "stranded", "explored", "partly_explored"});
    return status == "effective" || (kind == "remove" && status == "removed");
}
} // namespace

Dictionary AdvisoryCouncil::capture() const {
    Dictionary d;
    d["version"] = 4;
    d["birth_rule"] = 1;
    d["country"] = country;
    d["day"] = day;
    d["year_length"] = length;
    d["next"] = next;
    d["serial"] = serial;
    d["era"] = era;
    d["last_fiscal_day"] = last_fiscal_day;
    d["last_interval"] = last_interval;
    d["politics"] = politics;
    d["military"] = military;
    d["diplomacy"] = diplomacy;
    d["pending"] = pending;
    d["people"] = advisors;
    d["records"] = records;
    d["summaries"] = summaries;
    d["facts"] = facts;
    return d.duplicate(true);
}

bool AdvisoryCouncil::restore(const Dictionary &input, int64_t owner) {
    int64_t budget = 16000000;
    if (!safe_value(input, 0, budget) || !fields(input, Variant::INT, {"version", "country", "day", "next", "serial",
            "last_fiscal_day", "last_interval", "year_length", "era"}) ||
        !(int64_t(input["version"]) == 1 ? !input.has("birth_rule") : (int64_t(input["version"]) >= 2 && int64_t(input["version"]) <= 4) &&
            fields(input, Variant::INT, {"birth_rule"}) && int64_t(input["birth_rule"]) == 1) ||
        !fields(input, Variant::BOOL, {"politics", "diplomacy", "military"}) ||
        !fields(input, Variant::ARRAY, {"records", "pending", "people", "summaries"}) ||
        !fields(input, Variant::DICTIONARY, {"facts"})) return false;
    AdvisoryCouncil candidate;
    const Dictionary data = input.duplicate(true);
    candidate.country = data["country"];
    candidate.day = data["day"];
    candidate.length = data["year_length"];
    candidate.next = data["next"];
    candidate.serial = data["serial"];
    candidate.era = data["era"];
    candidate.last_fiscal_day = data["last_fiscal_day"];
    candidate.last_interval = data["last_interval"];
    candidate.politics = data["politics"];
    candidate.military = data["military"];
    candidate.diplomacy = data["diplomacy"];
    candidate.records = data["records"];
    candidate.pending = data["pending"];
    candidate.advisors = data["people"];
    candidate.summaries = data["summaries"];
    candidate.facts = data["facts"];
    const bool legacy = int64_t(input["version"]) == 1;
    if (!valid_facts(candidate.facts) || !valid_reports(candidate.facts, input["version"], candidate.day)) return false;
    if (candidate.day == -1 && (!candidate.records.is_empty() || !candidate.summaries.is_empty() ||
            !candidate.facts.is_empty() || !candidate.advisors.is_empty() || candidate.next != 1 || candidate.serial != 0)) return false;
    if (candidate.day < -1 || candidate.day > INT32_MAX || candidate.country < 0 ||
        (candidate.country == 0) != (candidate.day == -1) || (owner && candidate.country && owner != candidate.country) ||
        candidate.length <= 0 || candidate.length > INT32_MAX || candidate.last_fiscal_day > candidate.day ||
        candidate.last_fiscal_day < -1 || candidate.last_interval < 0 || candidate.next <= 0 ||
        candidate.serial < candidate.next - 1 || candidate.serial >= INT64_MAX / 2) return false;
    int64_t previous = 0;
    std::set<int64_t> handles;
    std::map<int64_t, Dictionary> entries;
    std::set<int64_t> transfer_ids;
    std::set<std::pair<int64_t, int64_t>> waiting_budgets;
    bool active_budget = false;
    for (int i = 0; i < candidate.records.size(); ++i) {
        if (candidate.records[i].get_type() != Variant::DICTIONARY) return false;
        const Dictionary row = candidate.records[i];
        if (!fields(row, Variant::INT, {"id", "date", "start", "sequence", "cell", "subject", "serial"}) ||
            !fields(row, Variant::BOOL, {"major", "open", "pinned"}) || !fields(row, Variant::STRING, {"kind", "status"}) ||
            !fields(row, Variant::DICTIONARY, {"speaker"}) || !valid_kind(row["kind"]) || String(row["status"]).is_empty() ||
            int64_t(row["id"]) <= previous || int64_t(row["id"]) >= candidate.next || int64_t(row["serial"]) < 1 ||
            int64_t(row["serial"]) > candidate.serial || int64_t(row["date"]) > candidate.day ||
            int64_t(row["start"]) < 0 || int64_t(row["start"]) > int64_t(row["date"])) return false;
        const Dictionary person = row["speaker"];
        entries.emplace(int64_t(row["id"]), row);
        if (!bool(row["open"]) && !valid_terminal(row["kind"], row["status"])) return false;
        if (!valid_construction(row, int64_t(input["version"])) || !valid_budget(row, input["version"])) return false;
        if (row["kind"] == "expedition" && row["status"] == "available" && int64_t(row["cell"]) >= 0 &&
                (!fields(row, Variant::INT, {"source_cell", "estimate"}) || int64_t(row["source_cell"]) < 0 ||
                 int64_t(row["estimate"]) < 1 || int64_t(row["subject"]) != -1 || int64_t(row["sequence"]) != 0)) return false;
        if (!valid_arguments(row) || (!person.is_empty() && !valid_person(person))) return false;
        if (!optional_fields(row, Variant::INT, {"followup", "origin", "observed", "sold", "output"})) return false;
        if (row.has("followup") && (String(row["kind"]) != "build" || int64_t(row["followup"]) <= 0 ||
                int64_t(row["followup"]) >= candidate.next || row["followup"] == row["id"])) return false;
        if (String(row["kind"]) == "sales" && (!fields(row, Variant::INT, {"origin", "observed", "sold", "output", "retained"}) ||
                int64_t(row["origin"]) <= 0 || int64_t(row["origin"]) >= int64_t(row["id"]) ||
                int64_t(row["observed"]) > candidate.day || int64_t(row["observed"]) < 0)) return false;
        if (!optional_fields(row, Variant::INT, {"market", "product", "processor", "stock", "demand", "prior_quote",
                "stock_before", "market_before", "product_before"}) || !optional_fields(row, Variant::BOOL, {"stock_comparable"}) ||
                (row.has("stock_before") && !fields(row, Variant::INT, {"market_before", "product_before"})) ||
                (row.has("stock") && !fields(row, Variant::INT, {"market", "product", "demand"})) ||
                (row.has("study") && (row["study"].get_type() != Variant::DICTIONARY || !valid_study(row["study"])))) return false;
        if (row.has("employment_plan") != row.has("finance_plan")) return false;
        for (const char *key : {"employment_plan", "finance_plan"}) if (row.has(key)) {
            if (row[key].get_type() != Variant::DICTIONARY) return false;
            const Dictionary option = row[key];
            if (!valid_option(option) || !fields(option, Variant::INT, {"type"}) ||
                !fields(option, Variant::DICTIONARY, {"speaker"}) ||
                (!Dictionary(option["speaker"]).is_empty() && !valid_person(option["speaker"]))) return false;
        }
        if (String(row["kind"]) == "office") {
            if (!fields(row, Variant::DICTIONARY, {"succession"}) || bool(row["open"])) return false;
            const Dictionary successors = row["succession"];
            const Array offices = successors.keys();
            if (offices.is_empty() || offices.size() > 3) return false;
            for (int j = 0; j < offices.size(); ++j) {
                if (offices[j].get_type() != Variant::STRING || successors[offices[j]].get_type() != Variant::DICTIONARY) return false;
                const String office = offices[j];
                const Dictionary who = successors[office];
                if ((office != "state" && office != "industry" && office != "finance") || (!who.is_empty() && !valid_person(who))) return false;
            }
        }
        if (!optional_fields(row, Variant::DICTIONARY, {"other"}) ||
            !optional_fields(row, Variant::INT, {"due", "rate", "population", "source_cell", "estimate", "now", "actual",
                "base_before", "base_after", "before", "before_count", "paid", "first_output_day", "last_check", "checks", "unsold",
                "opcode", "goods", "market_goods", "option", "mode", "location", "supply", "war_id", "retained", "idle_now",
                "initial_supply", "destination", "requested", "policy_value", "choice", "unit_type", "days_total", "days_done",
                "exploration_day", "trained", "in_course", "quota", "heads", "rally", "soldiers", "training", "target_heads", "enlisting"}) ||
            !optional_fields(row, Variant::BOOL, {"known", "baseline_known", "at_capital", "unlocked"}) ||
            !optional_fields(row, Variant::STRING, {"action", "label", "reason", "scope", "opinion", "topic", "building_id"}) ||
            row.has("opinion") != row.has("topic")) return false;
        if (row.has("in_course") && (!fields(row, Variant::INT, {"days_total", "days_done"}) || int64_t(row["in_course"]) < 0 ||
                int64_t(row["days_done"]) < 0 || int64_t(row["days_total"]) <= 0 || int64_t(row["days_done"]) > int64_t(row["days_total"]))) return false;
        if (row.has("soldiers") && !fields(row, Variant::INT, {"training", "target_heads", "enlisting"})) return false;
        if (row.has("first_output_day") && (int64_t(row["first_output_day"]) < int64_t(row["start"]) ||
            int64_t(row["first_output_day"]) > candidate.day)) return false;
        if (row.has("last_check") && (!row.has("first_output_day") || int64_t(row["last_check"]) <= int64_t(row["first_output_day"]) ||
            int64_t(row["last_check"]) > candidate.day)) return false;
        if (row.has("other") && !Dictionary(row["other"]).is_empty() && !valid_person(row["other"])) return false;
        if (row.has("payment") && (!fields(row, Variant::INT, {"payment"}) || int64_t(row["payment"]) <= 0 ||
            !fields(row, Variant::BOOL, {"outgoing"}))) return false;
        if (row.get("action", "") == "military.diplomacy.reply") {
            if (row["kind"] != "diplomacy" || int64_t(row["subject"]) <= 0 || !fields(row, Variant::INT, {"choice", "due"}) ||
                    row.has("payment_id") != row.has("payment")) return false;
            if (row.has("payment_id") && (!fields(row, Variant::INT, {"payment_id"}) || int64_t(row["payment_id"]) <= 0 ||
                    !transfer_ids.insert(row["payment_id"]).second)) return false;
        } else if (row.has("payment_id")) return false;
        if (row.has("other") && !fields(row, Variant::INT, {"treasury", "unemployed", "vacancies"})) return false;
        if (row.has("actual") && (!fields(row, Variant::BOOL, {"comparable"}) ||
            !fields(row, Variant::INT, {"baseline", "base_before", "base_after"}))) return false;
        if (bool(row["open"])) {
            const String kind = row["kind"];
            const String status = row["status"];
            if (kind == "expedition") {
                const int64_t handle = row["subject"];
                if (status != "QUEUED" && status != "PREPARING" && status != "PREPARING_RETRY" && status != "STARTED" && status != "CANCELLED_RETURNING" &&
                    status != "TARGET_LOST_RETURNING" && status != "RETURNING") return false;
                if (handle < 0 || (handle == 0) != (status == "QUEUED") ||
                    (handle && !handles.insert(handle).second)) return false;
            } else if (kind == "budget") {
                if (!waiting_budgets.emplace(int64_t(row["budget_day"]), int64_t(row["sequence"])).second) return false;
                if (status == "budget_active") {
                    const Dictionary latest = candidate.facts.get("budget_report", Dictionary());
                    if (active_budget || latest.get("sample", -1) != row["applied_day"] ||
                            int64_t(latest.get("limit", -1)) != PackedInt64Array(row["daily"])[0] ||
                            int64_t(latest.get("research_limit", -1)) != PackedInt64Array(row["daily"])[1]) return false;
                    active_budget = true;
                }
            } else if (kind == "tax") {
                if (status != "observing" || !fields(row, Variant::INT, {"baseline", "sample", "interval", "base_before"}) ||
                    !fields(row, Variant::BOOL, {"known"}) || int64_t(row["interval"]) < 0 || int64_t(row["sample"]) < -1 ||
                    int64_t(row["sample"]) > int64_t(row["start"])) return false;
            } else if (kind == "family" || kind == "reward") {
                if (status != "selected" || !fields(row, Variant::INT, {"choice"}) || int64_t(row["choice"]) < 0 ||
                    int64_t(row["subject"]) <= 0 || (kind == "family" && int64_t(row.get("offer_id", 0)) <= 0)) return false;
            } else if (kind == "sales") {
                if (status != "sales_watch") return false;
            } else if (kind == "build") {
                if ((status != "started" && status != "operating") || (status == "operating") != row.has("first_output_day") ||
                    !fields(row, Variant::INT, {"before_count", "before", "paid", "goods", "market_goods"}) ||
                    !fields(row, Variant::BOOL, {"baseline_known"})) return false;
            } else if (kind == "military" || kind == "peace" || kind == "war" || kind == "trade" || kind == "diplomacy") {
                const bool course = status == "training" || status == "equipping";
                const bool exploring = status == "exploring" || status == "explore_paused" || status == "scout_returning";
                const bool ongoing = kind == "military" && (status == "moving" || status == "assembling" || status == "deploying" ||
                    status == "route_blocked" || status == "withdrawing" || status == "shortfall" || status == "recruiting" ||
                    (course && row.has("in_course") && int64_t(row["subject"]) > 0) ||
                    (exploring && row.has("exploration_day") && int64_t(row["exploration_day"]) <= candidate.day));
                if (!fields(row, Variant::STRING, {"action"}) || !fields(row, Variant::INT, {"due"}) ||
                    (status != "submitted" && status != "pending" && !(kind == "peace" && status == "proposed") &&
                    !ongoing && !((kind == "trade" || kind == "diplomacy") &&
                    status == "payable" && row.has("payment")))) return false;
            } else if (kind != "research" || (status != "queued" && status != "activating")) return false;
        }
        previous = row["id"];
    }
    for (const auto &[id, row] : entries) {
        if (!row.has("origin") && !row.has("followup")) continue;
        const bool sale = row["kind"] == "sales";
        if (sale != row.has("origin") || sale == row.has("followup")) return false;
        const auto it = entries.find(int64_t(row[sale ? "origin" : "followup"]));
        // The other side may have been archived while this one was pinned.
        if (it == entries.end()) {
            if (candidate.day / candidate.length < 8 || (!sale && !bool(row["pinned"]))) return false;
            continue;
        }
        const Dictionary &other = it->second;
        if (other["kind"] != (sale ? "build" : "sales") || other["cell"] != row["cell"] || other["subject"] != row["subject"] ||
                (sale && int64_t(other.get("followup", 0)) != id) || (!sale && row["status"] != "check_sales")) return false;
    }
    for (int i = 0; i < candidate.pending.size(); ++i) {
        if (candidate.pending[i].get_type() != Variant::DICTIONARY) return false;
        const Dictionary req = candidate.pending[i];
        if (!fields(req, Variant::BOOL, {"ok"}) || !valid_arguments(req) || !fields(req, Variant::INT, {"sequence"}) ||
            !fields(req, Variant::STRING, {"kind"}) || !valid_kind(req["kind"]) ||
            !optional_fields(req, Variant::INT, {"subject", "cell", "due", "population", "source_cell", "rate", "mode", "opcode",
                "destination", "requested", "choice", "policy_value", "unit_type"}) ||
            !optional_fields(req, Variant::STRING, {"action", "reason", "scope", "label", "status", "clear_scope"}) ||
            !optional_fields(req, Variant::BOOL, {"admission"})) return false;
        if (req["kind"] == "budget") {
            if (req.has("admission") || int64_t(req["sequence"]) <= 0) return false;
            if (bool(req["ok"]) && (!req.has("allocation") || !valid_policy(req["allocation"]) ||
                    (int64_t(input["version"]) >= 4 && (!fields(req, Variant::INT, {"budget_day"}) || int64_t(req["budget_day"]) < 0 ||
                    int64_t(req["budget_day"]) > INT32_MAX || req.get("status", "") != "budget_wait")))) return false;
        } else if (req.has("admission")) {
            const String kind = req["kind"];
            if (!bool(req["admission"]) || !bool(req["ok"]) || (kind != "military" && kind != "trade" && kind != "diplomacy" &&
                    kind != "war" && kind != "peace") || !fields(req, Variant::INT, {"due"}) || int64_t(req["due"]) < 0 ||
                    !fields(req, Variant::STRING, {"action", "status"}) || String(req["action"]).is_empty() || req["status"] != "submitted") return false;
        } else if (req.has("status") && !valid_terminal(req["kind"], req["status"]) && req["status"] != "proposed" &&
                   req["status"] != "effective") return false;
    }
    std::set<int64_t> identities;
    for (int i = 0; i < candidate.advisors.size(); ++i) {
        if (candidate.advisors[i].get_type() != Variant::DICTIONARY || !valid_person(candidate.advisors[i]) ||
            !fields(candidate.advisors[i], Variant::PACKED_INT32_ARRAY, {"holdings"})) return false;
        Dictionary who = candidate.advisors[i];
        if (!identities.insert(int64_t(who["stable_id"])).second) return false;
        if (legacy && !who.has("birth_day") && !who.has("retirement_day")) {
            // Only the old integer age is known until Economy republishes the
            // resident. Preserve it even if the player resaves before that day.
            const int64_t age = who["age"];
            if (age > candidate.day / candidate.length + 40) return false;
            who["birth_day"] = candidate.day - age * candidate.length;
            who["retirement_day"] = int64_t(who["birth_day"]) + 65 * candidate.length;
        }
        {
            if (!fields(who, Variant::INT, {"birth_day", "retirement_day"})) return false;
            const int64_t birth = who["birth_day"];
            if (birth > candidate.day || birth < -40 * candidate.length ||
                    birth + 65 * candidate.length != int64_t(who["retirement_day"]) ||
                    (candidate.day - birth) / candidate.length != int64_t(who["age"])) return false;
        }
    }
    std::set<int64_t> years;
    int64_t remaining = candidate.next - 1 - candidate.records.size();
    for (int i = 0; i < candidate.summaries.size(); ++i) {
        if (candidate.summaries[i].get_type() != Variant::DICTIONARY) return false;
        const Dictionary row = candidate.summaries[i];
        if (!fields(row, Variant::INT, {"year"}) || !fields(row, Variant::DICTIONARY, {"totals"}) ||
            int64_t(row["year"]) < 0 || int64_t(row["year"]) > candidate.day / candidate.length ||
            !years.insert(row["year"]).second) return false;
        const Dictionary totals = row["totals"];
        if (int64_t(input["version"]) < 3 && (row.has("built") || row.has("demolished"))) return false;
        for (const char *k : {"spent", "market_goods", "goods", "migrants", "count", "warnings", "built", "demolished"})
            if (row.has(k) && (row[k].get_type() != Variant::INT || int64_t(row[k]) < 0 || int64_t(row[k]) >= INT64_MAX / 2)) return false;
        const Array keys = totals.keys();
        if (keys.is_empty()) return false;
        for (int j = 0; j < keys.size(); ++j) {
            if (keys[j].get_type() != Variant::STRING || totals[keys[j]].get_type() != Variant::INT ||
                    int64_t(totals[keys[j]]) <= 0 || int64_t(totals[keys[j]]) > remaining) return false;
            const String key = keys[j];
            const String kind = key.get_slice("/", 0);
            if (key.get_slice_count("/") != 2 || !valid_kind(kind) || !valid_terminal(kind, key.get_slice("/", 1))) return false;
            remaining -= int64_t(totals[key]);
        }
    }
    if (remaining != 0) return false;
    if (candidate.day >= 0) candidate.project();
    *this = std::move(candidate);
    return true;
}
} // namespace pk
