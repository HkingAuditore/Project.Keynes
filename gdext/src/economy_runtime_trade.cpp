#include "economy_trade_profile.h"
#include "economy_trade_local_routes.h"
#include "economy_runtime_trade_includes.inc"
#include "terrain_movement_cost.h"
#include <map>

namespace pk {


void NativeEconomyRuntime::rebuild_country_trade_indices() {
    _country_good_trade_index.clear();
    _country_partner_trade_index.clear();
    _tariff_history_index.clear();
    _country_good_display_rows.assign(
        static_cast<size_t>(std::max(0, _epoch_country_count)), {});
    _country_partner_display_rows.assign(
        static_cast<size_t>(std::max(0, _epoch_country_count)), {});
    _country_good_display_dirty.assign(
        static_cast<size_t>(std::max(0, _epoch_country_count)), 0);
    _country_partner_display_dirty.assign(
        static_cast<size_t>(std::max(0, _epoch_country_count)), 0);
    _country_good_trade_index.reserve(_country_good_trade.countries.size());
    _country_partner_trade_index.reserve(
        _country_partner_trade.countries.size());
    _tariff_history_index.reserve(_tariff_history.countries.size());
    const auto key_for = [](int32_t first, int32_t second) {
        return (static_cast<uint64_t>(static_cast<uint32_t>(first)) << 32) |
            static_cast<uint32_t>(second);
    };
    for (int32_t i = 0; i < static_cast<int32_t>(
            _country_good_trade.countries.size()); ++i) {
        const int32_t country = _country_good_trade.countries[i];
        _country_good_trade_index.emplace(
            key_for(country, _country_good_trade.goods[i]), i);
        if (country >= 0 && country < _epoch_country_count)
            _country_good_display_rows[static_cast<size_t>(country)].push_back(i);
    }
    for (int32_t country = 0; country < _epoch_country_count; ++country) {
        auto &rows = _country_good_display_rows[static_cast<size_t>(country)];
        std::sort(rows.begin(), rows.end(), [&](int32_t a, int32_t b) {
            if (_country_good_trade.goods[a] != _country_good_trade.goods[b])
                return _country_good_trade.goods[a] < _country_good_trade.goods[b];
            return a < b;
        });
    }
    for (int32_t i = 0; i < static_cast<int32_t>(
            _country_partner_trade.countries.size()); ++i) {
        const int32_t country = _country_partner_trade.countries[i];
        _country_partner_trade_index.emplace(
            key_for(country, _country_partner_trade.partners[i]), i);
        if (country >= 0 && country < _epoch_country_count)
            _country_partner_display_rows[static_cast<size_t>(country)].push_back(i);
    }
    for (int32_t country = 0; country < _epoch_country_count; ++country) {
        auto &rows = _country_partner_display_rows[static_cast<size_t>(country)];
        std::sort(rows.begin(), rows.end(), [&](int32_t a, int32_t b) {
            if (_country_partner_trade.partners[a] !=
                    _country_partner_trade.partners[b])
                return _country_partner_trade.partners[a] <
                    _country_partner_trade.partners[b];
            return a < b;
        });
    }
    for (int32_t i = 0; i < static_cast<int32_t>(
            _tariff_history.countries.size()); ++i) {
        _tariff_history_index.emplace(key_for(_tariff_history.countries[i],
            _tariff_history.kinds[i]), i);
    }
}

void NativeEconomyRuntime::sort_dirty_country_trade_display_indices() {
    const int32_t countries = std::min<int32_t>(_epoch_country_count,
        static_cast<int32_t>(_country_good_display_rows.size()));
    for (int32_t country = 0; country < countries; ++country) {
        if (country >= static_cast<int32_t>(_country_good_display_dirty.size()) ||
            _country_good_display_dirty[static_cast<size_t>(country)] == 0)
            continue;
        auto &rows = _country_good_display_rows[static_cast<size_t>(country)];
        std::sort(rows.begin(), rows.end(), [&](int32_t a, int32_t b) {
            if (_country_good_trade.goods[a] != _country_good_trade.goods[b])
                return _country_good_trade.goods[a] < _country_good_trade.goods[b];
            return a < b;
        });
        _country_good_display_dirty[static_cast<size_t>(country)] = 0;
    }
    const int32_t partner_countries = std::min<int32_t>(_epoch_country_count,
        static_cast<int32_t>(_country_partner_display_rows.size()));
    for (int32_t country = 0; country < partner_countries; ++country) {
        if (country >= static_cast<int32_t>(_country_partner_display_dirty.size()) ||
            _country_partner_display_dirty[static_cast<size_t>(country)] == 0)
            continue;
        auto &rows = _country_partner_display_rows[static_cast<size_t>(country)];
        std::sort(rows.begin(), rows.end(), [&](int32_t a, int32_t b) {
            if (_country_partner_trade.partners[a] !=
                    _country_partner_trade.partners[b])
                return _country_partner_trade.partners[a] <
                    _country_partner_trade.partners[b];
            return a < b;
        });
        _country_partner_display_dirty[static_cast<size_t>(country)] = 0;
    }
}

bool NativeEconomyRuntime::capture_trade_topology(
        const int32_t *neighbor_indices, const uint8_t *terrain,
        const uint8_t *canal_edge_mask, const float *canal_water,
        const uint8_t *trade_passable_lut, const int32_t *trade_move_cost_lut,
        int32_t count, uint64_t generation, std::string &error,
        const uint8_t *landform, const uint8_t *has_river,
        const uint8_t *vegetation, const uint8_t *cover) {
    if (!_configured || count != _cell_count.get() || neighbor_indices == nullptr ||
        terrain == nullptr || canal_edge_mask == nullptr || canal_water == nullptr ||
        trade_passable_lut == nullptr ||
        trade_move_cost_lut == nullptr) {
        error = "trade_topology_snapshot_invalid";
        return false;
    }
    const bool multi_layer = landform != nullptr &&
        (vegetation != nullptr || cover != nullptr);
    const int32_t cost_scale = multi_layer ? kTerrainCostScale : 1;
    uint64_t hash = 1469598103934665603ULL;
    auto mix_u32 = [&](uint32_t value) {
        for (int32_t b = 0; b < 4; ++b) {
            hash ^= static_cast<uint8_t>((value >> (b * 8)) & 0xffU);
            hash *= 1099511628211ULL;
        }
    };
    mix_u32(static_cast<uint32_t>(cost_scale));
    std::vector<int32_t> neighbors(static_cast<size_t>(count) * 6, -1);
    std::vector<uint8_t> passable(static_cast<size_t>(count), 0);
    std::vector<int32_t> enter_cost(static_cast<size_t>(count), 0);
    std::vector<int32_t> edge_cost(static_cast<size_t>(count) * 6, 0);
    std::vector<uint8_t> canal_mask(static_cast<size_t>(count), 0);
    std::vector<float> canal_water_snapshot(static_cast<size_t>(count), 0.0f);
    std::vector<uint8_t> water_class;
    std::vector<uint8_t> river;
    fill_trade_water_columns(terrain, landform, has_river, count, water_class, river);
    for (int32_t cell = 0; cell < count; ++cell) {
        const uint8_t terrain_id = terrain[cell];
        const bool navigable_water = water_class[static_cast<size_t>(cell)] != WATER_CLASS_NONE;
        passable[cell] = (!navigable_water && trade_passable_lut[terrain_id] != 0) ? 1 : 0;
        if (passable[cell] != 0) {
            if (multi_layer) {
                const uint8_t lf = landform[cell];
                const uint8_t veg = vegetation != nullptr ? vegetation[cell] : 0;
                const uint8_t cv = cover != nullptr ? cover[cell] : 0;
                enter_cost[cell] = terrain_land_enter_cost(lf, veg, cv);
            } else {
                enter_cost[cell] = trade_move_cost_lut[terrain_id];
            }
        } else {
            enter_cost[cell] = 0;
        }
        if (passable[cell] != 0 && enter_cost[cell] <= 0) {
            error = "trade_passable_cell_has_nonpositive_cost";
            return false;
        }
        mix_u32(passable[cell]);
        mix_u32(static_cast<uint32_t>(enter_cost[cell]));
        mix_u32(water_class[static_cast<size_t>(cell)]);
        mix_u32(river[static_cast<size_t>(cell)]);
        canal_mask[cell] = canal_edge_mask[cell] & 0x3fU;
        canal_water_snapshot[cell] = std::max(0.0f, canal_water[cell]);
        mix_u32(canal_mask[cell]);
        for (int32_t direction = 0; direction < 6; ++direction) {
            const int32_t neighbor = neighbor_indices[cell * 6 + direction];
            const int32_t valid = neighbor >= 0 && neighbor < count && neighbor != cell
                ? neighbor : -1;
            neighbors[static_cast<size_t>(cell) * 6 + direction] = valid;
            mix_u32(static_cast<uint32_t>(valid));
        }
    }
    const int32_t min_corridor = multi_layer ? kTerrainMinCorridorStepCost : 1;
    for (int32_t cell = 0; cell < count; ++cell) {
        for (int32_t direction = 0; direction < 6; ++direction) {
            const int32_t neighbor = neighbors[static_cast<size_t>(cell) * 6 + direction];
            if (neighbor < 0 || passable[cell] == 0 || passable[neighbor] == 0) continue;
            int32_t step = enter_cost[neighbor];
            if (multi_layer &&
                river[static_cast<size_t>(neighbor)] != 0 &&
                river[static_cast<size_t>(cell)] == 0) {
                step += kTerrainRiverCrossingCost;
            }
            const bool canal = (canal_mask[cell] & (1U << direction)) != 0 &&
                (canal_mask[neighbor] & (1U << ((direction + 3) % 6))) != 0;
            edge_cost[static_cast<size_t>(cell) * 6 + direction] = canal
                ? std::max(min_corridor, step / 2) : step;
            mix_u32(static_cast<uint32_t>(edge_cost[static_cast<size_t>(cell) * 6 + direction]));
        }
    }
    const uint64_t normalized_hash = (hash & 0x7fffffffffffffffULL) | 1ULL;
    // The normalized content hash is authoritative. Callers may refresh their
    // own generation for unrelated map state; identical trade topology must
    // not throw away an incremental plan. A real content change always advances
    // our internal generation even when the caller reuses a stale token.
    if (_trade_topology.ready && _trade_topology.topology_hash == normalized_hash) return true;
    const bool resumes_saved_plan = !_trade_topology.ready &&
        _trade_topology.topology_hash == normalized_hash;
    if (_trade_topology.ready) {
        ++_trade_topology_content_change_count;
        ++_trade_plan_reset_count;
        _trade_last_plan_reset_reason = "normalized_topology_changed";
    } else {
        _trade_last_plan_reset_reason = "initial_topology_capture";
    }
    const uint64_t resolved_generation = resumes_saved_plan
        ? _trade_topology.topology_generation
        : std::max<uint64_t>(_trade_topology.topology_generation + 1, generation);
    if (!resumes_saved_plan) reset_trade_search(_trade_plan, _trade_topology, market_store(),
        neighbors, edge_cost, passable, water_class, river, cost_scale,
        decode_route_cache_cost, ROUTE_CACHE_COST_MASK);
    _trade_topology.neighbors.swap(neighbors);
    _trade_topology.passable.swap(passable);
    _trade_topology.enter_cost.swap(enter_cost);
    _trade_topology.edge_cost.swap(edge_cost);
    _trade_topology.canal_edge_mask.swap(canal_mask);
    _trade_topology.canal_water.swap(canal_water_snapshot);
    _trade_topology.water_class.swap(water_class);
    _trade_topology.has_river.swap(river);
    _trade_topology.component.assign(static_cast<size_t>(count), -1);
    _trade_topology.topology_hash = normalized_hash;
    _trade_topology.topology_generation = resolved_generation;
    _trade_topology.component_country_hash = 0;
    _trade_topology.cost_scale = cost_scale;
    _trade_topology.ready = true;
    build_water_transport_graphs();
    return true;
}

bool NativeEconomyRuntime::capture_trade_visibility(
        const uint8_t *visible, int32_t count, const uint8_t *explored,
        int32_t explored_count, bool fog_solved, bool from_map,
        std::string &error) {
    _trade_visibility_manual = !from_map;
    _epoch_player_country_slot = _country_runtime != nullptr
        ? country_reads().starting_country_slot() : -1;
    if (!fog_solved) {
        _epoch_trade_vision_gated = false;
        _epoch_cell_visible.clear();
        _epoch_cell_explored.clear();
        _epoch_country_discovered.clear();
        return true;
    }
    if (!_configured || visible == nullptr || explored == nullptr ||
        count != _cell_count.get() || explored_count != _cell_count.get()) {
        error = "trade_visibility_snapshot_invalid";
        return false;
    }
    _epoch_cell_visible.assign(visible, visible + count);
    _epoch_cell_explored.assign(explored, explored + count);
    const int32_t c_count = std::max(0, _epoch_country_count);
    _epoch_country_discovered.assign(static_cast<size_t>(c_count), 0);
    if (_epoch_cell_country.size() == static_cast<size_t>(_cell_count.get())) {
        for (int32_t cell = 0; cell < _cell_count.get(); ++cell) {
            if (explored[cell] == 0) continue;
            const int32_t country = _epoch_cell_country[static_cast<size_t>(cell)];
            if (country >= 0 && country < c_count) {
                _epoch_country_discovered[static_cast<size_t>(country)] = 1;
            }
        }
    }

    // Grow monotonic symmetric country-to-country contact matrix if country count grew.
    if (c_count > 0) {
        if (_country_trade_contact_stride != c_count ||
            _country_trade_contact.size() !=
                static_cast<size_t>(c_count) * static_cast<size_t>(c_count)) {
            std::vector<uint8_t> grown(
                static_cast<size_t>(c_count) * static_cast<size_t>(c_count), 0);
            const int32_t copy_n = std::min(_country_trade_contact_stride, c_count);
            for (int32_t r = 0; r < copy_n; ++r) {
                for (int32_t k = 0; k < copy_n; ++k) {
                    grown[static_cast<size_t>(r) * static_cast<size_t>(c_count) +
                          static_cast<size_t>(k)] =
                        _country_trade_contact[static_cast<size_t>(r) *
                            static_cast<size_t>(_country_trade_contact_stride) +
                            static_cast<size_t>(k)];
                }
            }
            for (int32_t c = 0; c < c_count; ++c) {
                grown[static_cast<size_t>(c) * static_cast<size_t>(c_count) +
                      static_cast<size_t>(c)] = 1;
            }
            _country_trade_contact = std::move(grown);
            _country_trade_contact_stride = c_count;
        }
        auto mark_contact = [&](int32_t a, int32_t b) {
            if (a < 0 || b < 0 || a >= c_count || b >= c_count) return;
            _country_trade_contact[static_cast<size_t>(a) * static_cast<size_t>(c_count) +
                                   static_cast<size_t>(b)] = 1;
            _country_trade_contact[static_cast<size_t>(b) * static_cast<size_t>(c_count) +
                                   static_cast<size_t>(a)] = 1;
        };
        // Mirror player fog-of-war discoveries into the symmetric contact matrix.
        if (_epoch_player_country_slot >= 0 && _epoch_player_country_slot < c_count) {
            for (int32_t c = 0; c < c_count; ++c) {
                if (_epoch_country_discovered[static_cast<size_t>(c)] != 0) {
                    mark_contact(_epoch_player_country_slot, c);
                }
            }
        }
        // Bounded hex-graph BFS from each country's territory to establish symmetric
        // AI<->AI contact once territories come within era-scaled sensing radius.
        if (_trade_topology.ready &&
            _trade_topology.neighbors.size() == static_cast<size_t>(_cell_count.get()) * 6U &&
            _epoch_cell_country.size() == static_cast<size_t>(_cell_count.get())) {
            std::vector<std::vector<int32_t>> country_cells(static_cast<size_t>(c_count));
            for (int32_t cell = 0; cell < _cell_count.get(); ++cell) {
                const int32_t owner = _epoch_cell_country[static_cast<size_t>(cell)];
                if (owner >= 0 && owner < c_count) {
                    country_cells[static_cast<size_t>(owner)].push_back(cell);
                }
            }
            const int32_t tech_words = std::max(0, _epoch_country_technology_words);
            std::vector<int32_t> visit_stamp(static_cast<size_t>(_cell_count.get()), 0);
            int32_t stamp = 0;
            std::vector<int32_t> frontier;
            std::vector<int32_t> next_frontier;
            for (int32_t c = 0; c < c_count; ++c) {
                if (c == _epoch_player_country_slot || country_cells[static_cast<size_t>(c)].empty()) {
                    continue;
                }
                int32_t tech_done = 0;
                if (tech_words > 0 &&
                    static_cast<size_t>(c + 1) * static_cast<size_t>(tech_words) <=
                        _epoch_country_technologies.size()) {
                    const size_t base = static_cast<size_t>(c) * static_cast<size_t>(tech_words);
                    for (int32_t w = 0; w < tech_words; ++w) {
                        uint64_t bits = _epoch_country_technologies[base + static_cast<size_t>(w)];
                        while (bits != 0) {
                            bits &= (bits - 1);
                            ++tech_done;
                        }
                    }
                }
                const int32_t radius = tech_done <= 2 ? 3
                    : (tech_done <= 10 ? 5 : (tech_done <= 25 ? 8 : 14));
                ++stamp;
                frontier.clear();
                for (int32_t cell : country_cells[static_cast<size_t>(c)]) {
                    visit_stamp[static_cast<size_t>(cell)] = stamp;
                    frontier.push_back(cell);
                }
                for (int32_t step = 0; step < radius && !frontier.empty(); ++step) {
                    next_frontier.clear();
                    for (int32_t cur : frontier) {
                        const size_t nb_base = static_cast<size_t>(cur) * 6U;
                        for (int32_t d = 0; d < 6; ++d) {
                            const int32_t nb = _trade_topology.neighbors[nb_base + static_cast<size_t>(d)];
                            if (nb < 0 || nb >= _cell_count.get() ||
                                visit_stamp[static_cast<size_t>(nb)] == stamp) {
                                continue;
                            }
                            visit_stamp[static_cast<size_t>(nb)] = stamp;
                            const int32_t owner = _epoch_cell_country[static_cast<size_t>(nb)];
                            if (owner >= 0 && owner != c && owner != _epoch_player_country_slot) {
                                mark_contact(c, owner);
                            }
                            next_frontier.push_back(nb);
                        }
                    }
                    frontier.swap(next_frontier);
                }
            }
        }
    }
    _epoch_trade_vision_gated = true;
    return true;
}

bool NativeEconomyRuntime::trade_vision_allows_pair(
        int32_t source, int32_t destination) const {
    if (source < 0 || destination < 0 || source >= _cell_count.get() ||
        destination >= _cell_count.get()) return false;
    // Bilateral trade embargo blocks cross-border trade regardless of fog state.
    if (_epoch_cell_country.size() == static_cast<size_t>(_cell_count.get())) {
        const int32_t src_c = _epoch_cell_country[static_cast<size_t>(source)];
        const int32_t dst_c = _epoch_cell_country[static_cast<size_t>(destination)];
        if (src_c >= 0 && dst_c >= 0 && src_c != dst_c &&
            _epoch_diplomacy_trade_policy.is_embargoed(src_c, dst_c)) {
            return false;
        }
    }
    // 未解算 = 全知。解算后：
    // - 玩家开局国参与的订单要求对端国家已进入玩家探索视野；
    // - AI↔AI 跨国订单要求两国已在 `_country_trade_contact` 中互相发现/接触。
    if (!_epoch_trade_vision_gated) return true;
    if (_epoch_cell_visible.size() != static_cast<size_t>(_cell_count.get())) return true;
    const int32_t player = _epoch_player_country_slot;
    if (player < 0) return true;
    if (_epoch_cell_country.size() != static_cast<size_t>(_cell_count.get())) return true;
    const int32_t source_country = _epoch_cell_country[static_cast<size_t>(source)];
    const int32_t destination_country =
        _epoch_cell_country[static_cast<size_t>(destination)];
    if (source_country != player && destination_country != player) {
        if (source_country < 0 || destination_country < 0 ||
            source_country == destination_country) {
            return true;
        }
        if (_country_trade_contact_stride == _epoch_country_count &&
            source_country < _country_trade_contact_stride &&
            destination_country < _country_trade_contact_stride) {
            return _country_trade_contact[static_cast<size_t>(source_country) *
                    static_cast<size_t>(_country_trade_contact_stride) +
                    static_cast<size_t>(destination_country)] != 0;
        }
        return true;
    }
    const int32_t foreign_country =
        source_country == player ? destination_country : source_country;
    if (foreign_country >= 0 && foreign_country != player) {
        return foreign_country < static_cast<int32_t>(_epoch_country_discovered.size()) &&
            _epoch_country_discovered[static_cast<size_t>(foreign_country)] != 0;
    }
    return _epoch_cell_visible[static_cast<size_t>(source)] != 0 &&
        _epoch_cell_visible[static_cast<size_t>(destination)] != 0;
}

bool NativeEconomyRuntime::refresh_canal_topology(
        const uint8_t *canal_edge_mask, const float *canal_water,
        int32_t count, std::string &error) {
    if (!_trade_topology.ready || count != _cell_count.get() ||
        canal_edge_mask == nullptr || canal_water == nullptr ||
        _trade_topology.neighbors.size() != static_cast<size_t>(count) * 6) {
        error = "canal_topology_snapshot_invalid";
        return false;
    }
    uint64_t hash = 1469598103934665603ULL;
    auto mix_u32 = [&](uint32_t value) {
        for (int b = 0; b < 4; ++b) {
            hash ^= static_cast<uint8_t>((value >> (b * 8)) & 0xffU);
            hash *= 1099511628211ULL;
        }
    };
    const int32_t cost_scale = trade_cost_scale();
    const bool multi_layer = cost_scale > 1;
    const int32_t min_corridor = multi_layer ? kTerrainMinCorridorStepCost : 1;
    mix_u32(static_cast<uint32_t>(cost_scale));
    std::vector<uint8_t> mask(static_cast<size_t>(count));
    std::vector<float> water(static_cast<size_t>(count));
    std::vector<int32_t> costs(static_cast<size_t>(count) * 6, 0);
    for (int32_t cell = 0; cell < count; ++cell) {
        mask[cell] = canal_edge_mask[cell] & 0x3fU;
        water[cell] = std::max(0.0f, canal_water[cell]);
        mix_u32(_trade_topology.passable[cell]);
        mix_u32(static_cast<uint32_t>(_trade_topology.enter_cost[cell]));
        mix_u32(_trade_topology.water_class.size() == static_cast<size_t>(count)
            ? _trade_topology.water_class[static_cast<size_t>(cell)] : 0);
        mix_u32(_trade_topology.has_river.size() == static_cast<size_t>(count)
            ? _trade_topology.has_river[static_cast<size_t>(cell)] : 0);
        mix_u32(mask[cell]);
        for (int direction = 0; direction < 6; ++direction) {
            const int32_t neighbor = _trade_topology.neighbors[cell * 6 + direction];
            mix_u32(static_cast<uint32_t>(neighbor));
        }
    }
    for (int32_t cell = 0; cell < count; ++cell) {
        for (int direction = 0; direction < 6; ++direction) {
            const int32_t neighbor = _trade_topology.neighbors[cell * 6 + direction];
            if (neighbor < 0 || _trade_topology.passable[cell] == 0 ||
                _trade_topology.passable[neighbor] == 0) continue;
            int32_t step = _trade_topology.enter_cost[neighbor];
            if (multi_layer &&
                _trade_topology.has_river.size() == static_cast<size_t>(count) &&
                _trade_topology.has_river[static_cast<size_t>(neighbor)] != 0 &&
                _trade_topology.has_river[static_cast<size_t>(cell)] == 0) {
                step += kTerrainRiverCrossingCost;
            }
            const bool canal = (mask[cell] & (1U << direction)) != 0 &&
                (mask[neighbor] & (1U << ((direction + 3) % 6))) != 0;
            costs[cell * 6 + direction] = canal
                ? std::max(min_corridor, step / 2)
                : step;
            mix_u32(static_cast<uint32_t>(costs[cell * 6 + direction]));
        }
    }
    const uint64_t normalized = (hash & 0x7fffffffffffffffULL) | 1ULL;
    if (normalized == _trade_topology.topology_hash) {
        _trade_topology.canal_water.swap(water);
        return true;
    }
    reset_trade_search(_trade_plan, _trade_topology, market_store(), _trade_topology.neighbors,
        costs, _trade_topology.passable, _trade_topology.water_class, _trade_topology.has_river,
        cost_scale, decode_route_cache_cost, ROUTE_CACHE_COST_MASK);
    _trade_topology.canal_edge_mask.swap(mask);
    _trade_topology.canal_water.swap(water);
    _trade_topology.edge_cost.swap(costs);
    _trade_topology.topology_hash = normalized;
    ++_trade_topology.topology_generation;
    if (_trade_topology.component_layers.size() ==
            static_cast<size_t>(WATER_LAYER_COUNT) * static_cast<size_t>(count)) {
        _trade_topology.component.assign(
            _trade_topology.component_layers.begin(),
            _trade_topology.component_layers.begin() + count);
        _trade_topology.component_country_hash = normalized;
    } else {
        _trade_topology.component_country_hash = 0;
        _trade_topology.component.assign(static_cast<size_t>(count), -1);
    }
    ++_trade_topology_content_change_count;
    ++_trade_plan_reset_count;
    _trade_last_plan_reset_reason = "canal_topology_changed";
    return true;
}

int32_t NativeEconomyRuntime::trade_edge_cost(
        int32_t from_cell, int32_t to_cell) const {
    if (from_cell < 0 || from_cell >= _cell_count.get() || to_cell < 0 ||
        to_cell >= _cell_count.get()) return 0;
    for (int direction = 0; direction < 6; ++direction) {
        if (_trade_topology.neighbors[from_cell * 6 + direction] == to_cell) {
            if (_trade_topology.edge_cost.size() ==
                    static_cast<size_t>(_cell_count.get()) * 6)
                return std::max(1, _trade_topology.edge_cost[
                    from_cell * 6 + direction]);
            return std::max(1, _trade_topology.enter_cost[to_cell]);
        }
    }
    return 0;
}


#include "economy_runtime_trade_pricing.inc"

// Without a first shipment there is no export EMA. Freeze a single cycle of
// outstanding domestic demand, shared by the connected surplus mines. This is
// a procurement target only. Routing, cash, freight and profit still gate trade.
void NativeEconomyRuntime::freeze_bullion_export_targets() {
    _epoch_bullion_export_target.clear();
    const int32_t markets = market_store().market_count.get();
    if (_trade_runtime_mode.get() != 2 || !_trade_topology.ready || markets < 2 ||
        _startup_monetary_good_indices.empty()) return;
    // The catalog accepts gold as the sole monetary good.
    const int32_t good = _startup_monetary_good_indices.front();
    struct Pool { int64_t deficit = 0, supply = 0; };
    std::map<std::pair<int32_t, int32_t>, Pool> pools;
    struct Source { int32_t market; int64_t supply; Pool *pool; };
    std::vector<Source> sources;
    const int64_t days = std::max(1, _epoch_days.get());
    for (int32_t m = 0; m < markets; ++m) {
        const auto lane = market_store().index(m, good);
        int64_t demand = market_store().demand_ema[lane];
        int64_t offered = 0, business = 0;
        for (int32_t k = _market_cell_offsets[m]; k < _market_cell_offsets[m + 1]; ++k) {
            const int32_t sig = market_signal_index(_market_cells[k], good);
            if (sig < 0) continue;
            offered = saturating_add(offered, _epoch_offered_supply_ema[sig], _saturation_count);
            business = saturating_add(business, _epoch_business_demand_ema[sig], _saturation_count);
        }
        demand = std::max(demand, business);
        if (demand == offered) continue;
        int32_t anchor = -1;
        if (!trade_market_good_eligible(m, good, anchor)) continue;
        auto &pool = pools[{_epoch_cell_country[anchor], _trade_topology.component[anchor]}];
        if (offered > demand) {
            const int64_t surplus = saturating_mul(offered - demand, days, _saturation_count);
            pool.supply = saturating_add(pool.supply, surplus, _saturation_count);
            sources.push_back({m, surplus, &pool});
        } else {
            const int64_t need = saturating_mul(demand - offered, days, _saturation_count);
            pool.deficit = saturating_add(pool.deficit,
                std::max<int64_t>(0, need - market_store().stock[lane]), _saturation_count);
        }
    }
    _epoch_bullion_export_target.assign(markets, 0);
    for (const auto &source : sources) {
        auto &pool = *source.pool;
        if (pool.deficit <= 0 || pool.supply <= 0) continue;
        const int64_t share = mul_div_sat(std::min(pool.deficit, pool.supply),
            source.supply, pool.supply, _saturation_count);
        _epoch_bullion_export_target[source.market] = share;
        pool.supply -= source.supply;
        pool.deficit -= share;
    }
}

int64_t NativeEconomyRuntime::merchant_inventory_target(
        int32_t market, int32_t good, int32_t signal_index,
        int64_t realized_withdrawal,
        int64_t export_ema, int64_t cold_start_daily_supply, int64_t &sat,
        int64_t frozen_relief_q16) const {
    if (market < 0 || market >= market_store().market_count.get() || good < 0 ||
        good >= market_store().good_count.get() || _good_storage_modes[good] != 0) return 0;
    const int64_t index = market_store().index(market, good);
    int64_t feasible_daily = market_store().demand_ema[index];
    const bool bullion = monetary_face_value(good) > 0;
    if (signal_index >= 0) {
        const int64_t business = _market_signals.business_demand_ema[signal_index];
        // The market EMA already includes workshop orders. Do not reserve
        // bullion twice for the same buyer.
        feasible_daily = bullion ? std::max(feasible_daily, business)
                                 : saturating_add(feasible_daily, business, sat);
    }
    feasible_daily = saturating_add(
        feasible_daily,
        epoch_procurement_demand_daily_for_market(market, good), sat);
    int64_t protected_daily = std::max<int64_t>(
        std::max<int64_t>(0, realized_withdrawal), feasible_daily);
    // Preserve the configured inventory-day target and add a smoothed
    // producer-income floor. This avoids procurement collapsing solely
    // because a short demand EMA window dipped while producers stayed active.
    int64_t smoothed_supply = std::max<int64_t>(0, cold_start_daily_supply);
    if (signal_index >= 0 && signal_index < static_cast<int32_t>(
            _market_signals.offered_supply_ema.size())) {
        smoothed_supply = std::max<int64_t>(smoothed_supply,
            _market_signals.offered_supply_ema[signal_index]);
    }
    const bool survival_good = _survival_food_good_mask[good] != 0 ||
        _survival_clothing_good_mask[good] != 0;
    // Bullion has a guaranteed buyer outside the goods market. Mining alone
    // must never cause speculative purchases out of the merchant budget.
    if (!bullion) {
        protected_daily = std::max<int64_t>(protected_daily,
            smoothed_supply / (survival_good ? 2 : 4));
        if (protected_daily == 0 && export_ema <= 0) {
            protected_daily = std::max<int64_t>(0, cold_start_daily_supply);
        }
    }
    const int64_t relief_q16 = frozen_relief_q16 >= 0 ? frozen_relief_q16
        : trade_relief_pressure_q16(market, good, sat);
    if (!bullion && relief_q16 > 0) {
        const int64_t relief_base = std::max<int64_t>(
            std::max<int64_t>(protected_daily, feasible_daily),
            std::max<int64_t>(GOODS_SCALE, cold_start_daily_supply));
        protected_daily = saturating_add(protected_daily,
            mul_div_sat(relief_base, relief_q16, Q16_ONE, sat), sat);
    }
    int64_t target = mul_div_sat(saturating_add(
        protected_daily, std::max<int64_t>(0, export_ema), sat),
        _good_target_inventory_days_q16[good], Q16_ONE, sat);
    if (signal_index >= 0) {
        target = std::max(target, merchant_protected_reserve(signal_index));
    }
    return std::max<int64_t>(0, target);
}

int32_t NativeEconomyRuntime::cached_trade_route_cost(
        int32_t source, int32_t destination, int32_t country, int32_t &expansions) {
    expansions = 0;
    if (source == destination) return 0;
    const uint8_t cap = water_capability_for_country(country, true);
    const int32_t layer = water_layer_index(cap);
    if (source < 0 || destination < 0 || source >= _cell_count.get() || destination >= _cell_count.get() ||
        _trade_plan.route_cache_keys.empty())
        return -1;
    const int32_t source_component = trade_component_for(source, cap);
    if (source_component < 0 ||
        source_component != trade_component_for(destination, cap))
        return -1;
    const uint64_t key = trade_route_cache_key(source, destination, layer);
    const size_t mask = _trade_plan.route_cache_keys.size() - 1;
    size_t slot = static_cast<size_t>((key ^ (key >> 33) ^ (key >> 17)) & mask);
    for (size_t probe = 0; probe < 8; ++probe, slot = (slot + 1) & mask) {
        if (_trade_plan.route_cache_keys[slot] == key) {
            ++_trade_route_cache_hits;
            return decode_route_cache_cost(_trade_plan.route_cache_costs[slot]);
        }
        if (_trade_plan.route_cache_keys[slot] == std::numeric_limits<uint64_t>::max()) break;
    }
    ++_trade_route_cache_misses;
    if (++_trade_plan.search_stamp == 0) {
        std::fill(_trade_plan.distance_stamp.begin(), _trade_plan.distance_stamp.end(), 0);
        _trade_plan.search_stamp = 1;
    }
    const uint32_t stamp = _trade_plan.search_stamp;
    auto greater_node = [](const auto &a, const auto &b) {
        return a.first != b.first ? a.first > b.first : a.second > b.second;
    };
    _trade_plan.heap.clear();
    if (_trade_plan.distance_route_flags.size() != _trade_plan.distance.size())
        _trade_plan.distance_route_flags.assign(_trade_plan.distance.size(), 0);
    _trade_plan.distance[source] = 0;
    _trade_plan.distance_stamp[source] = stamp;
    _trade_plan.distance_route_flags[static_cast<size_t>(source)] = 0;
    _trade_plan.heap.push_back({0, source});
    std::push_heap(_trade_plan.heap.begin(), _trade_plan.heap.end(), greater_node);
    int32_t result = -1;
    uint8_t result_flags = 0;
    while (!_trade_plan.heap.empty() && expansions < _trade_max_route_expansions.get()) {
        std::pop_heap(_trade_plan.heap.begin(), _trade_plan.heap.end(), greater_node);
        const auto current = _trade_plan.heap.back();
        _trade_plan.heap.pop_back();
        const int32_t cell = current.second;
        if (_trade_plan.distance_stamp[cell] != stamp ||
            current.first != _trade_plan.distance[cell]) continue;
        ++expansions;
        if (cell == destination) {
            result = current.first > std::numeric_limits<int32_t>::max()
                ? -1 : static_cast<int32_t>(current.first);
            result_flags = _trade_plan.distance_route_flags[static_cast<size_t>(cell)];
            break;
        }
        const uint8_t cell_flags = _trade_plan.distance_route_flags[static_cast<size_t>(cell)];
        const bool cell_has_river = static_cast<size_t>(cell) < _trade_topology.has_river.size() &&
            _trade_topology.has_river[static_cast<size_t>(cell)] != 0;
        collect_transport_successors(cell, cap, false);
        for (size_t i = 0; i < _transport_succ_cells.size(); ++i) {
            const int32_t neighbor = _transport_succ_cells[i];
            const int64_t next = current.first + std::max(1, _transport_succ_costs[i]);
            if (_trade_plan.distance_stamp[neighbor] == stamp &&
                _trade_plan.distance[neighbor] <= next) continue;
            uint8_t next_flags = cell_flags;
            if (static_cast<size_t>(neighbor) < _trade_topology.water_class.size()) {
                const uint8_t wc = _trade_topology.water_class[static_cast<size_t>(neighbor)];
                if (wc != WATER_CLASS_NONE) {
                    next_flags |= TRADE_LINE_WATER_ROUTE;
                    if (wc >= WATER_CLASS_SHALLOW)
                        next_flags |= TRADE_LINE_MARITIME_ROUTE;
                }
            }
            if ((cap & WATER_CAP_RIVER) != 0 && cell_has_river &&
                static_cast<size_t>(neighbor) < _trade_topology.has_river.size() &&
                _trade_topology.has_river[static_cast<size_t>(neighbor)] != 0) {
                next_flags |= TRADE_LINE_WATER_ROUTE;
            }
            _trade_plan.distance_stamp[neighbor] = stamp;
            _trade_plan.distance[neighbor] = next;
            _trade_plan.distance_route_flags[static_cast<size_t>(neighbor)] = next_flags;
            _trade_plan.heap.push_back({next, neighbor});
            std::push_heap(_trade_plan.heap.begin(), _trade_plan.heap.end(), greater_node);
        }
    }
    _trade_route_expansions += expansions;
    slot = static_cast<size_t>((key ^ (key >> 33) ^ (key >> 17)) & mask);
    for (size_t probe = 0; probe < 8; ++probe, slot = (slot + 1) & mask) {
        if (_trade_plan.route_cache_keys[slot] == std::numeric_limits<uint64_t>::max() ||
            _trade_plan.route_cache_keys[slot] == key) break;
    }
    _trade_plan.route_cache_keys[slot] = key;
    _trade_plan.route_cache_costs[slot] = encode_route_cache_entry(result, result_flags);
    return result;
}



} // namespace pk
