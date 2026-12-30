#include "advisory_council.h"

namespace pk {
using namespace godot;

void AdvisoryCouncil::audit_budget(const Dictionary &sample) {
    const int64_t stamp = sample.get("sample", -1);
    if (stamp < 0 || stamp > day) return;
    const Array orders = sample["orders"];
    const PackedInt64Array daily = sample["daily"], paid = sample["previous_paid"];
    const Dictionary policy = sample["applied"];
    if (daily.size() != 4 || paid.size() != 3) return;
    const Dictionary previous = facts.get("budget_report", Dictionary());
    const int64_t last = previous.get("sample", -1);
    if (last >= stamp) return;
    Dictionary report;
    report["sample"] = stamp;
    report["limit"] = daily[0];
    report["research_limit"] = daily[1];
    if (last >= 0) {
        report["from"] = last;
        report["paid"] = paid;
        if (int64_t(previous.get("research_limit", 0)) > 0 && daily[1] > 0 && paid[0] == 0 && sample.has("source"))
            report["source"] = sample["source"];
    }
    facts["budget_report"] = report;
    for (int i = 0; i < records.size(); ++i) {
        Dictionary row = records[i];
        if (!bool(row["open"]) || row["kind"] != "budget") continue;
        if (row["status"] == "budget_active") {
            if (int64_t(row["applied_day"]) == last) {
                row["budget_paid"] = paid;
                row["next_sample"] = stamp;
                if (report.has("source")) row["research_source"] = report["source"];
                change(row, "budget_settled");
            }
            continue;
        }
        // Only the last policy folded into the frozen allocation owns that
        // period. Earlier requests may have supplied an inherited share.
        for (int j = 0; j < orders.size(); ++j) {
            const Dictionary order = orders[j];
            if (order["sequence"] != row["sequence"] || order["effective_day"] != row["budget_day"]) continue;
            if (j + 1 < orders.size()) {
                change(row, "replaced");
                break;
            }
            row["applied"] = policy;
            row["daily"] = daily;
            row["applied_day"] = stamp;
            change(row, "budget_active", true);
            break;
        }
    }
}
} // namespace pk
