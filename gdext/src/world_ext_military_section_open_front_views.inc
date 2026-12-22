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
}
