#include "military_core_internal.h"

namespace pk {

void MilitaryCore::record_consumption(int32_t country, int64_t quantity) {
    _ledger_consumed += quantity;
    if (size_t(country) < _policies.size())
        MilitaryCampaignAccount::credit(_policies[country].consumed_today, quantity);
}

// The national budget has no per-war invoices. Split each country's actual
// expense once across concurrent conflicts, in stable war-id order. D+1 receipts
// settle before treaties change the set; physical use follows today's orders.
void MilitaryCore::allocate_campaign_expenses(bool cash) {
    std::map<int32_t, std::vector<std::pair<int32_t, MilitaryCampaignAccount *>>> participating;
    for (auto &war : _wars) {
        if (!war.active) continue;
        for (int s : {0, 1}) {
            const auto slot = s ? war.defender_slot : war.attacker_slot;
            if (size_t(slot) >= _policies.size() || country_handle_for_slot(slot) !=
                (s ? war.defender_handle : war.attacker_handle)) continue;
            participating[slot].emplace_back(war.id, &war.account[s]);
        }
    }
    for (auto &[slot, shares] : participating) {
        const auto &policy = _policies[slot];
        const auto &paid = policy.paid.front();
        auto amount = cash ? paid.payroll : policy.consumed_today;
        if (cash) {
            MilitaryCampaignAccount::credit(amount, paid.procurement);
            MilitaryCampaignAccount::credit(amount, paid.upkeep);
        }
        if (amount <= 0) continue;
        std::sort(shares.begin(), shares.end(), [](const auto &a, const auto &b) { return a.first < b.first; });
        const int64_t n = int64_t(shares.size());
        for (int64_t i = 0; i < n; ++i) {
            auto &a = *shares[i].second;
            MilitaryCampaignAccount::credit(cash ? a.paid : a.consumed, amount / n + (i < amount % n));
        }
    }
}

void MilitaryCore::record_campaign_losses(int32_t id, const std::vector<MilitaryIntent> &batch, size_t begin) {
    if (begin == batch.size()) return;
    auto *war = find_war(id);
    if (!war) return;
    for (size_t i = begin; i < batch.size(); ++i) {
        const auto &row = batch[i];
        if (row.kind != MILITARY_INTENT_CASUALTY && row.kind != MILITARY_INTENT_GARRISON_CASUALTY) continue;
        if (row.country_a != war->attacker_handle && row.country_a != war->defender_handle) continue;
        auto &account = war->account[row.country_a == war->attacker_handle ? 0 : 1];
        MilitaryCampaignAccount::credit(account.losses, row.count);
    }
}

void MilitaryCore::settle_war_devastation(const MilitaryIntentReceipt &r) {
    if (!r.ok) return;
    if (r.buildings_destroyed <= 0 && r.civilians_killed <= 0 &&
        r.loot_cash <= 0 && r.loot_goods <= 0) return;
    const int32_t war_id = int32_t(r.source_id & 0x0FFFFFFFull);
    if (MilitaryWar *war = find_war(war_id)) {
        if (r.country_handle != 0 &&
            (r.country_handle == war->attacker_handle || r.country_handle == war->defender_handle)) {
            const int att_side = (r.country_handle == war->attacker_handle) ? 0 : 1;
            const int def_side = 1 - att_side;
            MilitaryCampaignAccount::credit(war->account[def_side].buildings_destroyed, r.buildings_destroyed);
            MilitaryCampaignAccount::credit(war->account[def_side].civilians_killed, r.civilians_killed);
            MilitaryCampaignAccount::credit(war->account[att_side].loot_cash, r.loot_cash);
            MilitaryCampaignAccount::credit(war->account[att_side].loot_goods, r.loot_goods);
        }
    }
    MilitaryEvent event;
    event.day = _last_day;
    event.type = MILITARY_EVENT_WAR_DEVASTATION;
    event.war_id = war_id;
    event.payload_schema = 26;
    event.cell = r.cell;
    event.i0 = uint64_t(std::max<int64_t>(0, r.buildings_destroyed));
    event.i1 = uint64_t(std::max<int64_t>(0, r.civilians_killed));
    event.i2 = uint64_t(std::max<int64_t>(0, r.loot_cash));
    event.i3 = uint64_t(std::max<int64_t>(0, r.loot_goods));
    event.value = r.buildings_destroyed + r.civilians_killed;
    push_event(event);
}

// Before installing a checkpoint, pair every MILB row with exactly one
// signed liability. Two equal quantities cannot substitute for one another.
bool MilitaryCore::matches_treaty_goods(const std::vector<MilitaryIntent> &pending) const {
    std::map<uint64_t, const MilitaryIntent *> rows;
    for (const auto &row : pending) {
        if (row.kind != MILITARY_INTENT_TRANSFER_GOODS || row.amount || row.cell != -1 ||
            !rows.emplace(row.source_id, &row).second) return false;
    }
    for (const auto &war : _wars) for (const auto &[serial, due] : war.goods_due) {
        const auto it = rows.find(war.goods_source(serial));
        const auto payer = due.payer_side ? war.defender_handle : war.attacker_handle;
        if (it == rows.end() || it->second->country_a != payer ||
            it->second->good != due.good || it->second->count != due.quantity) return false;
        rows.erase(it);
    }
    return rows.empty();
}

void MilitaryCore::settle_treaty_transfer(const MilitaryIntentReceipt &receipt) {
    const uint32_t id = uint32_t(receipt.source_id);
    if (!id || id > INT32_MAX) return;
    auto *war = find_war(int32_t(id));
    if (!war || !receipt.country_handle || (receipt.country_handle != war->attacker_handle &&
        receipt.country_handle != war->defender_handle)) return;
    const int side = receipt.country_handle == war->attacker_handle ? 0 : 1;
    auto &payer = war->account[side];
    if (!payer.pending) return;
    const auto serial = uint32_t(receipt.source_id >> 32);
    if (receipt.kind == MILITARY_INTENT_TRANSFER_GOODS) {
        const auto it = war->goods_due.find(serial);
        // Country opcode 24 returns transferred GOODS_SCALE units, not money.
        // A committed zero fill is terminal; rejected requests carry no fill.
        if (it == war->goods_due.end() || it->second.payer_side != side || receipt.ok > 1 ||
            receipt.committed_amount != 0 || receipt.committed_count < 0 ||
            receipt.committed_count > it->second.quantity || (!receipt.ok && receipt.committed_count)) return;
        war->goods_due.erase(it);
    } else if (payer.pending <= war->goods_pending(side)) {
        return; // an unrelated receipt cannot spend a goods liability
    } else if (serial) {
        if (receipt.kind != MILITARY_INTENT_TRANSFER_CASH) return;
        auto it = std::find_if(_reparations.begin(), _reparations.end(), [&](const auto &row) {
            return row.source() == receipt.source_id && row.payer == receipt.country_handle && row.pending_amount > 0;
        });
        if (it == _reparations.end()) return;
        const int64_t paid = receipt.ok ? receipt.committed_amount : 0;
        if (paid < 0 || paid > it->pending_amount) return;
        it->arrears += it->installment - paid;
        it->pending_amount = 0;
        --it->remaining;
    }
    if (war->territory_pending && (receipt.kind == MILITARY_INTENT_TRANSFER_TERRITORY ||
        receipt.kind == MILITARY_INTENT_ANNEX_COUNTRY)) --war->territory_pending;
    --payer.pending;
    if (!receipt.ok) { ++payer.failed; return; }
    auto &receiver = war->account[1 - side];
    const auto &aim = war->aims[1 - side];
    switch (receipt.kind) {
        case MILITARY_INTENT_TRANSFER_CASH:
            MilitaryCampaignAccount::credit(payer.compensation, receipt.committed_amount); break;
        case MILITARY_INTENT_TRANSFER_GOODS:
            MilitaryCampaignAccount::credit(payer.goods, receipt.committed_count); break;
        case MILITARY_INTENT_ANNEX_COUNTRY:
            payer.annexed = 1;
            if (aim.kind == MPEACE_CEDE_CELL && receipt.committed_count > 0 &&
                size_t(aim.value) < _last_digest.cell_owner_slot.size() &&
                _last_digest.cell_owner_slot[size_t(aim.value)] == (side ? war->attacker_slot : war->defender_slot))
                receiver.claim_received = 1;
            MilitaryCampaignAccount::credit(payer.ceded, receipt.committed_count);
            break;
        case MILITARY_INTENT_TRANSFER_TERRITORY:
            MilitaryCampaignAccount::credit(payer.ceded, receipt.committed_count);
            if (receipt.committed_count == 1 && aim.kind == MPEACE_CEDE_CELL && aim.value == receipt.cell)
                receiver.claim_received = 1;
            break;
    }
}

// Indices, not pointers: the publication may be copied to a pinned frame.
void MilitaryCore::prepare_campaign_results() {
    _campaign_results.clear();
    std::map<int32_t, const MilitaryReparation *> schedules;
    for (const auto &row : _reparations) schedules.emplace(row.war_id, &row);
    for (size_t i = 0; i < _wars.size(); ++i) {
        const auto &w = _wars[i];
        if (w.active || w.ended < 0) continue;
        for (int s : {0, 1}) {
            const auto country = s ? w.defender_handle : w.attacker_handle;
            if (!country || country_handle_for_slot(s ? w.defender_slot : w.attacker_slot) != country) continue;
            const auto enemy = s ? w.attacker_handle : w.defender_handle;
            const auto slot = s ? w.attacker_slot : w.defender_slot;
            const auto &us = w.account[s], &them = w.account[1 - s];
            const auto &aim = w.aims[s];
            bool achieved = false;
            switch (aim.kind) {
                case MPEACE_WHITE: achieved = us.home_secured && !us.ceded && !us.annexed; break;
                case MPEACE_CEDE_CELL: achieved = us.claim_received; break;
                case MPEACE_ANNEX: achieved = them.annexed; break;
                case MPEACE_LUMP_SUM: achieved = them.compensation >= aim.value * MILITARY_MONEY_SCALE; break;
            }
            auto &rows = _campaign_results[country];
            auto pos = std::lower_bound(rows.begin(), rows.end(), w, [&](const CampaignResult &row, const MilitaryWar &b) {
                const auto &a = _wars[row.index];
                return a.ended != b.ended ? a.ended > b.ended : a.id > b.id;
            });
            if (pos == rows.end() && rows.size() == 12) continue;
            CampaignResult result{i, s, country_handle_for_slot(slot) == enemy ? slot : -1, achieved};
            const auto schedule = schedules.find(w.id);
            if (schedule != schedules.end()) result.schedule = *schedule->second;
            rows.insert(pos, result);
            if (rows.size() > 12) rows.pop_back();
        }
    }
}

} // namespace pk
