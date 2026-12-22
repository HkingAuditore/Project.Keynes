static const char *military_sight_code(uint8_t known) {
    static constexpr const char *codes[] = {"none", "partial", "full"};
    return codes[known];
}
static const char *military_verdict_code(uint8_t verdict) {
    static constexpr const char *codes[] = {"unknown", "weak", "behind", "even", "ahead", "strong"};
    return codes[verdict];
}
// Border stretches an idle corps could march to. Observer only.
static void publish_open_front_options(const MilitaryCore &core, int32_t slot, Dictionary &out) {
    Array options;
    if (slot == core._exploration_observer_slot) for (const auto &quote : core._open_front_quotes) {
        Dictionary row;
        row["segment_id"] = quote.segment.id();
        row["war_id"] = quote.segment.war;
        row["coastal"] = quote.segment.coastal;
        PackedInt32Array cells;
        for (auto cell : quote.segment.cells) cells.push_back(cell);
        row["cells"] = cells;
        row["enemy_heads_min"] = quote.enemy_heads_min;
        row["enemy_known"] = military_sight_code(quote.enemy_known);
        Array offers;
        for (const auto &offer : quote.corps) {
            Dictionary entry;
            entry["corps_id"] = int64_t(offer.corps);
            entry["status"] = String(offer.status);
            entry["days"] = offer.days;
            entry["landing"] = offer.landing;
            entry["loss_bp"] = offer.loss_bp;
            entry["supply_bp"] = offer.supply_bp;
            offers.push_back(entry);
        }
        row["corps"] = offers;
        options.push_back(row);
    }
    out["open_front_options"] = options;
    Dictionary neighbors;
    if (slot == core._exploration_observer_slot) for (const auto &view : core._neighbor_outlooks) {
        Dictionary row;
        row["enemy_heads_min"] = view.enemy_heads_min;
        row["enemy_known"] = military_sight_code(view.enemy_known);
        row["verdict"] = military_verdict_code(view.verdict);
        neighbors[view.slot] = row;
    }
    out["neighbor_outlooks"] = neighbors;
}
