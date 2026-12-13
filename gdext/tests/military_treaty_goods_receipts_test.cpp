// Standalone, like military_core_perf_trace.cpp: omit military_core_selftest.cpp
// from the other translation units because this file uses its Sim fixture.
#include "../src/military_core_selftest.cpp"

namespace pk {
namespace {
bool goods_receipts(bool reject_first, bool cold, bool equal, std::string &report) {
    Sim sim;
    const auto terrain = make_hex_terrain(kW, kH);
    if (!sim.init(terrain, 777) || !sim.step()) { report += sim.error; return false; }
    auto &core = sim.core;
    MilitaryWar war;
    war.id = 1; war.active = 1; war.start_day = 0;
    war.attacker_slot = 0; war.defender_slot = 1;
    war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
    core._wars.push_back(war);
    std::vector<MilitaryIntent> terms;
    core.execute_treaty(core._wars.front(), {MPEACE_GOODS, 0, 0, MPEACE_GOODS, 1, 0},
                        {20, 20}, 0, core._last_day, terms);
    core.sync_fronts(sim.dg, false);
    ST_CHECK(terms.size() == 2 && terms[0].good == 0 && terms[1].good == 1 &&
             core._wars.front().account[1].pending == 2, "two distinct goods await settlement");
    ST_CHECK(terms[0].source_id != terms[1].source_id && uint32_t(terms[0].source_id) == 1 &&
             uint32_t(terms[1].source_id) == 1, "war identity plus distinct clause identities");
    auto receipt = [&](size_t i, int64_t actual, bool ok) {
        MilitaryIntentReceipt r;
        r.kind = terms[i].kind; r.source_id = terms[i].source_id;
        r.country_handle = terms[i].country_a; r.cell = terms[i].cell;
        r.request_sequence = 100 + i; r.ok = ok; r.committed_count = ok ? actual : 0;
        return r;
    };
    const auto first = receipt(1, 7, !reject_first); // reverse clause order, partial fulfillment
    const auto second = receipt(0, equal ? 7 : 11, true);
    const auto before = core.encode();
    if (cold && !reject_first && !equal) {
        Sim target;
        if (!target.init(terrain, 777)) { report += target.error; return false; }
        const auto unchanged = target.core.encode();
        for (int bad = 0; bad < 7; ++bad) {
            auto rows = terms;
            switch (bad) {
                case 0: rows.pop_back(); break;
                case 1: rows[1] = rows[0]; break;
                case 2: rows[0].good = 1; break;
                case 3: ++rows[0].count; break;
                case 4: rows[0].country_a = war.attacker_handle; break;
                case 5: rows[0].amount = 20; break;
                case 6: rows[0].kind = MILITARY_INTENT_TRANSFER_CASH; break;
            }
            ST_CHECK(!target.core.restore(before.data(), before.size(), target.error, nullptr, nullptr, &rows) &&
                     target.error == "pkmi_goods_receipt_invalid" && target.core.encode() == unchanged,
                     "reject mismatched bridge row " + std::to_string(bad));
        }
        auto reversed = terms;
        std::reverse(reversed.begin(), reversed.end());
        ST_CHECK(target.core.restore(before.data(), before.size(), target.error, nullptr, nullptr, &reversed) &&
                 target.core.encode() == before, "matching bridge rows restore independent of order");
        ST_CHECK(core._wars.front().goods_due.size() == 2, "one outstanding identity per good");
        const auto original_hash = core.state_hash();
        for (int mode = 0; mode < 7; ++mode) {
            auto damaged = core;
            auto &w = damaged._wars.front();
            auto &due = w.goods_due.begin()->second;
            switch (mode) {
                case 0: w.account[1].pending = 1; break;
                case 1: --w.next_goods; break;
                case 2: due.good = damaged.catalog().economy_good_count; break;
                case 3: due.quantity = 0; break;
                case 4: due.payer_side = 2; break;
                case 5: due.payer_side = 0; break;
                case 6: w.next_goods = UINT32_MAX; break;
            }
            const auto bad = damaged.encode();
            ST_CHECK(damaged.state_hash() != original_hash &&
                     !target.core.restore(bad.data(), bad.size(), target.error) &&
                     target.error == "pkmi_goods_ledger_invalid" && target.core.encode() == before,
                     "invalid goods ledger rejected atomically " + std::to_string(mode));
        }
    }
    for (int bad = 0; bad < 8; ++bad) {
        auto r = second;
        switch (bad) {
            case 0: r.source_id = 1; break; // untagged lump sum
            case 1: r.source_id = (uint64_t(1) << 32) | 1; break; // installment
            case 2: r.country_handle = war.attacker_handle; break;
            case 3: r.committed_count = -1; break;
            case 4: r.committed_count = 21; break;
            case 5: r.committed_amount = 1; break;
            case 6: r.kind = MILITARY_INTENT_TRANSFER_CASH; break;
            case 7: r.ok = 0; break; // failure with nonzero payload
        }
        core.settle_treaty_transfer(r);
        ST_CHECK(core.encode() == before, "invalid terminal cannot consume a clause " + std::to_string(bad));
    }
    if (!cold) {
        core.reconcile_receipts({first, first});
    } else {
        core.reconcile_receipts({first});
        const auto bytes = core.encode();
        Sim restored;
        const std::vector<MilitaryIntent> open{terms[0]};
        if (!restored.init(terrain, 777) ||
            !restored.core.restore(bytes.data(), bytes.size(), restored.error, nullptr, nullptr, &open)) {
            report += "FAIL restore: " + restored.error + "\n"; return false;
        }
        ST_CHECK(restored.core.encode() == bytes && restored.core.state_hash() == core.state_hash(),
                 "partial goods checkpoint roundtrip");
        core = std::move(restored.core);
        core.reconcile_receipts({first});
    }
    const auto &payer = core._wars.front().account[1];
    const int64_t credited = reject_first ? 0 : 7;
    ST_CHECK(payer.pending == 1 && payer.goods == credited && payer.failed == int64_t(reject_first),
             "duplicate must leave sibling open; pending=" + std::to_string(payer.pending) +
             " goods=" + std::to_string(payer.goods) + " failed=" + std::to_string(payer.failed));
    auto conflicting = first;
    conflicting.ok = !first.ok; conflicting.committed_count = conflicting.ok ? 13 : 0;
    ++conflicting.request_sequence;
    const auto settled = core.encode();
    core.settle_treaty_transfer(conflicting);
    ST_CHECK(core.encode() == settled, "changed sequence and outcome cannot reopen a settled source");
    core.reconcile_receipts({second});
    ST_CHECK(!payer.pending && payer.goods == credited + second.committed_count &&
             payer.failed == int64_t(reject_first), "distinct sibling settles once, even for equal quantities");
    if (!cold && !equal && !reject_first) {
        // A default can reopen this very war. Repeating a good must never
        // revive an old source, even after all earlier rows have settled.
        auto &again = core._wars.front();
        again.active = 1; again.ended = -1;
        std::vector<MilitaryIntent> mixed;
        core.execute_treaty(again, {MPEACE_GOODS, 0, 0, MPEACE_LUMP_SUM, 0, 0},
                            {20, 100}, 0, core._last_day, mixed);
        ST_CHECK(mixed.size() == 2 && mixed[0].source_id != second.source_id && mixed[1].source_id == 1,
                 "new treaty never aliases an earlier source or the lump sum");
        core.settle_treaty_transfer(second);
        ST_CHECK(payer.pending == 2 && payer.goods == 18, "old treaty receipt ignored");
        auto zero = second; zero.source_id = mixed[0].source_id; zero.committed_count = 0;
        core.settle_treaty_transfer(zero);
        core.settle_treaty_transfer(zero);
        ST_CHECK(payer.pending == 1 && payer.goods == 18 && !payer.failed, "zero fill is terminal only once");
        auto cash = zero; cash.kind = mixed[1].kind; cash.source_id = mixed[1].source_id;
        cash.committed_amount = 37;
        core.settle_treaty_transfer(cash);
        ST_CHECK(!payer.pending && payer.compensation == 37, "cash remains independently payable");
    }
    return true;
}
} // namespace
} // namespace pk

int main() {
    bool passed = true;
    for (bool cold : {false, true}) for (bool rejected : {false, true}) for (bool equal : {false, true}) {
        std::string report;
        const bool ok = pk::goods_receipts(rejected, cold, equal, report);
        std::printf("cold=%d rejected=%d equal=%d\n%s", cold, rejected, equal, report.c_str());
        passed &= ok;
    }
    return passed ? 0 : 1;
}
