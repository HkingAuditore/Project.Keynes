// Render only the observer's side, matched by generation rather than recycled slot.
static Array campaign_summaries(const MilitaryCore &core, uint64_t country) {
    Array rows;
    const auto found = core._campaign_results.find(country);
    if (found == core._campaign_results.end()) return rows;
    for (const auto &result : found->second) {
        const auto &war = core.wars()[result.index];
        const auto side = result.side;
        const auto &us = war.account[side], &them = war.account[1 - side];
        const auto &aim = war.aims[side];
        Dictionary row;
        row["war_id"] = war.id;
        row["enemy_slot"] = result.enemy_slot;
        row["end_day"] = war.ended; row["days"] = war.campaign_days;
        row["losses"] = us.losses; row["joined"] = us.joined;
        row["spending"] = us.paid; row["consumed"] = us.consumed;
        row["buildings_lost"] = us.buildings_destroyed;
        row["civilians_lost"] = us.civilians_killed;
        row["enemy_buildings_destroyed"] = them.buildings_destroyed;
        row["enemy_civilians_killed"] = them.civilians_killed;
        row["loot_cash_in"] = us.loot_cash;
        row["loot_goods_in"] = us.loot_goods;
        row["gained"] = them.ceded; row["lost"] = us.ceded;
        row["cash_in"] = them.compensation; row["cash_out"] = us.compensation;
        row["goods_in"] = them.goods; row["goods_out"] = us.goods;
        row["due_in"] = them.promised; row["due_out"] = us.promised;
        const auto &schedule = result.schedule;
        if (schedule.remaining > 0) {
            row["installments_left"] = schedule.remaining;
            row["installment_paying"] = schedule.payer == country;
            row["installment_due_day"] = schedule.next_day;
            row["installment_amount"] = schedule.installment;
            row["installment_pending"] = schedule.pending_amount;
            row["installment_arrears"] = schedule.arrears;
        }
        row["pending"] = us.pending + them.pending;
        row["unconfirmed"] = us.failed || them.failed;
        row["aim"] = int32_t(aim.kind); row["aim_value"] = aim.value;
        row["achieved"] = result.achieved;
        rows.push_back(row);
    }
    return rows;
}
