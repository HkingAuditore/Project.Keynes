#pragma once

#include "economy_runtime_binary_codec.h"
#include "economy_runtime_expedition_purchase.h"
#include "runtime_pod_protocol.h"
#include <limits>
#include <unordered_set>

namespace pk::expedition_codec {

// One field order for the wire and the deterministic digest. A failed or
// inactive line has no continuation. Diagnostic strings never control a retry.
template<class Line, class Field>
bool fields(Line &c, Field field) {
    return field(c.phase) && field(c.expedition) && field(c.source_cell) &&
        field(c.market) && field(c.good) && field(c.cargo_flags) &&
        field(c.quantity) && field(c.cash) && field(c.transaction_id) &&
        field(c.session_epoch) && field(c.country_generation) && field(c.peer_generation) &&
        field(c.pending_request_id) && field(c.merchant_population) &&
        field(c.merchant_population_prefix) && field(c.merchant_distributed) && field(c.started_day);
}

template<class Emit>
void emit_line(const EconomyExpeditionPurchase &c, Emit emit) {
    fields(c, [&](auto v) { emit(v); return true; });
    emit(static_cast<uint8_t>((c.host_peer ? 1 : 0) | (c.market_applied ? 2 : 0) | (c.cash_booked ? 4 : 0)));
    emit(static_cast<uint32_t>(c.merchant_cursor));
    emit(static_cast<uint32_t>(c.living_merchants.size()));
    for (size_t i = 0; i < c.living_merchants.size(); ++i) {
        emit(c.living_merchants[i]);
        emit(c.merchant_weights[i]);
    }
}

template<class Emit>
void emit_all(const EconomyExpeditionPurchase &active, const std::vector<EconomyExpeditionPurchase> &orphans, Emit emit) {
    emit(static_cast<uint8_t>(active.active));
    if (active.active) emit_line(active, emit);
    emit(static_cast<uint32_t>(orphans.size()));
    for (const auto &c : orphans) emit_line(c, emit);
}

template<class Mix>
void digest(const EconomyExpeditionPurchase &active,
            const std::vector<EconomyExpeditionPurchase> &orphans, Mix mix) {
    if (!active.active && orphans.empty()) return;
    mix(0x4558504255593031ULL); // EXPBUY01
    emit_all(active, orphans, mix);
}

inline bool read_all(const std::vector<uint8_t> &bytes, size_t &cursor,
              EconomyExpeditionPurchase &active, std::vector<EconomyExpeditionPurchase> &orphans) {
    auto read = [&](auto &v) { return binary_codec::read_le(bytes, cursor, v); };
    std::unordered_set<uint64_t> ids;
    auto line = [&](EconomyExpeditionPurchase &c, bool orphan) {
        uint8_t flags = 0;
        uint32_t paid = 0, count = 0;
        if (!fields(c, read) || !read(flags) || flags > 7 || !read(paid) || !read(count) ||
            count > (bytes.size() - cursor) / 12 || paid > count ||
            (orphan ? c.expedition != -1 : c.expedition < 0) || c.source_cell < 0 ||
            c.market < 0 || c.good < 0 || c.cargo_flags > 1 || c.started_day < 0 ||
            c.quantity <= 0 || c.cash < 0 || (c.cash && !count)) return false;
        c.active = true;
        c.host_peer = (flags & 1) != 0;
        c.market_applied = (flags & 2) != 0;
        c.cash_booked = (flags & 4) != 0;
        c.merchant_cursor = paid;
        const bool waiting = c.phase == 1 || c.phase == 5;
        if ((!waiting && (orphan || (c.phase != 4 && c.phase != 6))) ||
            c.host_peer != waiting || (c.pending_request_id != 0) != waiting ||
            (waiting && !ids.insert(c.pending_request_id).second)) return false;
        // Crediting is synchronous. Daily snapshots can only precede or follow
        // the entire distribution, never interrupt an individual merchant.
        const bool credited = c.phase != 1;
        if (c.market_applied != credited || c.cash_booked != (credited && c.cash > 0) ||
            paid != (credited ? count : 0u) || c.merchant_distributed != (credited ? c.cash : 0) ||
            c.merchant_population_prefix != (credited ? c.merchant_population : 0) ||
            (credited && (!c.transaction_id || !c.session_epoch)) ||
            (!credited && (c.transaction_id || c.session_epoch || c.country_generation || c.peer_generation)))
            return false;
        int64_t total = 0;
        std::unordered_set<int32_t> seen;
        for (uint32_t i = 0; i < count; ++i) {
            int32_t slot = -1;
            int64_t weight = 0;
            if (!read(slot) || !read(weight) || slot < 0 || !seen.insert(slot).second ||
                weight <= 0 || weight > std::numeric_limits<int64_t>::max() - total) return false;
            c.living_merchants.push_back(slot);
            c.merchant_weights.push_back(weight);
            total += weight;
        }
        return total == c.merchant_population;
    };
    EconomyExpeditionPurchase staged;
    std::vector<EconomyExpeditionPurchase> cancelled;
    uint8_t present = 0;
    uint32_t count = 0;
    if (!read(present) || present > 1 || (present && !line(staged, false)) ||
        !read(count) || count > RUNTIME_ECONOMY_ASSET_QUEUE_CAPACITY) return false;
    for (uint32_t i = 0; i < count; ++i) {
        if (!line(cancelled.emplace_back(), true)) return false;
    }
    active = std::move(staged);
    orphans = std::move(cancelled);
    return true;
}

} // namespace pk::expedition_codec