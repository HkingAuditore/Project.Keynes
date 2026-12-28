#pragma once

#include "economy_cost_probe.h"

namespace pk {
// One dispatch on one worker. Export after measurement, never inside a quote.
struct TradeProfile {
    using Clock = std::chrono::steady_clock;
    bool enabled = false;
    uint64_t searches = 0, probes = 0, budget_probes = 0, visited = 0;
    uint64_t disconnected_hits = 0;
    double summary = 0, quotes = 0, sorting = 0, arbitration = 0;
    Clock::time_point mark;

    TradeProfile() {
        const char *path = runtime_switch_value(RuntimeSwitch::PK_ECONOMY_COST_CSV);
        enabled = path && *path;
    }
    void start() {
        if (!enabled) return;
        probes = searches = budget_probes = 0;
        summary = 0;
        mark = Clock::now();
    }
    void lap(double &field) {
        if (!enabled) return;
        const auto now = Clock::now();
        field = std::chrono::duration<double, std::milli>(now - mark).count();
        mark = now;
    }
    void finish(int64_t day, size_t active, size_t orders, size_t candidates, size_t accepted) {
        if (!enabled) return;
        double settlement = 0;
        lap(settlement);
        EconomyCostProbe::record("trade.summary", day, summary, active);
        EconomyCostProbe::record("trade.match_quote", day, quotes, probes);
        EconomyCostProbe::record("trade.sort", day, sorting, candidates);
        EconomyCostProbe::record("trade.arbitration", day, arbitration, budget_probes);
        EconomyCostProbe::record("trade.book_settle", day, settlement, accepted);
        EconomyCostProbe::record("trade.profit_searches", day, 0, searches);
        EconomyCostProbe::record("trade.open_orders", day, 0, orders);
    }
};
inline thread_local TradeProfile trade_profile;
} // namespace pk
