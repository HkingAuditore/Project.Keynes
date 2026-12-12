#include "military_core.h"
#include "military_core_internal.h"

#include <algorithm>
#include <atomic>
#include <cmath>
#include <string>
#include <utility>

namespace pk {
using namespace mil;

// ============================================================== events

// Design 19.1 payload schemas (military-runtime.md §10).
uint16_t military_event_payload_schema(uint16_t type) {
    switch (type) {
        case MILITARY_EVENT_WAR_DECLARED: return 20;
        case MILITARY_EVENT_WAR_ENDED: return 20;
        case MILITARY_EVENT_BATTLE_RESOLVED: return 21;
        case MILITARY_EVENT_CELL_CONTROL_CHANGED: return 22;
        case MILITARY_EVENT_ARMY_DESTROYED: return 21;
        case MILITARY_EVENT_COUNTRY_ANNEXED: return 23;
        case MILITARY_EVENT_CONVOY_INTERCEPTED: return 24;
        case MILITARY_EVENT_LEVY_APPLIED: return 25;
        default: return 20;
    }
}

void MilitaryCore::push_event(const MilitaryEvent &event) {
    MilitaryEvent e = event;
    // Design 19.1: every Military event carries its payload schema (20..25).
    if (e.payload_schema == 0) e.payload_schema = military_event_payload_schema(e.type);
    e.id = _next_event_id++;
    const size_t cap = (size_t)MILITARY_EVENT_RING_CAPACITY;
    auto key = [](const MilitaryEvent &row) {
        return EventKey{row.type, row.war_id, row.cell, row.i0, row.i1};
    };
    // An executor thread can host multiple worlds, including two branches
    // resumed on the same day. Never reuse row offsets from another ring.
    auto rebuild = [&]() {
        _event_day_rows.clear();
        _event_index_day = e.day;
        for (size_t i = _events.size(); i && _events[i - 1].day == e.day; --i) {
            ++_report.event_index_rows_visited;
            _event_day_rows[key(_events[i - 1])] = i - 1;
        }
    };
    if (_event_index_day != e.day) rebuild();
    const auto hit = _event_day_rows.find(key(e));
    if (hit != _event_day_rows.end()) {
        MilitaryEvent &prev = _events[hit->second];
        prev.value += e.value;
        prev.id = e.id;
        ++_report.event_coalesced;
        return;
    }
    if (_events.size() >= cap) {
        _events.erase(_events.begin());
        ++_report.event_evictions;
        ++_report.event_coalesced;
        rebuild();
    }
    _event_day_rows.emplace(key(e), _events.size());
    _events.push_back(e);
}

std::vector<MilitaryEvent> MilitaryCore::events_after(uint64_t after_id, size_t limit) const {
    std::vector<MilitaryEvent> out;
    if (limit == 0) return out;
    out.reserve(std::min(limit, _events.size()));
    for (const MilitaryEvent &e : _events) {
        if (e.id <= after_id) continue;
        out.push_back(e);
    }
    // Coalescing refreshes a row's id without moving its position. Page by
    // sequence, not ring offset, so the caller's cursor cannot jump over a row.
    std::sort(out.begin(), out.end(), [](const auto &a, const auto &b) { return a.id < b.id; });
    if (out.size() > limit) out.resize(limit);
    return out;
}

} // namespace pk
