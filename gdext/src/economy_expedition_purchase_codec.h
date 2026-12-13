#pragma once

#include "economy_runtime_binary_codec.h"
#include <limits>
#include <unordered_set>

namespace pk::expedition_purchase {
// One ordered field walk for both PKEC and the deterministic digest. Do not
// serialize host pointers, presentation-only rejection text or idle residue.
template<class Purchase, class Emit>
void encode(const Purchase &c, Emit &emit) {
    emit(c.phase); emit(c.expedition); emit(c.source_cell); emit(c.market);
    emit(c.good); emit(c.cargo_flags); emit(c.quantity); emit(c.cash);
    emit(c.transaction_id); emit(c.session_epoch); emit(c.country_generation);
    emit(c.peer_generation); emit(c.pending_request_id);
    emit(static_cast<uint8_t>(c.host_peer)); emit(static_cast<uint8_t>(c.market_applied));
    emit(static_cast<uint8_t>(c.cash_booked)); emit(static_cast<uint32_t>(c.merchant_cursor));
    emit(c.merchant_population); emit(c.merchant_population_prefix);
    emit(c.merchant_distributed); emit(c.started_day);
    emit(static_cast<uint32_t>(c.living_merchants.size()));
    for (size_t i = 0; i < c.living_merchants.size(); ++i) {
        emit(c.living_merchants[i]); emit(c.merchant_weights[i]);
    }
}

template<class Purchase, class Orphans, class Emit>
void write(const Purchase &owner, const Orphans &orphans, Emit emit) {
    emit(static_cast<uint8_t>(owner.active));
    if (owner.active) encode(owner, emit);
    emit(static_cast<uint32_t>(orphans.size()));
    for (const auto &c : orphans) encode(c, emit);
}

template<class Purchase, class Orphans, class Valid>
bool read(const std::vector<uint8_t> &bytes, size_t &cursor, Purchase &owner,
          Orphans &orphans, size_t slots, Valid valid) {
    Purchase loaded;
    Orphans detached;
    std::unordered_set<uint64_t> ids;
    const auto take = [&](auto &v) { return binary_codec::read_le(bytes, cursor, v); };
    const auto decode = [&](Purchase &c, bool orphan) {
        uint8_t host, applied, booked;
        uint32_t paid, count;
        if (!take(c.phase) || !take(c.expedition) || !take(c.source_cell) || !take(c.market) ||
            !take(c.good) || !take(c.cargo_flags) || !take(c.quantity) || !take(c.cash) ||
            !take(c.transaction_id) || !take(c.session_epoch) || !take(c.country_generation) ||
            !take(c.peer_generation) || !take(c.pending_request_id) || !take(host) ||
            !take(applied) || !take(booked) || !take(paid) || !take(c.merchant_population) ||
            !take(c.merchant_population_prefix) || !take(c.merchant_distributed) ||
            !take(c.started_day) || !take(count) || count > slots || paid > count ||
            c.quantity <= 0 || c.cash < 0 || c.started_day < 0 || host > 1 || applied > 1 ||
            booked > 1 || (c.cash > 0 && !count) || !valid(c, orphan)) return false;
        const bool pending = c.phase == 1 || c.phase == 5;
        if ((!pending && (orphan || (c.phase != 4 && c.phase != 6))) ||
            pending != (c.pending_request_id != 0) ||
            (pending && (!host || !ids.insert(c.pending_request_id).second)) ||
            (c.phase == 1 && (applied || booked || paid || c.transaction_id)) ||
            (c.phase != 1 && (!applied || !c.transaction_id || paid != count ||
                booked != (c.cash > 0))) ||
            c.merchant_distributed != (c.phase == 1 ? 0 : c.cash)) return false;
        int64_t total = 0;
        std::unordered_set<int32_t> seen;
        for (uint32_t i = 0; i < count; ++i) {
            int32_t slot;
            int64_t weight;
            if (!take(slot) || !take(weight) || slot < 0 || static_cast<size_t>(slot) >= slots ||
                !seen.insert(slot).second || weight <= 0 ||
                weight > std::numeric_limits<int64_t>::max() - total) return false;
            total += weight;
            c.living_merchants.push_back(slot);
            c.merchant_weights.push_back(weight);
        }
        if (c.merchant_population != total || c.merchant_population_prefix != (paid ? total : 0))
            return false;
        c.host_peer = host; c.market_applied = applied; c.cash_booked = booked;
        c.merchant_cursor = paid; c.active = true;
        return true;
    };
    uint8_t active;
    uint32_t count;
    if (!take(active) || active > 1 || (active && !decode(loaded, false)) ||
        !take(count) || count > (bytes.size() - cursor) / 100) return false;
    for (uint32_t i = 0; i < count; ++i) {
        detached.emplace_back();
        if (!decode(detached.back(), true)) return false;
    }
    if (cursor != bytes.size()) return false;
    owner = std::move(loaded);
    orphans = std::move(detached);
    return true;
}
} // namespace pk::expedition_purchase
