// Included in the reinforcement pass. The low word is outside every valid
// action slot, so an Economy custody receipt can never resolve as a unit.
bool book_transfer(MilitaryCore &core, MilitaryCorps &row, size_t src, int64_t heads,
                   int32_t target, const MilitaryWorldDigest &digest) {
    auto &lots = core._lots;
    const auto owner = lots.country_slot[src];
    MilitaryTransfer move;
    move.origin = move.cell = lots.location[src];
    if (core._next_id >= INT32_MAX || !core.find_transfer_path(owner, move.cell, target, digest, move.path)) return false;
    move.lane = (core._next_id++ << 32) | UINT32_MAX;
    move.heads = heads;
    move.unit = lots.unit_type[src];
    move.kit = lots.kit_q16[src];
    move.quality = lots.equip_quality_q8[src];
    move.equipment = lots.partial_equipment[src];
    move.condition = lots.condition_q16[src];
    MilitaryIntent intent;
    intent.kind = MILITARY_INTENT_ARMY_EMBARK;
    intent.cell = move.cell;
    intent.source_id = move.lane;
    intent.country_a = row.country;
    intent.count = heads;
    lots.count[src] -= heads;
    row.transfers.push_back(std::move(move));
    core._lane_intents.push_back(intent);
    return true;
}

void deposit_transfer(MilitaryCore &core, const MilitaryTransfer &move, int32_t owner,
                      uint8_t kind, int32_t location, int64_t heads) {
    const auto dest = core.lot_find_or_create(kind, location, owner, int16_t(move.unit), move.quality,
                                              move.kit, move.equipment);
    auto &lots = core._lots;
    const auto held = lots.count[dest];
    lots.condition_q16[dest] = int32_t((held * lots.condition_q16[dest] + heads * move.condition) / (held + heads));
    lots.count[dest] += heads;
}

void advance_transfers(MilitaryCore &core, MilitaryCorps &row, const MilitaryWorldDigest &digest) {
    if (row.transfers.empty()) return;
    const auto owner = core.country_slot_for_handle(row.country);
    for (auto &move : row.transfers) {
        if (move.phase != MilitaryTransfer::TRAVELLING) continue;
        const auto friendly = [&](int32_t cell) {
            return size_t(cell) < digest.cell_owner_slot.size() && digest.cell_owner_slot[cell] == owner &&
                (core.controller_of(cell) < 0 || core.controller_of(cell) == owner) &&
                size_t(cell) < digest.cell_population.size() && digest.cell_population[cell] > 0;
        };
        int32_t target = rendezvous(core, row);
        if (row.closing) {
            target = friendly(move.cell) ? move.cell : move.origin;
            if (!friendly(target)) {
                target = -1;
                for (int32_t cell = 0; cell < core.terrain().cell_count; ++cell)
                    if (friendly(cell)) { target = cell; break; }
                if (target < 0) continue;
            }
        }
        if (move.cell != target) {
            if ((move.path.empty() || move.path.back() != target) &&
                !core.find_transfer_path(owner, move.cell, target, digest, move.path)) continue;
            move.credit = int32_t(std::min<int64_t>(32 * MILITARY_Q16,
                int64_t(move.credit) + core.catalog().units[move.unit].speed_q16));
            size_t traversed = 0;
            while (traversed < move.path.size()) {
                const auto next = move.path[traversed];
                const auto cost = core.step_cost_q16(move.cell, next, owner, digest);
                if (cost < 0 || !core.exploration_passable_for(next, owner, digest)) {
                    move.path.clear();
                    traversed = 0;
                    break;
                }
                if (cost > move.credit) break;
                move.credit -= cost;
                move.cell = next;
                ++traversed;
            }
            move.path.erase(move.path.begin(), move.path.begin() + traversed);
            continue;
        }
        move.path.clear();
        if (row.closing) {
            MilitaryIntent intent;
            intent.kind = MILITARY_INTENT_ARMY_DISEMBARK;
            intent.country_a = row.country;
            intent.source_id = move.lane;
            intent.cell = move.cell;
            intent.count = move.heads;
            core._lane_intents.push_back(intent);
            move.phase = MilitaryTransfer::RETURNING;
            continue;
        }
        int32_t body = -1;
        if (row.armies.empty()) {
            if (!row.incoming.empty()) continue;
            body = core.create_army(owner, move.cell);
            if (body < 0) continue;
            row.armies.push_back(core.army_handle(body));
        } else if (!core.resolve_army(row.armies.front(), body) || !row.returns.empty()) continue;
        deposit_transfer(core, move, owner, MILITARY_LOT_ARMY, body, move.heads);
        core.emit_army_lane_intent(MILITARY_INTENT_ARMY_MERGE_LANES, body, move.cell, move.heads, move.lane);
        core.refresh_army_cache(body);
        row.joined_today += move.heads;
        move.heads = 0;
    }
    auto &moves = row.transfers;
    moves.erase(std::remove_if(moves.begin(), moves.end(), [](const auto &m) { return !m.heads; }), moves.end());
}
