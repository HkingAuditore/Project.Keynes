#include "advisory_council.h"

#include <algorithm>
#include <set>
#include <tuple>

namespace pk {
using namespace godot;

Dictionary AdvisoryCouncil::speaker(const String &area, int64_t type) const {
    Dictionary best;
    int64_t rank = -1;
    const int64_t industry_id = area == "finance" && advisors.size() > 1 ? int64_t(speaker("industry").get("stable_id", 0)) : 0;
    for (int i = 0; i < advisors.size(); ++i) {
        const Dictionary person = advisors[i];
        if (int64_t(person.get("age", 0)) < 18 || int64_t(person.get("age", 0)) >= 65) continue;
        const PackedInt32Array held = person.get("holdings", PackedInt32Array());
        const int64_t work = person.get("building_type_id", -1);
        const bool employed = work >= 0 && int64_t(person.get("job_kind", 0)) != 0;
        int64_t score = area == "finance" ? 4 * int(!held.is_empty()) + int(int64_t(person.get("job_kind", 0)) == 1)
            : area == "industry" ? 4 * int(employed) + int(int64_t(person.get("job_kind", 0)) == 2)
            : int64_t(person.get("age", 0)) / 10;
        if (type >= 0) score += 8 * int(work == type) + 5 * int(held.has(type));
        // When qualified residents tie, give the second portfolio to a
        // different person. Never displace a more qualified specialist.
        if (industry_id) score = score * 2 + int(int64_t(person["stable_id"]) != industry_id);
        if (score > rank || (score == rank && int64_t(person["stable_id"]) < int64_t(best["stable_id"]))) {
            rank = score;
            best = person;
        }
    }
    if (best.is_empty()) return best;
    auto result = best.duplicate();
    result["area"] = area;
    const PackedInt32Array held = best.get("holdings", PackedInt32Array());
    result["has_industries"] = !held.is_empty();
    result["family_interest"] = type >= 0 && held.has(type);
    result["job_interest"] = type >= 0 && int64_t(best["building_type_id"]) == type;
    result.erase("holdings");
    return result;
}

Dictionary AdvisoryCouncil::create(const String &kind, const String &status, int64_t sequence,
        int64_t cell, int64_t subject, bool major) {
    Dictionary row;
    row["id"] = next++;
    row["kind"] = kind;
    row["start"] = day;
    row["sequence"] = sequence;
    row["cell"] = cell;
    row["subject"] = subject;
    row["major"] = major;
    row["pinned"] = false;
    const bool building = kind == "build" || kind == "demolish";
    const bool finance = kind == "tax" || kind == "trade" || kind == "budget";
    row["speaker"] = speaker(finance ? "finance" : building ? "industry" : "state", building ? subject : -1);
    // Keep the actual rationale which preceded the order, even if another
    // adviser has taken the post by the time its receipt is delivered.
    const String topic = building ? "work" : kind == "tax" || kind == "budget" ? "money" :
        kind == "expedition" || kind == "cancel" || kind == "family" ? "land" :
        kind == "research" || kind == "remove" || kind == "research_policy" ? "science" :
        kind == "regime" || kind == "district" || kind == "capital" || kind == "ideology" ? "politics" :
        kind == "peace" || kind == "war" || kind == "trade" ? "diplomacy" : kind;
    const Array advice = publication.get("goals", Array());
    for (int i = 0; i < advice.size() && sequence > 0; ++i) {
        const Dictionary item = advice[i];
        if (String(item["key"]) != topic) continue;
        if (building && int64_t(item.get("cell", -1)) != cell) continue;
        row["opinion"] = item["reason"];
        row["topic"] = topic;
        row["speaker"] = item["speaker"];
        if (topic == "work") {
            for (const char *key : {"employment_plan", "finance_plan"}) if (item.has(key)) row[key] = item[key];
            const Array sectors = item.get("sectors", Array());
            for (int n = 0; n < sectors.size(); ++n) {
                const Dictionary option = sectors[n];
                if (int64_t(option["type"]) != subject || int64_t(item.get("cell", -1)) != cell) continue;
                row["speaker"] = option["speaker"];
                if (option.has("quote")) row["prior_quote"] = option["quote"];
            }
        }
        if (topic == "science") row["option"] = item["subject"];
        if (topic == "money" && item.has("shortage")) row["prior_shortage"] = item["shortage"];
        break;
    }
    if (building || finance || kind == "expedition") {
        row["treasury"] = facts.get("cash", 0);
        row["unemployed"] = facts.get("unemployed", 0);
        row["vacancies"] = facts.get("vacancies", 0);
        if (!building || row.has("opinion"))
            row["other"] = publication.get(finance ? "industry_advisor" : "finance", Dictionary());
    }
    records.push_back(row);
    change(row, status);
    return row;
}

void AdvisoryCouncil::change(Dictionary row, const String &status, bool open) {
    row["status"] = status;
    row["open"] = open;
    row["date"] = day;
    row["serial"] = ++serial;
}

// An admission and its terminal event can be several publications apart. A
// cancel has its own sequence but still belongs to the original expedition.
void AdvisoryCouncil::expedition(const Dictionary &event) {
    if (int64_t(event.get("country_handle", country)) != country) return;
    const int64_t sequence = event.get("sequence", 0);
    const int64_t handle = event.get("expedition_handle", 0);
    const int64_t target = event.get("target_cell", -1);
    String code = event.get("code", "");
    const int64_t receipt_kind = event.get("kind", -1);
    String reason;
    if (receipt_kind == 7 && sequence > 0 && target < 0 && handle > 0) {
        // A rejection of a recall is not a rejection of the original trip.
        for (int i = records.size() - 1; i >= 0; --i) {
            const Dictionary previous = records[i];
            if (previous["kind"] == "cancel" && int64_t(previous["sequence"]) == sequence) return;
        }
        auto failed = create("cancel", "rejected", sequence, -1, handle);
        failed["reason"] = code;
        return;
    }
    if (receipt_kind == 7 && target >= 0 && !handle) { reason = code; code = "rejected"; }
    if (receipt_kind == 2 && !sequence && code != "CANCELLED" && code != "CANCELLED_RETURNING") {
        // Economy keeps cargo in escrow when dispatch has to retry.
        reason = code;
        code = "PREPARING_RETRY";
    }
    if ((code == "CLAIMED" || code == "RELOCATED") && !bool(event.get("ok", true))) code = "rejected";
    if (code.is_empty()) return;
    bool open = code == "PREPARING" || code == "PREPARING_RETRY" || code == "STARTED" || code == "CANCELLED_RETURNING" ||
        code == "TARGET_LOST_RETURNING" || code == "RETURNING";
    Dictionary row;
    for (int i = records.size() - 1; i >= 0; --i) {
        Dictionary item = records[i];
        if (String(item["kind"]) != "expedition") continue;
        if ((handle > 0 && int64_t(item["subject"]) == handle) || (sequence > 0 &&
                int64_t(item["sequence"]) == sequence && int64_t(item["subject"]) == 0)) {
            if (!bool(item["open"])) return;
            row = item;
            break;
        }
    }
    if (row.is_empty()) row = create("expedition", code, sequence, target, handle);
    if (code == "TARGET_LOST_RETURNING" && (row["status"] == "PREPARING" || row["status"] == "PREPARING_RETRY")) {
        // Economy releases the escrow and the handle before anyone leaves.
        code = "PREPARING_TARGET_LOST";
        open = false;
    }
    if (reason.is_empty()) row.erase("reason");
    else row["reason"] = reason;
    if (handle > 0) row["subject"] = handle;
    if (target >= 0) row["cell"] = target;
    if (code == "CLAIMED" && bool(event.get("ok", true)) && !politics) {
        politics = true;
        row["major"] = true;
        row["unlocked"] = true;
    }
    if (String(row["status"]) != code || bool(row["open"]) != open) change(row, code, open);
}

void AdvisoryCouncil::observe(const Dictionary &request) {
    pending.push_back(request.duplicate(true));
}

void AdvisoryCouncil::apply_orders() {
    for (int i = 0; i < pending.size(); ++i) {
        const Dictionary event = pending[i];
        const int64_t seq = event["sequence"];
        const String kind = event["kind"];
        const int64_t cell = event.get("cell", -1), subject = event.get("subject", -1);
        const bool ok = event["ok"];
        if (kind == "reward" && String(event.get("action", "")) == "era_reward.settled") {
            for (int j = records.size() - 1; j >= 0; --j) {
                Dictionary row = records[j];
                if (String(row["kind"]) != kind || int64_t(row["subject"]) != subject || !bool(row["open"])) continue;
                if (event.has("label")) row["label"] = event["label"];
                row["reason"] = event.get("reason", "");
                change(row, ok ? "effective" : "rejected");
                break;
            }
            continue;
        }
        if (!event.has("admission") && (kind == "military" || kind == "diplomacy" || kind == "trade" || kind == "peace" || kind == "war")) {
            bool matched = false;
            for (int j = records.size() - 1; j >= 0; --j) {
                Dictionary row = records[j];
                if (int64_t(row["sequence"]) != seq || String(row["kind"]) != kind || seq <= 0) continue;
                matched = true;
                if (!bool(row["open"])) continue;
                row["reason"] = event.get("reason", "");
                if (!ok) change(row, "rejected");
                else if (row.has("payment")) change(row, bool(row["outgoing"]) ? "paid" : "received");
                else if (kind != "war" && kind != "peace") change(row, event.get("status", "responded"));
            }
            if (matched) continue;
        }
        if (kind == "expedition" && ok) {
            Dictionary row = create(kind, "QUEUED", seq, cell, 0);
            row["population"] = event.get("population", 0);
            row["source_cell"] = event.get("source_cell", -1);
            const Array options = facts.get("frontier", Array());
            for (int j = 0; j < options.size(); ++j) {
                const Dictionary place = options[j];
                if (int64_t(place["cell"]) == cell) row["estimate"] = place["travel"];
            }
            row["open"] = true;
            continue;
        }
        if (kind == "tax" && ok) {
            for (int j = records.size() - 1; j >= 0; --j) {
                Dictionary prior = records[j];
                const String scope = prior.get("scope", "");
                if (bool(prior["open"]) && String(prior["kind"]) == kind && (scope == String(event.get("scope", "")) ||
                    (event.has("clear_scope") && scope.begins_with(event["clear_scope"]))))
                    change(prior, "replaced");
            }
        }
        if (kind == "remove" && ok) {
            for (int j = 0; j < records.size(); ++j) {
                Dictionary prior = records[j];
                if (bool(prior["open"]) && String(prior["kind"]) == "research" && int64_t(prior["subject"]) == subject)
                    change(prior, "removed");
            }
        }
        const bool major = ok && (kind == "regime" || kind == "capital" ||
            (kind == "peace" && String(event.get("status", "")) == "signed"));
        Dictionary row = create(kind, ok ? String(event.get("status", "effective")) : String("rejected"), seq, cell, subject, major);
        for (const char *field : {"reason", "scope", "rate", "action", "mode", "label", "due", "opcode",
                "destination", "requested", "policy_value", "choice", "unit_type", "offer_id", "weights", "domain", "allocation", "tax_item", "law"})
            if (event.has(field)) row[field] = event[field];
        if (ok && ((kind == "family" && event.has("offer_id")) || kind == "reward")) change(row, "selected", true);
        if (kind == "tax" && subject == 2 && row.has("tax_item")) {
            // Preserve the pre-decision office holder and their own disclosed ties.
            for (const char *key : {"speaker", "other"}) {
                Dictionary who = Dictionary(row[key]).duplicate();
                if (who.is_empty()) continue;
                PackedInt32Array held;
                for (int j = 0; j < advisors.size(); ++j) {
                    const Dictionary actual = advisors[j];
                    if (actual["stable_id"] == who["stable_id"]) { held = actual["holdings"]; break; }
                }
                who["family_interest"] = held.has(row["tax_item"]);
                who["job_interest"] = who["building_type_id"] == row["tax_item"];
                row[key] = who;
            }
        }
        if (bool(event.get("admission", false))) row["open"] = true;
        if (ok && kind == "budget") {
            row["budget_day"] = event.get("budget_day", day);
            row.erase("reason");
            change(row, "budget_wait", true);
        }
        if (ok && kind == "research") change(row, "queued", true);
        if (ok && kind == "tax" && !event.has("clear_scope")) {
            const Dictionary lane = Dictionary(facts.get("lanes", Dictionary())).get(subject, Dictionary());
            row["baseline"] = lane.get("amount", 0);
            row["base_before"] = lane.get("base", 0);
            row["known"] = !lane.is_empty();
            row["sample"] = last_fiscal_day;
            row["interval"] = last_interval;
            change(row, "observing", true);
        }
    }
    pending.clear();
}

PackedInt32Array AdvisoryCouncil::observed_cells() const {
    PackedInt32Array result;
    for (int i = records.size() - 1; i >= 0; --i) {
        Dictionary row = records[i];
        const int32_t cell = row["cell"];
        if (cell >= 0 && bool(row["open"]) && !result.has(cell)) result.push_back(cell);
    }
    return result;
}

void AdvisoryCouncil::audit(const Dictionary &frame) {
    const Dictionary industry = frame.get("industry", Dictionary());
    const Array active = frame.get("active", Array());
    for (int i = 0; i < active.size(); ++i) {
        const Dictionary mission = active[i];
        const int64_t handle = mission["subject"];
        Dictionary row;
        for (int j = records.size() - 1; j >= 0; --j) {
            Dictionary candidate = records[j];
            if (String(candidate["kind"]) == "expedition" && int64_t(candidate["subject"]) == handle) {
                row = candidate;
                break;
            }
        }
        if (row.is_empty()) {
            row = create("expedition", mission["stage"], 0, mission["cell"], handle);
            row["open"] = true;
        }
        row["due"] = mission["due"];
    }
    const int64_t fiscal_day = frame.get("tax_day", -1);
    const bool settlement = fiscal_day > last_fiscal_day;
    if (settlement) {
        last_interval = last_fiscal_day >= 0 ? fiscal_day - last_fiscal_day : 0;
        last_fiscal_day = fiscal_day;
    }
    const PackedInt32Array learned = frame.get("learned", PackedInt32Array());
    const PackedInt32Array waiting = frame.get("activating", PackedInt32Array());
    for (int i = 0; i < records.size(); ++i) {
        Dictionary row = records[i];
        if (!bool(row["open"])) continue;
        const String kind = row["kind"];
        const int32_t subject = row["subject"];
        if (kind == "family" && frame.has("founded") && row.has("offer_id")) {
            if (PackedInt64Array(frame["founded"]).has(row["subject"])) change(row, "founded");
            else if (!PackedInt64Array(frame.get("reviewing", PackedInt64Array())).has(row["offer_id"])) change(row, "not_founded");
        } else if (kind == "research") {
            const Dictionary study = Dictionary(frame.get("studies", Dictionary())).get(subject, Dictionary());
            if (!study.is_empty()) row["study"] = study;
            if (learned.has(subject)) change(row, "learned");
            else if (waiting.has(subject) && String(row["status"]) != "activating") change(row, "activating", true);
        } else if (kind == "tax" && settlement && fiscal_day > int64_t(row["start"])) {
            // Do not attribute an interval straddling the effective date to the new rate.
            if (last_interval > 0 && fiscal_day - last_interval >= int64_t(row["start"])) {
                const Dictionary lane = Dictionary(frame.get("lanes", Dictionary())).get(subject, Dictionary());
                if (lane.is_empty()) { change(row, "no_sample"); continue; }
                row["actual"] = lane["amount"];
                row["base_after"] = lane["base"];
                row["comparable"] = last_interval == int64_t(row["interval"]) && int64_t(row["sample"]) >= 0 &&
                    bool(row.get("known", false));
                change(row, "settled");
            }
        } else if (kind == "sales" && frame.has("industry")) {
            const Dictionary local = industry.get(row["cell"], Dictionary());
            const Dictionary stats = local.get(subject, Dictionary());
            if (stats.is_empty()) { change(row, "sales_unknown"); continue; }
            const int64_t stamp = stats.get("stamp", -1);
            if (stamp <= int64_t(row["observed"])) continue;
            row["observed"] = stamp;
            for (const char *field : {"stock", "market", "product", "processor", "demand", "sold", "retained", "output"}) {
                if (stats.has(field)) row[field] = stats[field];
                else row.erase(field);
            }
            row["stock_comparable"] = row.has("stock_before") && row.has("stock") &&
                row["market"] == row["market_before"] && row["product"] == row["product_before"];
            if (int64_t(row["retained"]) <= 0 && int64_t(row["output"]) > 0) change(row, "sales_cleared");
            else if (int64_t(row["output"]) == 0) change(row, "sales_unknown");
            else if (bool(row["stock_comparable"]) && int64_t(row["stock"]) > int64_t(row["stock_before"])) change(row, "stock_rising");
            else change(row, "sales_reviewed");
        } else if (kind == "build" && frame.has("industry")) {
            if (bool(row.get("at_capital", false)) && frame.get("capital", -1) == row["cell"] && frame.has("unemployed"))
                row["idle_now"] = frame["unemployed"];
            const Dictionary schedule = frame.get("schedule", Dictionary());
            const Dictionary building_site = schedule.get(row["cell"], Dictionary());
            const Dictionary projects = building_site.get(subject, Dictionary());
            if (projects.has(row["sequence"])) {
                row["due"] = projects[row["sequence"]];
                continue;
            }
            if (!row.has("first_output_day")) {
                const Dictionary done = frame.get("completed_orders", Dictionary());
                const Dictionary at_site = done.get(row["cell"], Dictionary());
                const Dictionary units = at_site.get(subject, Dictionary());
                const int64_t delivered = units.get(row["sequence"], 0);
                if (delivered <= 0 || int64_t(row.get("accepted_units", delivered)) != delivered) {
                    // The order has left the queue, but local capacity alone cannot
                    // identify who built it. Never report somebody else's building.
                    change(row, "unobserved");
                    continue;
                }
                row["completed_units"] = delivered;
                row["first_output_day"] = day;
                change(row, "operating", true);
            }
            const Dictionary local = industry.get(row["cell"], Dictionary());
            const Dictionary stats = local.get(subject, Dictionary());
            if (stats.is_empty()) {
                change(row, "reviewed");
                continue;
            }
            row["building_id"] = stats["id"];
            for (const char *key : {"product", "demand", "processor", "market", "stock"}) {
                if (stats.has(key)) row[key] = stats[key];
                else row.erase(key);
            }
            row["stock_comparable"] = row.has("stock_before") && row.has("stock") &&
                row["market"] == row["market_before"] && row["product"] == row["product_before"];
            row["now"] = stats["filled"];
            const int64_t stamp = stats.get("stamp", -1);
            if (stamp <= int64_t(row.get("last_check", row["first_output_day"]))) continue;
            row["last_check"] = stamp;
            row["checks"] = int64_t(row.get("checks", 0)) + 1;
            row["retained"] = stats.get("retained", 0);
            const bool unsold = int64_t(row["retained"]) > 0;
            row["unsold"] = unsold ? int64_t(row.get("unsold", 0)) + 1 : 0;
            if (int64_t(row["unsold"]) >= 2) {
                change(row, "check_sales");
                // One market follow-up per place and industry, separate from
                // each order's final cost and its own before/after observations.
                Dictionary follow;
                for (int j = records.size() - 1; j >= 0; --j) {
                    const Dictionary prior = records[j];
                    if (String(prior["kind"]) == "sales" && prior["cell"] == row["cell"] && prior["subject"] == row["subject"] &&
                            (bool(prior["open"]) || int64_t(prior["date"]) == day)) { follow = prior; break; }
                }
                if (follow.is_empty()) {
                    follow = create("sales", "sales_watch", 0, row["cell"], subject);
                    follow["open"] = true;
                    follow["speaker"] = speaker("industry", subject);
                    follow["observed"] = stamp;
                    follow["origin"] = row["id"];
                    for (const char *field : {"stock", "market", "product", "processor", "demand", "sold", "retained", "output"})
                        if (stats.has(field)) follow[field] = stats[field];
                    if (stats.has("stock")) for (const char *key : {"market", "stock", "product"}) follow[String(key) + "_before"] = stats[key];
                }
                row["followup"] = follow["id"];
            }
            else if (int64_t(row["checks"]) >= 3) change(row, "reviewed");
        }
    }
}

void AdvisoryCouncil::commit(int64_t owner, int64_t date, int64_t year_days, const Dictionary &frame,
        const Array &missions, const Array &construction) {
    if (owner <= 0 || (country && country != owner) || date <= day || year_days <= 0) return;
    country = owner;
    day = date;
    length = year_days;
    // Decisions use the roster visible when the order was issued. New
    // observations and hand-offs below use the newly committed identities.
    apply_orders();
    const int64_t new_era = frame.get("era", era);
    if (era >= 0 && new_era > era) create("era", "advanced", 0, -1, new_era, true);
    era = new_era;
    if (frame.has("people")) advisors = frame["people"];
    if (!diplomacy && bool(frame.get("contact", false))) {
        diplomacy = true;
        create("diplomacy", "contact", 0, -1, 0, true);
    }
    if (!military && bool(frame.get("military", false))) {
        military = true;
        create("military", "unlocked", 0, -1, 0, true);
    }
    if (bool(frame.get("reward_pending", false)) && !bool(facts.get("reward_pending", false)))
        create("reward", "awaiting", 0, -1, new_era);
    if (String(frame.get("era_status", "")) == "ready" && String(facts.get("era_status", "")) != "ready")
        create("era", "available", 0, -1, new_era);
    if (String(frame.get("war_status", "")) == "available" && String(facts.get("war_status", "")).is_empty())
        create("research", "available", 0, -1, frame.get("war_tech", -1));
    // Announce the nearest newly quoted destination once, even if another
    // site is still open. A changed party limit or route order is not news.
    const Array sites = frame.get("frontier", Array());
    const Array previous = facts.get("frontier", Array());
    for (int i = 0; i < sites.size(); ++i) {
        const Dictionary site = sites[i];
        bool known = false;
        for (int j = 0; j < previous.size(); ++j)
            if (Dictionary(previous[j])["cell"] == site["cell"]) { known = true; break; }
        if (known) continue;
        Dictionary notice = create("expedition", "available", 0, site["cell"], -1);
        notice["source_cell"] = site["source"];
        notice["estimate"] = site["travel"];
        break;
    }
    for (int i = 0; i < missions.size(); ++i) expedition(missions[i]);
    const Dictionary prior = facts.get("industry", Dictionary());
    for (int i = 0; i < construction.size(); ++i) {
        const Dictionary event = construction[i];
        if (int64_t(event.get("country_handle", 0)) != owner) continue;
        const bool ok = event.get("ok", false);
        const bool remove = String(event.get("command", "")).ends_with("demolish");
        const int32_t cell = event["cell_idx"], type = event["type_id"];
        Dictionary row = create(remove ? "demolish" : "build", ok ? (remove ? "removed" : "started") : "rejected",
            event["sequence"], cell, type);
        row["paid"] = event.get("cash_paid", 0);
        row["ordered_units"] = event.get("ordered_units", 0);
        row["accepted_units"] = event.get("accepted_units", 0);
        row["goods"] = event.get("treasury_goods_used", 0);
        row["market_goods"] = event.get("market_goods_used", 0);
        row["reason"] = event.get("code", "");
        const Dictionary old = prior.get(cell, Dictionary());
        const Dictionary stats = old.get(type, Dictionary());
        row["before_count"] = stats.get("count", 0);
        row["before"] = stats.get("filled", 0);
        if (stats.has("stock")) {
            row["stock_before"] = stats["stock"];
            row["market_before"] = stats["market"];
            row["product_before"] = stats["product"];
        }
        row["baseline_known"] = prior.has(cell);
        if (cell == int64_t(facts.get("capital", -1))) row["at_capital"] = true;
        row["open"] = ok && !remove;
    }
    audit(frame);
    if (frame.has("procurement")) audit_budget(frame["procurement"]);
    if (frame.has("forces")) {
        const Dictionary forces = frame["forces"];
        if (forces.has("strength")) facts["strength"] = forces["strength"];
        audit_forces(forces);
    }
    if (frame.has("people")) rotate_offices(frame);
    for (const char *field : {"capital", "industry", "unemployed", "vacancies", "frontier", "war_tech", "research", "lanes",
            "war_status", "era_status", "era_progress", "reward_pending", "met", "required", "cash", "settlement", "studies", "research_options",
            "era_hint", "fiscal_report", "shortage"})
        if (frame.has(field)) facts[field] = frame[field];
    if (day / length >= 8) archive();
    project();
}

void AdvisoryCouncil::archive() {
    int kept = 0;
    for (int i = 0; i < records.size(); ++i) {
        const Dictionary row = records[i];
        const int64_t date = row["date"];
        if (bool(row["open"]) || bool(row["pinned"]) || bool(row["major"]) || (day - date) / length < 8) {
            if (i != kept) records[kept] = row;
            ++kept;
            continue;
        }
        const int64_t year = date / length;
        Dictionary bucket;
        for (int j = 0; j < summaries.size(); ++j) {
            if (int64_t(Dictionary(summaries[j])["year"]) == year) { bucket = summaries[j]; break; }
        }
        if (bucket.is_empty()) {
            bucket["year"] = year;
            bucket["totals"] = Dictionary();
            summaries.push_back(bucket);
        }
        tally(bucket, row);
    }
    if (records.size() != kept) records.resize(kept);
}

bool AdvisoryCouncil::keep(int64_t id) {
    for (int i = 0; i < records.size(); ++i) {
        Dictionary row = records[i];
        if (int64_t(row["id"]) == id) {
            row["pinned"] = true;
            // This is a player preference. Do not run advice or ranking on the UI thread.
            Dictionary updated = publication.duplicate();
            Array list = Array(publication["records"]).duplicate();
            Dictionary saved = Dictionary(list[i]).duplicate();
            saved["pinned"] = true;
            list[i] = saved;
            updated["records"] = list;
            publication = updated;
            return true;
        }
    }
    return false;
}

void AdvisoryCouncil::project() {
    Dictionary result = facts.duplicate();
    result.erase("industry");
    result.erase("lanes");
    result["country"] = country;
    result["day"] = day;
    result["year_length"] = length;
    result["serial"] = serial;
    result["politics"] = politics;
    result["diplomacy"] = diplomacy;
    result["military"] = military;
    result["state"] = speaker("state");
    result["finance"] = speaker("finance");
    result["industry_advisor"] = speaker("industry");
    Array goals;
    auto goal = [&](const String &key, const String &reason, const String &office, const Array &actions,
                    int64_t cell = -1, int64_t subject = -1) {
        Dictionary item;
        item["key"] = key;
        item["reason"] = reason;
        item["speaker"] = result[office];
        item["actions"] = actions;
        item["cell"] = cell;
        item["subject"] = subject;
        goals.push_back(item);
        return item;
    };
    const int64_t home = facts.get("capital", -1);
    const Array sites = facts.get("frontier", Array());
    const bool hiring = int64_t(facts.get("vacancies", 0)) > 0;
    const bool idle = int64_t(facts.get("unemployed", 0)) > 0;
    if (home >= 0) {
        auto land = goal("land", sites.is_empty() ? "survey" : politics ? "expand" : "second", "state",
            Array::make("geography", "families", "dispatch", "progress"), home);
        land["sites"] = sites;
        auto work = goal("work", !idle ? "staff" : hiring ? "match" : "jobs", "industry_advisor",
            idle && !hiring ? Array::make("buildings", "population", "industry", "market") :
                Array::make("population", "buildings", "industry", "market"), home);
        work["other"] = result["finance"];
        const Dictionary local = Dictionary(facts.get("industry", Dictionary())).get(home, Dictionary());
        const Array types = local.keys();
        Array sectors;
        // Interests influence the order of comparable options, never their price or availability.
        for (int i = 0; i < types.size(); ++i) {
            const int64_t type = types[i];
            Dictionary option = Dictionary(local[type]).duplicate();
            option["type"] = type;
            const Dictionary person = speaker("industry", type);
            option["speaker"] = person;
            const bool working = int64_t(option["filled"]) > 0 && int64_t(option["sold"]) > 0;
            option["priority"] = 16 * int(bool(option.get("eligible", false))) + 8 * int(working) +
                4 * int(int64_t(option["output"]) <= int64_t(option["sold"])) +
                2 * int(bool(person.get("family_interest", false))) + int(bool(person.get("job_interest", false)));
            sectors.push_back(option);
        }
        work["sectors"] = sectors;
        build_options(work);
    }
    const bool scarce = !Dictionary(facts.get("shortage", Dictionary())).is_empty();
    auto money = goal("money", scarce ? "shortage" : "cash", "finance", scarce ? Array::make("market", "treasury", "tax", "strata") :
        Array::make("treasury", "tax", "market", "strata"), scarce ? home : -1);
    money["other"] = result["industry_advisor"];
    if (scarce) money["shortage"] = facts["shortage"];
    const String war = facts.get("war_status", "");
    auto science = goal("science", war.is_empty() ? "research" : war, "state", Array::make("technology"), -1,
        war.is_empty() ? facts.get("research", -1) : facts.get("war_tech", -1));
    science["options"] = facts.get("research_options", PackedInt32Array());
    science["studies"] = facts.get("studies", Dictionary());
    const Dictionary budget = facts.get("budget_report", Dictionary());
    if (budget.has("source") && !Dictionary(science["studies"]).is_empty() && int64_t(Dictionary(budget["source"])["cell"]) == home)
        science["research_source"] = budget["source"];
    if (int64_t(facts.get("required", 0)) > 0 && String(facts.get("era_status", "")) != "max") {
        const Dictionary hint = facts.get("era_hint", Dictionary());
        const String key = hint.get("key", "");
        Array actions = Array::make("era");
        if (!bool(facts.get("reward_pending", false)) && key != "reward") {
            if (key == "tech") actions.push_back("technology");
            else if (key == "population" || key == "buildings") actions.push_back(key == "population" ? "strata" : "industry");
            else if (key == "trade") actions.push_back("market");
            else actions.push_back("treasury");
        }
        goal("era", facts.get("era_status", ""), "state", actions);
    }
    if (politics) goal("politics", "rule", "state", Array::make("politics", "ideology", "districts"));
    if (military) goal("military", "army", "state", Array::make("military", "corps"));
    if (diplomacy) goal("diplomacy", "relations", "state", Array::make("diplomacy"));
    result["goals"] = goals;
    // Reuse immutable closed entries between days. Do not expose the mutable ledger.
    const Array old = publication.get("records", Array());
    Array published;
    published.resize(records.size());
    for (int i = 0; i < records.size(); ++i) {
        const Dictionary row = records[i];
        if (i < old.size()) {
            const Dictionary previous = old[i];
            if (!bool(row["open"]) && row["id"] == previous["id"] && row["serial"] == previous["serial"] &&
                    row["pinned"] == previous["pinned"]) {
                published[i] = previous;
                continue;
            }
        }
        Dictionary copy = row.duplicate(true);
        if (bool(row["open"])) copy["handler"] = current_handler(row, result);
        published[i] = copy;
    }
    result["records"] = published;
    result["summaries"] = summaries.duplicate(true);
    compile_years(result, published);
    publication = result;
}
} // namespace pk
