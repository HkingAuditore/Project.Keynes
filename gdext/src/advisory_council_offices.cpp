#include "advisory_council.h"

#include <algorithm>
#include <map>

namespace pk {
using namespace godot;

Dictionary AdvisoryCouncil::current_handler(const Dictionary &row, const Dictionary &offices) const {
    const String kind = row["kind"];
    if (kind == "build" || kind == "demolish" || kind == "sales") return speaker("industry", row["subject"]);
    return offices[kind == "tax" || kind == "trade" || kind == "budget" ? "finance" : "state"];
}

void AdvisoryCouncil::rotate_offices(const Dictionary &frame) {
    if (publication.is_empty()) return;
    const PackedInt64Array deaths = frame.get("deaths", PackedInt64Array());
    std::map<int64_t, Dictionary> notices;
    for (const char *area : {"state", "industry", "finance"}) {
        const Dictionary was = publication[String(area) == "industry" ? "industry_advisor" : area];
        const Dictionary now = speaker(area);
        const int64_t old_id = was.get("stable_id", 0), new_id = now.get("stable_id", 0);
        if (old_id == new_id) continue;
        // Bundle concurrent handoffs by outgoing officer. Fill a vacancy using
        // the new identity so three portfolios never produce three obituaries.
        const int64_t key = old_id ? old_id : -new_id;
        auto &record = notices[key];
        if (record.is_empty()) {
            String status = old_id == 0 ? "appointed" : "departed";
            for (int i = 0; i < advisors.size(); ++i) {
                const Dictionary person = advisors[i];
                if (int64_t(person["stable_id"]) == old_id)
                    status = int64_t(person["age"]) >= 65 ? "retired" : "reassigned";
            }
            if (old_id && deaths.has(old_id)) status = "died";
            record = create("office", status, 0, -1, old_id ? old_id : new_id);
            record["speaker"] = old_id ? was : now;
            record["succession"] = Dictionary();
        }
        Dictionary successors = record["succession"];
        successors[area] = now;
    }
}

void AdvisoryCouncil::tally(Dictionary &bucket, const Dictionary &row) {
    Dictionary totals = bucket["totals"];
    const String key = String(row["kind"]) + "/" + String(row["status"]);
    totals[key] = int64_t(totals.get(key, 0)) + 1;
    auto add = [&](const char *field, int64_t value) {
        if (value <= 0) return;
        const int64_t base = bucket.get(field, 0);
        bucket[field] = base + std::min(value, INT64_MAX / 2 - 1 - base);
    };
    if (String(row["kind"]) == "build" && String(row["status"]) != "rejected") {
        add("built", row.get("completed_units", 0));
        add("spent", row.get("paid", 0));
        add("goods", row.get("goods", 0));
        add("market_goods", row.get("market_goods", 0));
        if (String(row["status"]) == "check_sales") add("warnings", 1);
    }
    if (row["kind"] == "demolish" && row["status"] == "removed") add("demolished", row.get("accepted_units", 0));
    if (String(row["status"]) == "CLAIMED" || String(row["status"]) == "RELOCATED")
        add("migrants", row.get("population", 0));
}

void AdvisoryCouncil::compile_years(Dictionary &result, const Array &published) const {
    // The year of resolution owns the count. An open matter has no resolution
    // year and enters the annual total only when its final observation arrives.
    std::map<int64_t, Dictionary> years;
    for (int i = 0; i < summaries.size(); ++i) {
        const Dictionary archived = summaries[i];
        years[int64_t(archived["year"])] = archived.duplicate(true);
    }
    for (int i = 0; i < published.size(); ++i) {
        const Dictionary row = published[i];
        if (bool(row["open"])) continue;
        const int64_t year = int64_t(row["date"]) / length;
        auto &bucket = years[year];
        if (bucket.is_empty()) { bucket["year"] = year; bucket["totals"] = Dictionary(); }
        tally(bucket, row);
    }
    Array reports;
    for (auto it = years.rbegin(); it != years.rend(); ++it) reports.push_back(it->second);
    result["years"] = reports;
}
} // namespace pk
