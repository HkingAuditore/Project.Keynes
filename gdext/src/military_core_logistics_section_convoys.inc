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
    const int32_t cells = _terrain.cell_count;
    if (cells <= 0) return;
    if (static_cast<int32_t>(_cell_controller.size()) < cells) {
        _cell_controller.resize(static_cast<size_t>(cells), -1);
    }
    if (static_cast<int32_t>(_threat.size()) < cells) return;   // threat field not built
    Scratch &s = scratch();
    // Scratch storage survives worlds on the same worker. The rate cap does not.
    s.event_seen.assign(static_cast<size_t>(std::max(0, digest.country_capacity)), 0);
    int32_t intercepted_events = 0;
    // Training routes by category, but every transfer into stock uses the paid SKU.
    const auto physical_good = [](const MilitaryShipment &shipment) {
        return shipment.dest_kind == MILITARY_LOT_TRAINING ? shipment.real_good : shipment.good;
    };
    const auto unload = [&](const MilitaryShipment &shipment) {
        // No fictitious treasury refund. Goods remain physically at the last
        // reached cell under the original country until they can be used again.
        stock_add(MILITARY_LOT_GARRISON, shipment.current_cell, shipment.country_slot,
                  physical_good(shipment), shipment.qty);
    };
    const auto deliver = [&](const MilitaryShipment &shipment) {
        const int32_t slot = shipment.country_slot;
        if (shipment.dest_kind == MILITARY_LOT_ARMY) {
            int32_t army = -1;
            if (resolve_army(shipment.dest_handle, army)) {
                stock_add(MILITARY_LOT_ARMY, army, slot, shipment.good, shipment.qty);
                if (shipment.freight > 0) {
                    for (int cls = 0; cls < STOCK_CLASS_EQUIPMENT; ++cls) {
                        if (class_index_of_good(_catalog, cls, shipment.good) < 0) continue;
                        _report.deliveries.push_back({shipment.id, shipment.dest_handle, slot, shipment.good,
                            cls, shipment.departure_day, shipment.qty});
                        break;
                    }
                }
                return true;
            }
            unload(shipment);
            return false;
        }
        if (shipment.dest_kind == MILITARY_LOT_TRAINING)
            issue_training_goods(*this, shipment.dest_handle, -1 - shipment.good, shipment.quality, shipment.qty,
                                 shipment.current_cell, slot, shipment.real_good);
        else stock_add(shipment.dest_kind, shipment.dest, slot, shipment.good, shipment.qty);
        return true;
    };
    size_t write = 0;
    for (size_t i = 0; i < _shipments.size(); ++i) {
        MilitaryShipment shipment = _shipments[i];
        const int32_t slot = shipment.country_slot;
        const int32_t dest_cell = shipment_dest_cell(*this, shipment);
        if (dest_cell < 0) {
            unload(shipment);
            continue;
        }
        const bool land_only = shipment.freight > 0 || shipment.dest_kind >= MILITARY_LOT_WAREHOUSE;
        const bool allow_neutral = shipment.dest_kind == MILITARY_LOT_ARMY;
        if (shipment.current_cell == dest_cell && (!land_only || !_terrain.is_water[dest_cell]) &&
            convoy_cell_allowed(*this, digest, slot, dest_cell, allow_neutral)) {
            if (digest.day >= shipment.eta_day) deliver(shipment);
            else _shipments[write++] = shipment;
            continue;
        }
        ++_report.convoys_due;
        const int32_t next = convoy_step(_terrain, *this, digest, slot, shipment.current_cell,
                                         dest_cell, land_only, allow_neutral);
        bool blocked = next < 0;
        if (!blocked) {
            if (!convoy_cell_allowed(*this, digest, slot, dest_cell, allow_neutral)) {
                blocked = true;   // destination lost: wait for reconnection
            } else if (next != dest_cell && !convoy_cell_allowed(*this, digest, slot, next, allow_neutral)) {
                blocked = true;
            }
        }
        if (blocked) {
            shipment.blocked_days += 1;
            if (shipment.blocked_days >= BLOCKED_RETURN_DAYS) {
                unload(shipment);
                continue;
            }
            _shipments[write++] = shipment;
            continue;
        }
        shipment.blocked_days = 0;
        shipment.current_cell = next;
        shipment.progress_q16 += MILITARY_Q16;
        ++_report.convoy_hops;
        // Interception on the traversed cell (sec 9.5).
        const int64_t threat = _threat_stamp[next] == _stamp ? _threat[next] : 0;
        if (threat > 0) {
            const int64_t guard = _guard[static_cast<size_t>(next)];
            const int64_t value_units = std::max<int64_t>(1, shipment.value / MILITARY_MONEY_SCALE);
            // B2: convoy escort scales `ESCORT_BASE_Q16` by the country stat
            // (q16, 1.0 base, military_core.h) before the value conversion. The
            // divisor is the same q16 constant, so a 65536 stat leaves the
            // legacy escort value bit-equal (13107 stays 13107).
            const int64_t escort_q16 = mul_div(
                static_cast<int64_t>(ESCORT_BASE_Q16),
                static_cast<int64_t>(stat_q16(digest, slot, MSTAT_CONVOY_ESCORT)),
                (int64_t)MILITARY_Q16);
            const int64_t escort = (escort_q16 * value_units) >> 16;
            const int64_t denominator = threat + guard + escort;
            int64_t risk_q16 = denominator > 0 ? (threat * INTERCEPT_CAP_Q16) / denominator : 0;
            if (risk_q16 > INTERCEPT_CAP_Q16) risk_q16 = INTERCEPT_CAP_Q16;
            const uint64_t roll = rng(_seed, shipment.id, digest.day) & 0xffffu;
            if (static_cast<int64_t>(roll) < risk_q16) {
                const uint16_t owner_plus = _threat_owner[static_cast<size_t>(next)];
                const int32_t interceptor = owner_plus > 0 ? static_cast<int32_t>(owner_plus) - 1
                                                           : -1;
                if (interceptor >= 0) {
                    // Nearest interceptor army takes custody of the goods.
                    int32_t best_army = -1;
                    int32_t best_distance = 0x7fffffff;
                    for (size_t a = 0; a < _armies.active.size(); ++a) {
                        if (_armies.active[a] == 0) continue;
                        if (_armies.owner_slot[a] != interceptor) continue;
                        const int32_t distance = cell_distance(next, _armies.cell[a]);
                        if (distance < best_distance) {
                            best_distance = distance;
                            best_army = static_cast<int32_t>(a);
                        }
                    }
                    if (best_army >= 0) {
                        stock_add(MILITARY_LOT_ARMY, best_army, interceptor, physical_good(shipment),
                                  shipment.qty);
                        _ledger_intercepted_in += shipment.qty;   // A3: only when custody is taken
                    }
                    _ledger_intercepted_out += shipment.qty;
                    bool emit = intercepted_events < EVENT_CAP_CONVOY;
                    if (static_cast<size_t>(interceptor) < s.event_seen.size()) {
                        if (s.event_seen[interceptor]) emit = false;
                        s.event_seen[interceptor] = 1;
                    }
                    if (emit && best_army >= 0) {
                        MilitaryEvent event;
                        event.day = digest.day;
                        event.type = MILITARY_EVENT_CONVOY_INTERCEPTED;
                        event.war_id = war_between(interceptor, slot);
                        event.payload_schema = 24;
                        event.cell = next;
                        event.i0 = static_cast<uint64_t>(interceptor);
                        event.i1 = static_cast<uint64_t>(slot);
                        event.i2 = shipment.id;
                        event.value = shipment.value;
                        push_event(event);
                        ++intercepted_events;
                    } else {
                        ++_report.event_coalesced;
                    }
                }
                continue;   // goods left our custody
            }
        }
        if (shipment.current_cell == dest_cell && digest.day >= shipment.eta_day) {
            deliver(shipment);
            continue;
        }
        _shipments[write++] = shipment;
    }
    _shipments.resize(write);
    (void)out;
}
