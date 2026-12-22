void MilitaryCore::build_threat_fields(const MilitaryWorldDigest &digest) {
    const int32_t cells = _terrain.cell_count;
    if (cells <= 0) return;
    if (static_cast<int32_t>(_threat.size()) < cells) {
        _threat.assign(static_cast<size_t>(cells), 0);
        _guard.assign(static_cast<size_t>(cells), 0);
        _threat_stamp.assign(static_cast<size_t>(cells), 0);
    }
    _stamp += 1;
    if (_stamp == 0) {
        std::fill(_threat_stamp.begin(), _threat_stamp.end(), 0);
        _stamp = 1;
    }
    const uint32_t stamp = _stamp;
    const int32_t neighbor_total = static_cast<int32_t>(_terrain.neighbors.size());
    const int32_t *neighbors = _terrain.neighbors.data();
    const int32_t ring_weight = 39322;   // 0.6
    int32_t touched = 0;
    // threat[c] = sum of hostile strength within distance 1; guard[c] = own
    // presence. _threat_owner keeps the strongest adjacent owner so convoys can
    // decide who intercepts (sec 9.5).
    if (static_cast<int32_t>(_threat_owner.size()) < cells) {
        _threat_owner.assign(static_cast<size_t>(cells), 0);
    }
    auto &strongest = scratch().strongest;
    strongest.resize(cells);
    const size_t army_count = _armies.active.size();
    for (size_t a = 0; a < army_count; ++a) {
        if (_armies.active[a] == 0) continue;
        const int32_t cell = _armies.cell[a];
        if (cell < 0 || cell >= cells) continue;
        const int64_t strength = _armies.cached_attack_q16[a] + _armies.cached_defense_q16[a];
        if (strength <= 0) continue;
        const int32_t slot = _armies.owner_slot[a];
        if (slot < 0 || slot > 65533) continue;
        for (int32_t plane = 0; plane < INTERCEPT_PLANES; ++plane) {
            int32_t at = cell;
            int32_t weight_q16 = MILITARY_Q16;
            if (plane > 0) {
                if (cell * 6 + 5 >= neighbor_total) continue;
                at = neighbors[cell * 6 + (plane - 1)];
                if (at < 0 || at >= cells) continue;
                weight_q16 = ring_weight;
            }
            if (_threat_stamp[static_cast<size_t>(at)] != stamp) {
                _threat_stamp[static_cast<size_t>(at)] = stamp;
                _threat[static_cast<size_t>(at)] = 0;
                _guard[static_cast<size_t>(at)] = 0;
                _threat_owner[static_cast<size_t>(at)] = 0;
                strongest[at] = 0;
                ++touched;
            }
            const int64_t weighted = mul_q16(strength, weight_q16);
            const int32_t owner = controller_of_cell(*this, digest, at);
            if (owner == slot) {
                _guard[at] += weighted;
            } else if (owner >= 0 && at_war(slot, owner)) {
                _threat[at] += weighted;
                if (weighted > strongest[at]) {
                    strongest[at] = weighted;
                    _threat_owner[at] = static_cast<uint16_t>(slot + 1);
                }
            }
        }
    }
    _report.threat_field_cells = touched;
}
// Destination cell of a shipment (-1 when the destination vanished).
int32_t shipment_dest_cell(const MilitaryCore &core, const MilitaryShipment &shipment) {
    // A building group's repair inventory is addressed by the composite holder,
    // so its destination cell is decoded from it (design D2).
    if (shipment.dest_kind == MILITARY_LOT_MAINTENANCE) {
        if (shipment.dest < 0) return -1;
        const int32_t cell = shipment.dest / MILITARY_MAINT_HOLDER_STRIDE;
        return cell < core.terrain().cell_count ? cell : -1;
    }
    if (shipment.dest_kind == MILITARY_LOT_ARMY) {
        int32_t slot = -1;
        if (core.resolve_army(shipment.dest_handle, slot)) {
            return core._armies.cell[static_cast<size_t>(slot)];
        }
        return -1;
    }
    if (shipment.dest_kind == MILITARY_LOT_TRAINING) {
        for (const auto &order : core.training())
            if (order.id == shipment.dest_handle && order.country_slot == shipment.country_slot) return order.cell;
        return -1;
    }
    return shipment.dest;
}
inline bool convoy_cell_allowed(const MilitaryCore &core, const MilitaryWorldDigest &digest,
                                int32_t country_slot, int32_t cell, bool allow_neutral) {
    const int32_t ctrl = controller_of_cell(core, digest, cell);
    return ctrl == country_slot || (allow_neutral && ctrl < 0);
}
// Bounded deterministic BFS over friendly-controlled (and optionally neutral
// unowned) passable cells so convoys route around lakes, mountains, glaciers,
// and concave foreign borders.
int32_t convoy_step(const MilitaryTerrainInput &terrain, const MilitaryCore &core,
                    const MilitaryWorldDigest &digest, int32_t country_slot,
                    int32_t from, int32_t target, bool land_only, bool allow_neutral) {
    const int32_t cells = terrain.cell_count;
    const int32_t neighbor_total = static_cast<int32_t>(terrain.neighbors.size());
    if (from < 0 || from >= cells || target < 0 || target >= cells) return -1;
    if (land_only && (terrain.is_water[target] || !core.passable_for(target, country_slot, digest))) return -1;
    if (from == target) return target;
    if (from * 6 + 5 >= neighbor_total) return -1;
    // Fast direct-neighbor check first.
    for (int32_t dir = 0; dir < 6; ++dir) {
        if (terrain.neighbors[from * 6 + dir] == target) return target;
    }
    static thread_local std::vector<uint32_t> stamp;
    static thread_local std::vector<int32_t> first_hop;
    static thread_local uint32_t gen = 0;
    if (static_cast<int32_t>(stamp.size()) < cells) {
        stamp.assign(static_cast<size_t>(cells), 0);
        first_hop.assign(static_cast<size_t>(cells), -1);
    }
    if (++gen == 0) {
        std::fill(stamp.begin(), stamp.end(), 0);
        gen = 1;
    }
    constexpr int32_t kMaxConvoyBfsNodes = 192;
    int32_t queue[kMaxConvoyBfsNodes];
    int32_t q_head = 0, q_tail = 0;
    stamp[static_cast<size_t>(from)] = gen;
    first_hop[static_cast<size_t>(from)] = -1;
    // Seed immediate neighbors sorted ascending by (distance_to_target, cell_id) for determinism.
    int32_t init_nbs[6];
    int32_t init_cnt = 0;
    for (int32_t dir = 0; dir < 6; ++dir) {
        const int32_t nb = terrain.neighbors[from * 6 + dir];
        if (nb < 0 || nb >= cells) continue;
        if (!convoy_cell_allowed(core, digest, country_slot, nb, allow_neutral)) continue;
        if ((land_only && terrain.is_water[nb]) || !core.passable_for(nb, country_slot, digest)) continue;
        init_nbs[init_cnt++] = nb;
    }
    for (int32_t i = 1; i < init_cnt; ++i) {
        const int32_t key = init_nbs[i];
        const int32_t kd = core.cell_distance(key, target);
        int32_t j = i - 1;
        while (j >= 0) {
            const int32_t pd = core.cell_distance(init_nbs[j], target);
            if (pd < kd || (pd == kd && init_nbs[j] < key)) break;
            init_nbs[j + 1] = init_nbs[j];
            --j;
        }
        init_nbs[j + 1] = key;
    }
    for (int32_t i = 0; i < init_cnt && q_tail < kMaxConvoyBfsNodes; ++i) {
        const int32_t nb = init_nbs[i];
        if (stamp[static_cast<size_t>(nb)] == gen) continue;
        stamp[static_cast<size_t>(nb)] = gen;
        first_hop[static_cast<size_t>(nb)] = nb;
        queue[q_tail++] = nb;
    }
    int32_t best_fallback = init_cnt > 0 ? init_nbs[0] : -1;
    int32_t best_fallback_dist = best_fallback >= 0 ? core.cell_distance(best_fallback, target) : 0x7fffffff;
    while (q_head < q_tail) {
        const int32_t cur = queue[q_head++];
        const int32_t hop = first_hop[static_cast<size_t>(cur)];
        const int32_t dcur = core.cell_distance(cur, target);
        if (dcur < best_fallback_dist || (dcur == best_fallback_dist && hop < best_fallback)) {
            best_fallback = hop;
            best_fallback_dist = dcur;
        }
        if (cur * 6 + 5 >= neighbor_total) continue;
        for (int32_t dir = 0; dir < 6; ++dir) {
            const int32_t next = terrain.neighbors[cur * 6 + dir];
            if (next < 0 || next >= cells) continue;
            if (next == target) return hop;
            if (stamp[static_cast<size_t>(next)] == gen) continue;
            if (!convoy_cell_allowed(core, digest, country_slot, next, allow_neutral)) continue;
            if ((land_only && terrain.is_water[next]) || !core.passable_for(next, country_slot, digest)) continue;
            if (q_tail >= kMaxConvoyBfsNodes) continue;
            stamp[static_cast<size_t>(next)] = gen;
            first_hop[static_cast<size_t>(next)] = hop;
            queue[q_tail++] = next;
        }
    }
    // A completely explored, disconnected component must not bounce between
    // adjacent cells and reset the blocked-day counter indefinitely.
    return q_tail == kMaxConvoyBfsNodes ? best_fallback : -1;
}
void MilitaryCore::run_convoys(const MilitaryWorldDigest &digest,
                               std::vector<MilitaryIntent> &out) {
    (void)digest;
    (void)out;
    // The simplified weighted-route supply model delivers settled purchases
    // directly without physical convoys or interception. Drain any legacy
    // shipments loaded from older saves so goods conservation stays exact.
    if (_shipments.empty()) return;
    const auto physical_good = [](const MilitaryShipment &shipment) {
        return shipment.dest_kind == MILITARY_LOT_TRAINING ? shipment.real_good : shipment.good;
    };
    for (const MilitaryShipment &shipment : _shipments) {
        if (shipment.qty <= 0) continue;
        const int32_t slot = shipment.country_slot;
        if (shipment.dest_kind == MILITARY_LOT_ARMY) {
            int32_t army = -1;
            if (resolve_army(shipment.dest_handle, army)) {
                stock_add(MILITARY_LOT_ARMY, army, slot, shipment.good, shipment.qty);
            } else if (shipment.current_cell >= 0 && shipment.current_cell < _terrain.cell_count) {
                stock_add(MILITARY_LOT_GARRISON, shipment.current_cell, slot,
                          physical_good(shipment), shipment.qty);
            } else {
                _ledger_consumed += shipment.qty;
            }
            continue;
        }
        if (shipment.dest_kind == MILITARY_LOT_TRAINING) {
            issue_training_goods(*this, shipment.dest_handle, -1 - shipment.good, shipment.quality,
                                 shipment.qty, shipment.current_cell, slot, shipment.real_good);
            continue;
        }
        if (shipment.dest_kind == MILITARY_LOT_WAREHOUSE || shipment.dest_kind == MILITARY_LOT_HAULAGE) {
            const int32_t cell = shipment.current_cell >= 0 ? shipment.current_cell : shipment.dest;
            if (cell >= 0 && cell < _terrain.cell_count) {
                stock_add(MILITARY_LOT_GARRISON, cell, slot, physical_good(shipment), shipment.qty);
            } else {
                _ledger_consumed += shipment.qty;
            }
            continue;
        }
        stock_add(shipment.dest_kind, shipment.dest, slot, shipment.good, shipment.qty);
    }
    _shipments.clear();
}
