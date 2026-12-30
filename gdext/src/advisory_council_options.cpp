#include "advisory_council.h"

#include <tuple>

namespace pk {
using namespace godot;

// Both advisers compare the same currently feasible, single-unit quotes. They
// can agree. Disclosure affects ordering, never the quote or the command.
void AdvisoryCouncil::build_options(Dictionary &item) const {
    // Open posts and unemployed residents can coexist. Adding the same posts
    // is not a remedy until hiring and demand are supported by local evidence.
    const bool hiring = String(item["reason"]) == "jobs";
    const Array choices = item.get("sectors", Array());
    Dictionary industry, finance;
    auto preference = [](const Dictionary &option) {
        const Dictionary speaker = option["speaker"];
        return std::make_tuple(-int64_t(option["seats"]),
            -int(bool(speaker.get("job_interest", false))),
            -int(bool(speaker.get("family_interest", false))),
            int64_t(option["quote"]), int64_t(option["type"]));
    };
    auto burden = [](const Dictionary &option) {
        return std::make_tuple(int64_t(option["quote"]), int64_t(option["materials"]),
            -int64_t(option["seats"]), int64_t(option["type"]));
    };
    for (int i = 0; hiring && i < choices.size(); ++i) {
        const Dictionary option = choices[i];
        if (!bool(option.get("eligible", false)) || int64_t(option.get("seats", 0)) <= 0 ||
                int64_t(option["filled"]) <= 0 || int64_t(option["sold"]) <= 0 || int64_t(option["retained"]) > 0) continue;
        if (industry.is_empty() || preference(option) < preference(industry)) industry = option;
        if (finance.is_empty() || burden(option) < burden(finance)) finance = option;
    }
    // Limit the display after comparing the full set. Both recommendations
    // must be reachable, with the usual adviser ordering for remaining rows.
    Array visible;
    if (!industry.is_empty()) {
        visible.push_back(industry);
        if (finance["type"] != industry["type"]) visible.push_back(finance);
    }
    const int reserved = visible.size();
    for (int i = 0; i < choices.size(); ++i) {
        const Dictionary option = choices[i];
        if (reserved && (option["type"] == industry["type"] || option["type"] == finance["type"])) continue;
        int at = reserved;
        while (at < visible.size() && int64_t(Dictionary(visible[at])["priority"]) >= int64_t(option["priority"])) ++at;
        if (at >= 3) continue;
        visible.insert(at, option);
        if (visible.size() > 3) visible.pop_back();
    }
    item["sectors"] = visible;
    if (industry.is_empty()) return;
    auto proposal = [&](const Dictionary &choice, const String &area) {
        Dictionary result;
        for (const char *key : {"type", "seats", "quote", "materials"}) result[key] = choice[key];
        result["speaker"] = speaker(area, choice["type"]);
        return result;
    };
    item["employment_plan"] = proposal(industry, "industry");
    item["finance_plan"] = proposal(finance, "finance");
    item["treasury"] = facts.get("cash", 0);
}
} // namespace pk
