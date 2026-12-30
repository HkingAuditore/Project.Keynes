#include "economy_runtime.h"

#include <algorithm>
#include <climits>
#include <map>
#include <queue>
#include <set>
#include <tuple>
#include <vector>

namespace pk {
using namespace godot;

// Owned by Economy. Never run a quote while a settlement is still being planned.
// Monitors capital + top populated core cities (up to 5) and recommends builds
// prioritizing local market shortages (including newly constructible buildings).
Dictionary NativeEconomyRuntime::council_facts(int64_t country, int32_t capital,
        const PackedInt32Array &cells, const std::vector<uint8_t> &visible,
        int64_t day, int64_t year) {
    Dictionary out;
    if (!_bootstrapped || _fatal || _epoch_active || _restore.active || !_country_runtime ||
        !country_reads().valid_handle(country) || year <= 0) return out;

    const auto domestic = [&](int32_t cell) {
        return cell >= 0 && cell < _cell_count.get() && country_reads().country_handle_for_cell(cell) == country;
    };

    // Select up to 5 focus cities: capital + highest-population domestic settlements.
    std::vector<int32_t> focus_cities;
    std::set<int32_t> seen_cells;
    if (domestic(capital)) {
        focus_cities.push_back(capital);
        seen_cells.insert(capital);
    }
    std::vector<std::pair<int64_t, int32_t>> ranked_cities;
    for (int32_t i = 0; i < cells.size(); ++i) {
        const int32_t c = cells[i];
        if (!domestic(c) || !seen_cells.insert(c).second) continue;
        const auto pop = population_cell_summary(c);
        const int64_t total_pop = int64_t(pop.get("total_population", 0));
        if (total_pop > 0) ranked_cities.emplace_back(-total_pop, c);
    }
    std::sort(ranked_cities.begin(), ranked_cities.end());
    for (const auto &entry : ranked_cities) {
        if (focus_cities.size() >= 5) break;
        focus_cities.push_back(entry.second);
    }

    // 1. Research funded but zero spent last epoch: check capital research producer.
    const auto allocation = _country_procurement.find(uint64_t(country));
    const bool can_build_capital = domestic(capital) && country_controls_civil_buildings(capital);
    if (can_build_capital && allocation != _country_procurement.end() &&
            _sample_day >= 0 && _sample_day <= day &&
            allocation->second.research_daily > 0 &&
            allocation->second.research_cash_last_epoch == 0) {
        const auto points = country_reads().technology_points_good_id();
        PackedInt32Array producers;
        for (int32_t id = 0; points >= 0 && size_t(id) < _building_types.size(); ++id) {
            const auto &type = _building_types[id];
            if (type.kind == 3) continue;
            for (int j = 0; j < type.output_count; ++j) {
                if (_building_outputs[type.output_begin + j].good_id != points) continue;
                if (building_available(capital, id, false) && building_constructible(capital, id, false))
                    producers.push_back(id);
                break;
            }
        }
        if (!producers.is_empty()) {
            const Dictionary quotes = treasury_construction_quotes(country, capital, producers, 1);
            if (bool(quotes.get("ok", false))) {
                const PackedInt64Array existing = quotes["existing_counts"];
                const PackedInt64Array pending = quotes["pending_counts"];
                const PackedInt64Array ordered = quotes["ordered_counts"];
                const PackedInt64Array cash = quotes["cash_required"];
                const PackedInt64Array stock = quotes["material_available"];
                const PackedInt64Array needed = quotes["material_market"];
                const PackedStringArray reasons = quotes["reason_codes"];
                const PackedInt32Array offsets = quotes["material_offsets"];
                const PackedInt32Array goods = quotes["material_good_ids"];
                Dictionary option;
                for (int i = 0; i < producers.size(); ++i) {
                    if (existing[i] > 0 || pending[i] > 0 || ordered[i] > 0) { option.clear(); break; }
                    if (reasons[i] == "ok") {
                        if (cash[i] >= int64_t(option.get("quote", INT64_MAX))) continue;
                        option = Dictionary();
                        option["type"] = producers[i];
                        option["quote"] = cash[i];
                    } else if (option.is_empty() && reasons[i] == "construction_materials_insufficient") {
                        for (int j = offsets[i]; j < offsets[i + 1]; ++j) {
                            if (needed[j] <= stock[j]) continue;
                            option["type"] = producers[i];
                            option["good"] = goods[j];
                            option["missing"] = needed[j] - stock[j];
                            break;
                        }
                    }
                }
                if (!option.is_empty()) {
                    option["cell"] = capital;
                    out["research_source"] = option;
                }
            }
        }
    }

    // 2. Colonizable visible frontier cells near focus cities (skip active expedition targets).
    Array frontier;
    std::set<int32_t> destinations;
    if (domestic(capital) && visible.size() == size_t(_cell_count.get())) {
        for (int32_t offset = 0;; offset += 256) {
            const Dictionary list = family_expeditions(country, offset, 256);
            const PackedInt32Array targets = list.get("target_cells", PackedInt32Array());
            const PackedInt32Array states = list.get("states", PackedInt32Array());
            for (int32_t i = 0; i < targets.size() && i < states.size(); ++i) {
                if (states[i] != 3) destinations.insert(targets[i]);
            }
            if (!bool(list.get("has_more", false)) || targets.is_empty()) break;
        }
    }
    if (domestic(capital) && visible.size() == size_t(_cell_count.get()) &&
            _trade_topology.ready && _trade_topology.neighbors.size() == visible.size() * 6u) {
        std::vector<std::tuple<int32_t, int32_t, int32_t, int64_t>> routes;
        std::set<int32_t> tried;
        const auto nearby = [&](int32_t from) {
            for (int side = 0; side < 6 && tried.size() < 12 && routes.size() < 2; ++side) {
                const auto cell = _trade_topology.neighbors[size_t(from) * 6 + side];
                if (cell < 0 || size_t(cell) >= visible.size() || !visible[cell] || destinations.count(cell) ||
                    country_reads().country_handle_for_cell(cell) != 0 || !tried.insert(cell).second) continue;
                const auto quote = family_colonization_quotes(country, cell, 0, from, 0, 1,
                    visible.data(), int32_t(visible.size()), 0, nullptr, true);
                const PackedInt32Array days = quote.get("travel_days", PackedInt32Array());
                const PackedInt32Array from_cells = quote.get("source_cells", PackedInt32Array());
                const PackedInt64Array maximums = quote.get("maximum_populations", PackedInt64Array());
                if (!days.is_empty() && !from_cells.is_empty() && !maximums.is_empty() && maximums[0] > 0)
                    routes.emplace_back(days[0], cell, from_cells[0], maximums[0]);
            }
        };
        for (int32_t city : focus_cities) {
            if (tried.size() >= 12 || routes.size() >= 2) break;
            nearby(city);
        }
        std::sort(routes.begin(), routes.end());
        for (const auto &[days, cell, from, maximum] : routes) {
            Dictionary item;
            item["cell"] = cell;
            item["source"] = from;
            item["travel"] = days;
            item["maximum"] = maximum;
            frontier.push_back(item);
        }
    }
    out["frontier"] = frontier;

    // 2b. Discovered natural resource missing from all domestic cells but visible in sight.
    // Unowned deposits recommend colonization (after quote check); owned deposits recommend trade.
    Dictionary resource_discovery;
    const auto &stock_lanes = resource_stock_lanes();
    const int32_t cell_total = _cell_count.get();
    const size_t resource_count = _resource_ids.size();
    if (domestic(capital) && cell_total > 0 && resource_count > 0 &&
            visible.size() == size_t(cell_total) &&
            stock_lanes.size() == resource_count * size_t(cell_total) &&
            _resource_discovery_offsets.size() == resource_count + 1u) {
        auto is_carrying_land_slot = [](const std::string &id) {
            return id == "arable_land" || id == "paddy_land" ||
                id == "pasture" || id == "plantation_land";
        };
        std::vector<int32_t> missing_resources;
        for (size_t r = 0; r < resource_count; ++r) {
            if (is_carrying_land_slot(_resource_ids[r])) continue;
            if (!cell_has_requirements(capital, _resource_discovery_offsets[r],
                    _resource_discovery_offsets[r + 1], _resource_discovery_technologies, false))
                continue;
            const size_t base = r * size_t(cell_total);
            bool owned_locally = false;
            for (int32_t c = 0; c < cell_total; ++c) {
                if (stock_lanes[base + size_t(c)] > 0 && domestic(c)) {
                    owned_locally = true;
                    break;
                }
            }
            if (!owned_locally) missing_resources.push_back(int32_t(r));
        }

        if (!missing_resources.empty()) {
            const bool has_topo = _trade_topology.ready &&
                _trade_topology.neighbors.size() == size_t(cell_total) * 6u;
            std::vector<int32_t> dist(size_t(cell_total), INT_MAX);
            std::vector<int32_t> nearest_source(size_t(cell_total), capital);
            if (has_topo) {
                std::queue<int32_t> q;
                for (int32_t city : focus_cities) {
                    if (city < 0 || city >= cell_total || dist[size_t(city)] == 0) continue;
                    dist[size_t(city)] = 0;
                    nearest_source[size_t(city)] = city;
                    q.push(city);
                }
                while (!q.empty()) {
                    const int32_t cur = q.front();
                    q.pop();
                    const int32_t next_dist = dist[size_t(cur)] + 1;
                    const int32_t src = nearest_source[size_t(cur)];
                    for (int side = 0; side < 6; ++side) {
                        const int32_t nb = _trade_topology.neighbors[size_t(cur) * 6 + side];
                        if (nb < 0 || nb >= cell_total || !visible[size_t(nb)]) continue;
                        if (dist[size_t(nb)] <= next_dist) continue;
                        dist[size_t(nb)] = next_dist;
                        nearest_source[size_t(nb)] = src;
                        q.push(nb);
                    }
                }
            }

            struct ResourceCandidate {
                int kind_rank = 1; // 0 = unowned (colonize), 1 = owned (trade)
                int32_t hop_dist = INT_MAX;
                int64_t stock = 0;
                int32_t resource_index = -1;
                int32_t cell = -1;
                int32_t source = -1;
                int64_t owner = 0;
                int32_t travel = 0;
                int64_t maximum = 0;
            };
            bool found = false;
            ResourceCandidate best;
            auto consider = [&](const ResourceCandidate &cand) {
                const auto ck = std::make_tuple(cand.kind_rank, cand.hop_dist, -cand.stock, cand.resource_index, cand.cell);
                const auto bk = std::make_tuple(best.kind_rank, best.hop_dist, -best.stock, best.resource_index, best.cell);
                if (!found || ck < bk) {
                    best = cand;
                    found = true;
                }
            };

            for (int32_t r : missing_resources) {
                const size_t base = size_t(r) * size_t(cell_total);
                std::vector<std::tuple<int32_t, int64_t, int32_t>> unowned;
                std::vector<std::tuple<int32_t, int64_t, int32_t, int64_t>> owned;
                for (int32_t c = 0; c < cell_total; ++c) {
                    if (!visible[size_t(c)]) continue;
                    const int64_t qty = stock_lanes[base + size_t(c)];
                    if (qty <= 0) continue;
                    const int64_t owner = country_reads().country_handle_for_cell(c);
                    if (owner == country) continue;
                    if (owner == 0) {
                        if (!destinations.count(c))
                            unowned.emplace_back(dist[size_t(c)], -qty, c);
                    } else if (country_reads().valid_handle(owner)) {
                        owned.emplace_back(dist[size_t(c)], -qty, c, owner);
                    }
                }
                std::sort(unowned.begin(), unowned.end());
                bool picked_unowned = false;
                const size_t max_quotes = std::min<size_t>(unowned.size(), 6);
                for (size_t i = 0; i < max_quotes; ++i) {
                    const int32_t c = std::get<2>(unowned[i]);
                    const int32_t src = nearest_source[size_t(c)];
                    const auto quote = family_colonization_quotes(country, c, 0, src, 0, 1,
                        visible.data(), int32_t(visible.size()), 0, nullptr, true);
                    const PackedInt32Array days = quote.get("travel_days", PackedInt32Array());
                    const PackedInt32Array from_cells = quote.get("source_cells", PackedInt32Array());
                    const PackedInt64Array maximums = quote.get("maximum_populations", PackedInt64Array());
                    if (days.is_empty() || from_cells.is_empty() || maximums.is_empty() || maximums[0] <= 0)
                        continue;
                    ResourceCandidate cand;
                    cand.kind_rank = 0;
                    cand.hop_dist = std::get<0>(unowned[i]);
                    cand.stock = -std::get<1>(unowned[i]);
                    cand.resource_index = r;
                    cand.cell = c;
                    cand.source = from_cells[0];
                    cand.owner = 0;
                    cand.travel = days[0];
                    cand.maximum = maximums[0];
                    consider(cand);
                    picked_unowned = true;
                    break;
                }
                if (!picked_unowned && !owned.empty()) {
                    std::sort(owned.begin(), owned.end());
                    const auto &[hd, neg_qty, c, owner] = owned[0];
                    ResourceCandidate cand;
                    cand.kind_rank = 1;
                    cand.hop_dist = hd;
                    cand.stock = -neg_qty;
                    cand.resource_index = r;
                    cand.cell = c;
                    cand.source = nearest_source[size_t(c)];
                    cand.owner = owner;
                    consider(cand);
                }
            }

            if (found) {
                resource_discovery["resource_id"] = String::utf8(_resource_ids[size_t(best.resource_index)].c_str());
                resource_discovery["resource_index"] = best.resource_index;
                resource_discovery["cell"] = best.cell;
                resource_discovery["source"] = best.source;
                resource_discovery["owned"] = best.kind_rank == 1;
                if (best.kind_rank == 1) {
                    resource_discovery["owner"] = best.owner;
                } else {
                    resource_discovery["travel"] = best.travel;
                    resource_discovery["maximum"] = best.maximum;
                }
            }
        }
    }
    if (!resource_discovery.is_empty()) out["resource_discovery"] = resource_discovery;

    // 2c. Stratum unrest (protest/demonstration/rebellion, stage >= 2) across all domestic cells.
    Dictionary unrest;
    if (_stratum_mobilization.cell_offsets.size() == size_t(cell_total) + 1u) {
        int32_t best_stage = 1;
        uint16_t best_org = 0;
        int32_t best_cell = -1;
        int32_t best_prof = -1;
        uint16_t best_sat = 0;
        for (int32_t c = 0; c < cell_total; ++c) {
            if (!domestic(c)) continue;
            const int32_t begin = _stratum_mobilization.cell_offsets[size_t(c)];
            const int32_t end = _stratum_mobilization.cell_offsets[size_t(c) + 1u];
            for (int32_t i = begin; i < end; ++i) {
                const StratumMobilizationRow &row = _stratum_mobilization.rows[size_t(i)];
                if (int32_t(row.stage) < 2) continue;
                const auto rk = std::make_tuple(-int32_t(row.stage), -int32_t(row.mobilization_q16), c, int32_t(row.profession));
                const auto bk = std::make_tuple(-best_stage, -int32_t(best_org), best_cell, best_prof);
                if (best_cell < 0 || rk < bk) {
                    best_stage = int32_t(row.stage);
                    best_org = row.mobilization_q16;
                    best_cell = c;
                    best_prof = int32_t(row.profession);
                    best_sat = row.local_sat_q16;
                }
            }
        }
        if (best_cell >= 0) {
            unrest["cell"] = best_cell;
            unrest["profession"] = best_prof;
            if (best_prof >= 0 && size_t(best_prof) < _profession_ids.size())
                unrest["profession_id"] = String::utf8(_profession_ids[size_t(best_prof)].c_str());
            unrest["stage"] = best_stage;
            unrest["org_percent"] = (int64_t(best_org) * 100 + Q16_ONE / 2) / Q16_ONE;
            unrest["sat_percent"] = (int64_t(best_sat) * 100 + Q16_ONE / 2) / Q16_ONE;
            // Ensure the unrest city's name and speakers are collected even if outside top-5 pop cities.
            if (seen_cells.insert(best_cell).second)
                focus_cities.push_back(best_cell);
        }
    }
    if (!unrest.is_empty()) out["unrest"] = unrest;

    // 3. Worst market shortage (>= 25% unmet demand) across focus cities.
    Dictionary shortage;
    const auto &markets = market_store();
    int32_t shortage_cell = -1;
    int32_t shortage_good = -1;
    if (!focus_cities.empty() && markets.market_count.get() > 0) {
        std::set<int32_t> checked_markets;
        int64_t best_gap = Q16_ONE / 4 - 1;
        for (int32_t city : focus_cities) {
            const int32_t market = markets.cell_to_market[city];
            if (market < 0 || market >= markets.market_count.get() || !checked_markets.insert(market).second) continue;
            for (int32_t good = 0; good < markets.good_count.get(); ++good) {
                const auto index = markets.index(market, good);
                const int64_t gap = markets.last_shortage_q16[index];
                if (gap <= best_gap || markets.demand_ema[index] <= 0) continue;
                best_gap = gap;
                shortage_good = good;
                shortage_cell = city;
                shortage["good"] = good;
                shortage["cell"] = city;
                shortage["percent"] = (gap * 100 + Q16_ONE / 2) / Q16_ONE;
            }
        }
    }
    out["shortage"] = shortage;

    // 3b. Severe price anomaly (high >= +50% or low <= -35% vs cost anchor) across focus cities.
    Dictionary price_alert;
    if (!focus_cities.empty() && markets.market_count.get() > 0 && !_market_signals.cost_anchor_price.empty()) {
        std::set<int32_t> checked_markets;
        int64_t best_dev_bp = -1;
        int best_is_low = 0;
        int32_t best_cell = -1;
        int32_t best_good = -1;
        int32_t best_price = 0;
        int32_t best_anchor = 0;
        for (int32_t city : focus_cities) {
            const int32_t market = markets.cell_to_market[city];
            if (market < 0 || market >= markets.market_count.get() || !checked_markets.insert(market).second) continue;
            for (int32_t good = 0; good < markets.good_count.get(); ++good) {
                const int32_t sig = market_signal_index(city, good);
                if (sig < 0 || size_t(sig) >= _market_signals.cost_anchor_price.size() ||
                        size_t(sig) >= _market_signals.offered_supply_ema.size()) continue;
                const auto idx = markets.index(market, good);
                const int32_t price = markets.price[idx];
                const int32_t anchor = _market_signals.cost_anchor_price[size_t(sig)];
                if (price <= 0 || anchor <= 0) continue;
                const int64_t demand = markets.demand_ema[idx];
                const int64_t supply = _market_signals.offered_supply_ema[size_t(sig)];
                const bool is_high = demand > 0 && int64_t(price) >= (int64_t(anchor) * 150) / 100 &&
                    !(city == shortage_cell && good == shortage_good);
                const bool is_low = supply > 0 && int64_t(price) <= (int64_t(anchor) * 65) / 100;
                if (!is_high && !is_low) continue;
                const int64_t diff = is_high ? (int64_t(price) - int64_t(anchor)) : (int64_t(anchor) - int64_t(price));
                const int64_t dev_bp = (diff * 10000) / int64_t(anchor);
                const int low_flag = is_low ? 1 : 0;
                const auto ck = std::make_tuple(-dev_bp, low_flag, city, good);
                const auto bk = std::make_tuple(-best_dev_bp, best_is_low, best_cell, best_good);
                if (best_cell < 0 || ck < bk) {
                    best_dev_bp = dev_bp;
                    best_is_low = low_flag;
                    best_cell = city;
                    best_good = good;
                    best_price = price;
                    best_anchor = anchor;
                }
            }
        }
        if (best_cell >= 0) {
            price_alert["good"] = best_good;
            price_alert["cell"] = best_cell;
            price_alert["high"] = best_is_low == 0;
            price_alert["percent"] = (best_dev_bp + 50) / 100;
            price_alert["price"] = best_price;
            price_alert["anchor"] = best_anchor;
        }
    }
    if (!price_alert.is_empty()) out["price_alert"] = price_alert;

    // 3c. Export advantage: tradable good with surplus locally and >= +25% higher price in a visible foreign market.
    Dictionary export_adv;
    if (!focus_cities.empty() && markets.market_count.get() > 0 &&
            visible.size() == size_t(cell_total) && !_market_signals.offered_supply_ema.empty()) {
        struct ForeignMarket {
            int64_t owner = 0;
            int32_t market = -1;
            int32_t cell = -1;
        };
        std::vector<ForeignMarket> foreign_markets;
        std::set<std::pair<int64_t, int32_t>> seen_foreign;
        for (int32_t c = 0; c < cell_total && foreign_markets.size() < 8; ++c) {
            if (!visible[size_t(c)]) continue;
            const int64_t owner = country_reads().country_handle_for_cell(c);
            if (owner <= 0 || owner == country || !country_reads().valid_handle(owner)) continue;
            const int32_t m = markets.cell_to_market[c];
            if (m < 0 || m >= markets.market_count.get()) continue;
            if (seen_foreign.insert({owner, m}).second)
                foreign_markets.push_back({owner, m, c});
        }

        if (!foreign_markets.empty()) {
            int64_t best_spread_bp = 0;
            int64_t best_demand = 0;
            int64_t best_stock = 0;
            int32_t best_good = -1;
            int32_t best_local_cell = -1;
            int32_t best_partner_cell = -1;
            int64_t best_owner = 0;
            int32_t best_local_price = 0;
            int32_t best_foreign_price = 0;
            std::set<int32_t> checked_local;
            for (int32_t city : focus_cities) {
                const int32_t local_m = markets.cell_to_market[city];
                if (local_m < 0 || local_m >= markets.market_count.get() || !checked_local.insert(local_m).second) continue;
                for (int32_t good = 0; good < markets.good_count.get(); ++good) {
                    if (size_t(good) >= _good_trade_enabled.size() || !_good_trade_enabled[size_t(good)]) continue;
                    if (size_t(good) < _good_storage_modes.size() && _good_storage_modes[size_t(good)] != 0) continue;
                    const int32_t sig = market_signal_index(city, good);
                    if (sig < 0 || size_t(sig) >= _market_signals.offered_supply_ema.size()) continue;
                    const auto local_idx = markets.index(local_m, good);
                    const int32_t local_price = markets.price[local_idx];
                    const int64_t local_stock = markets.stock[local_idx];
                    const int64_t local_supply = _market_signals.offered_supply_ema[size_t(sig)];
                    const int64_t local_shortage = markets.last_shortage_q16[local_idx];
                    if (local_price <= 0 || local_stock <= 0 || local_supply <= 0 || local_shortage >= Q16_ONE / 10)
                        continue;
                    for (const auto &fm : foreign_markets) {
                        if (fm.market == local_m) continue;
                        const auto f_idx = markets.index(fm.market, good);
                        const int32_t f_price = markets.price[f_idx];
                        const int64_t f_demand = markets.demand_ema[f_idx];
                        if (f_price <= 0 || f_demand <= 0) continue;
                        if (int64_t(f_price) < (int64_t(local_price) * 125) / 100) continue;
                        const int64_t spread_bp = ((int64_t(f_price) - int64_t(local_price)) * 10000) / int64_t(local_price);
                        const auto ck = std::make_tuple(-spread_bp, -f_demand, -local_stock, good, fm.owner, city);
                        const auto bk = std::make_tuple(-best_spread_bp, -best_demand, -best_stock, best_good, best_owner, best_local_cell);
                        if (best_good < 0 || ck < bk) {
                            best_spread_bp = spread_bp;
                            best_demand = f_demand;
                            best_stock = local_stock;
                            best_good = good;
                            best_local_cell = city;
                            best_partner_cell = fm.cell;
                            best_owner = fm.owner;
                            best_local_price = local_price;
                            best_foreign_price = f_price;
                        }
                    }
                }
            }
            if (best_good >= 0) {
                export_adv["good"] = best_good;
                export_adv["cell"] = best_local_cell;
                export_adv["partner_cell"] = best_partner_cell;
                export_adv["owner"] = best_owner;
                export_adv["spread_percent"] = (best_spread_bp + 50) / 100;
                export_adv["local_price"] = best_local_price;
                export_adv["foreign_price"] = best_foreign_price;
            }
        }
    }
    if (!export_adv.is_empty()) out["export_advantage"] = export_adv;

    // 4. Employment & shortage-aware build recommendation on the worst-hit focus city.
    if (!focus_cities.empty() && _building_cell_offsets.size() == size_t(_cell_count.get()) + 1u) {
        int32_t work_cell = -1;
        int64_t worst_unemployed = 0;
        int64_t worst_jobs = 0;
        int64_t worst_total_pop = 0;
        for (int32_t city : focus_cities) {
            int64_t jobs = 0, filled = 0, saturated = 0;
            for (int g = _building_cell_offsets[city]; g < _building_cell_offsets[city + 1]; ++g) {
                const auto group = building_view(size_t(g));
                if (group.count <= 0 || group.type_id < 0) continue;
                int64_t capacity = 0, employed = 0;
                group_job_totals(group, capacity, employed, saturated);
                jobs += capacity;
                filled += employed;
            }
            const auto pop = population_cell_summary(city);
            const int64_t unemployed = int64_t(pop.get("unemployed_population", 0));
            const int64_t total_pop = int64_t(pop.get("total_population", 0));
            const int64_t vacancies = std::max<int64_t>(0, jobs - filled);
            if (unemployed > 0 && vacancies <= 0 && unemployed > worst_unemployed) {
                worst_unemployed = unemployed;
                worst_jobs = jobs;
                worst_total_pop = total_pop;
                work_cell = city;
            }
        }

        if (work_cell >= 0) {
            const bool can_build_civil = country_controls_civil_buildings(work_cell);
            out["work_cell"] = work_cell;
            out["unemployed"] = worst_unemployed;
            out["vacancies"] = 0;
            out["jobs"] = worst_jobs;
            out["total_population"] = worst_total_pop;
            out["can_build_civil"] = can_build_civil;

            struct ExistingStats {
                int64_t filled = 0;
                int64_t sold = 0;
                int64_t retained = 0;
            };
            std::map<int32_t, ExistingStats> existing;
            for (int g = _building_cell_offsets[work_cell]; g < _building_cell_offsets[work_cell + 1]; ++g) {
                const auto group = building_view(size_t(g));
                if (group.count <= 0 || group.type_id < 0 || size_t(group.type_id) >= _building_types.size()) continue;
                int64_t capacity = 0, employed = 0, saturated = 0;
                group_job_totals(group, capacity, employed, saturated);
                auto &s = existing[group.type_id];
                s.filled += employed;
                s.sold += group.last_sold;
                s.retained += std::max<int64_t>(0, group.last_output - group.last_sold - group.last_discarded);
            }

            const int32_t market = markets.cell_to_market[work_cell];
            const bool valid_market = market >= 0 && market < markets.market_count.get();

            struct BuildCandidate {
                int32_t type = -1;
                int64_t seats = 0;
                int64_t shortage_q16 = 0;
                int32_t shortage_good = -1;
                bool is_existing = false;
                bool healthy_existing = false;
            };
            std::vector<BuildCandidate> pool;
            if (can_build_civil) {
                for (int32_t id = 0; size_t(id) < _building_types.size(); ++id) {
                    const auto &recipe = _building_types[id];
                    if (recipe.kind == 3) continue;
                    if (!building_available(work_cell, id, false) || !building_constructible(work_cell, id, false)) continue;

                    int64_t seats = recipe.owner_slots_per_building;
                    for (int32_t i = 0; i < recipe.employee_count; ++i)
                        seats += _building_employee_roles[recipe.employee_begin + i].slots_per_building;
                    if (seats <= 0) continue;

                    int64_t max_shortage = 0;
                    int32_t max_shortage_good = -1;
                    if (valid_market) {
                        for (int32_t j = 0; j < recipe.output_count; ++j) {
                            const int32_t good = _building_outputs[recipe.output_begin + j].good_id;
                            if (good < 0 || good >= markets.good_count.get()) continue;
                            const auto idx = markets.index(market, good);
                            if (markets.demand_ema[idx] > 0 && markets.last_shortage_q16[idx] > max_shortage) {
                                max_shortage = markets.last_shortage_q16[idx];
                                max_shortage_good = good;
                            }
                        }
                    }

                    const auto it = existing.find(id);
                    const bool has_existing = it != existing.end();
                    const bool healthy = has_existing && it->second.filled > 0 && it->second.sold > 0 && it->second.retained == 0;
                    // Skip stagnant existing industries unless their output is currently in shortage.
                    if (has_existing && it->second.retained > 0 && max_shortage < Q16_ONE / 10) continue;

                    pool.push_back({id, seats, max_shortage, max_shortage_good, has_existing, healthy});
                }
            }

            // Pre-rank to bound the treasury quote batch to at most 16 best candidates.
            std::sort(pool.begin(), pool.end(), [](const BuildCandidate &a, const BuildCandidate &b) {
                const bool a_short = a.shortage_q16 >= Q16_ONE / 10;
                const bool b_short = b.shortage_q16 >= Q16_ONE / 10;
                if (a_short != b_short) return a_short;
                if (a_short && a.shortage_q16 != b.shortage_q16) return a.shortage_q16 > b.shortage_q16;
                if (a.healthy_existing != b.healthy_existing) return a.healthy_existing;
                if (a.seats != b.seats) return a.seats > b.seats;
                return a.type < b.type;
            });

            PackedInt32Array candidates;
            const size_t limit = std::min<size_t>(pool.size(), 16);
            for (size_t i = 0; i < limit; ++i) candidates.push_back(pool[i].type);

            if (!candidates.is_empty()) {
                const Dictionary offers = treasury_construction_quotes(country, work_cell, candidates, 1);
                const PackedByteArray allowed = offers.get("eligible", PackedByteArray());
                const PackedInt64Array quote = offers.get("cash_required", PackedInt64Array());
                const PackedInt64Array goods = offers.get("treasury_goods_used", PackedInt64Array());
                int32_t best_emp = -1, best_fin = -1;
                size_t best_emp_idx = 0;
                bool best_emp_new = false;
                std::tuple<int, int64_t, int, int64_t, int64_t, int64_t, int32_t> emp_key;
                std::tuple<int, int64_t, int64_t, int64_t, int64_t, int32_t> fin_key;
                for (int i = 0; i < candidates.size() && i < allowed.size() && i < quote.size() && i < goods.size(); ++i) {
                    if (!allowed[i]) continue;
                    const auto &c = pool[size_t(i)];
                    const int short_tier = c.shortage_q16 >= Q16_ONE / 10 ? 0 : 1;
                    const int health_tier = c.healthy_existing ? 0 : 1;
                    const auto ek = std::make_tuple(short_tier, -c.shortage_q16, health_tier, -c.seats, quote[i], goods[i], c.type);
                    if (best_emp < 0 || ek < emp_key) {
                        best_emp = c.type;
                        best_emp_idx = size_t(i);
                        best_emp_new = !c.is_existing;
                        emp_key = ek;
                    }
                    const auto fk = std::make_tuple(short_tier, quote[i], goods[i], -c.shortage_q16, -c.seats, c.type);
                    if (best_fin < 0 || fk < fin_key) {
                        best_fin = c.type;
                        fin_key = fk;
                    }
                }
                if (best_emp >= 0) {
                    const auto &picked = pool[best_emp_idx];
                    out["employment_type"] = best_emp;
                    out["employment_is_new"] = best_emp_new;
                    out["employment_seats"] = picked.seats;
                    if (picked.shortage_q16 >= Q16_ONE / 10 && picked.shortage_good >= 0) {
                        out["employment_shortage_good"] = picked.shortage_good;
                        out["employment_shortage_percent"] = (picked.shortage_q16 * 100 + Q16_ONE / 2) / Q16_ONE;
                    }
                }
                if (best_fin >= 0) out["finance_type"] = best_fin;
            }
        }
    }

    // 4b. Investment stalled: no pending domestic construction and >= 50% of civil building units
    // are blocked by a real investment bottleneck (matching EconomyDossierViewModel::REJECTION_CATEGORY).
    Dictionary inv_stalled;
    if (domestic(capital) && _building_cell_offsets.size() == size_t(cell_total) + 1u) {
        int64_t pending_units = 0;
        for (const auto &pending : pending_construction()) {
            if (pending.count > 0 && domestic(pending.cell)) pending_units += pending.count;
        }
        if (pending_units == 0) {
            auto is_bottleneck_reason = [](int32_t reason) {
                switch (reason) {
                    case INVESTMENT_REJECTION_SUSPENDED_CAPACITY:
                    case INVESTMENT_REJECTION_ACTIVE_OWNER_VACANCY:
                    case INVESTMENT_REJECTION_OWNER_LIVELIHOOD:
                    case INVESTMENT_REJECTION_SELL_THROUGH:
                    case INVESTMENT_REJECTION_DISCARD:
                    case INVESTMENT_REJECTION_INPUT_CHAIN:
                    case INVESTMENT_REJECTION_TARGET_MARGIN:
                    case INVESTMENT_REJECTION_PAYBACK:
                    case INVESTMENT_REJECTION_SPONSOR_CAPITAL:
                    case INVESTMENT_REJECTION_MATERIALS:
                    case INVESTMENT_REJECTION_RESOURCE:
                    case INVESTMENT_REJECTION_MARKET_SIGNAL:
                    case INVESTMENT_REJECTION_NO_COST_ADVANTAGE:
                        return true;
                    default:
                        return false;
                }
            };
            int64_t total_units = 0;
            int64_t blocked_units = 0;
            std::map<int32_t, int64_t> reason_counts;
            for (int32_t c = 0; c < cell_total; ++c) {
                if (!domestic(c)) continue;
                for (int g = _building_cell_offsets[size_t(c)]; g < _building_cell_offsets[size_t(c) + 1u]; ++g) {
                    const auto group = building_view(size_t(g));
                    if (group.count <= 0 || group.type_id < 0 || size_t(group.type_id) >= _building_types.size()) continue;
                    if (_building_types[size_t(group.type_id)].kind == 3) continue;
                    total_units += group.count;
                    const size_t row = group.index;
                    const int32_t reason = row < _building_investment_rejection.size()
                        ? _building_investment_rejection[row] : INVESTMENT_REJECTION_NONE;
                    if (is_bottleneck_reason(reason)) {
                        blocked_units += group.count;
                        reason_counts[reason] += group.count;
                    }
                }
            }
            if (total_units >= 2 && blocked_units >= 2 && blocked_units * 2 >= total_units && !reason_counts.empty()) {
                int32_t top_reason = -1;
                int64_t top_count = -1;
                for (const auto &[reason, count] : reason_counts) {
                    if (count > top_count || (count == top_count && reason < top_reason)) {
                        top_reason = reason;
                        top_count = count;
                    }
                }
                inv_stalled["cell"] = capital;
                inv_stalled["reason"] = top_reason;
                inv_stalled["blocked_units"] = blocked_units;
                inv_stalled["total_units"] = total_units;
                inv_stalled["percent"] = (blocked_units * 100 + total_units / 2) / total_units;
            }
        }
    }
    if (!inv_stalled.is_empty()) out["investment_stalled"] = inv_stalled;

    // 5. Deterministic representative family speakers per focus city (up to 3 per cell).
    const auto &families = families_store();
    const auto &persons = persons_store();
    const auto col_str = [](const std::vector<std::string> &col, int32_t idx, const char *fallback) -> String {
        return idx >= 0 && size_t(idx) < col.size()
            ? String::utf8(col[size_t(idx)].c_str())
            : String::utf8(fallback);
    };
    const auto format_family = [&](int32_t f) -> String {
        const int32_t surname_id = families.surname_id[f];
        const int32_t culture = families.culture_group_id[f];
        String stem = col_str(_family_surname_text, surname_id, "").strip_edges();
        if (stem.is_empty()) stem = String::utf8("家族");
        const String origin = String::utf8(settlement_name_for_cell(families.origin_cell[f]).c_str()).strip_edges();
        const String format = col_str(_family_culture_group_naming_formats, culture, "CITY_SURNAME_SUFFIX");
        const String suffix = col_str(_family_culture_group_suffixes, culture, "氏");
        if (origin.is_empty()) {
            if (format == "CITY_SURNAME_SUFFIX" && !suffix.is_empty() && !stem.ends_with(suffix))
                stem += suffix;
            return stem;
        }
        if (format == "CITY_SEPARATOR_SURNAME")
            return origin + col_str(_family_culture_group_separators, culture, "-") + stem;
        if (format == "CITY_SURNAME")
            return origin + stem;
        return origin + stem + suffix;
    };
    const auto format_person = [&](int32_t f, int32_t p) -> String {
        const int32_t surname_id = families.surname_id[f];
        const int32_t culture = families.culture_group_id[f];
        const String surname = col_str(_family_surname_text, surname_id, "").strip_edges();
        const String given = col_str(_person_given_name_text, persons.given_name_id[p], "").strip_edges();
        const String format = col_str(_family_culture_group_naming_formats, culture, "CITY_SURNAME_SUFFIX");
        String base;
        if (format == "CITY_SEPARATOR_SURNAME") {
            String sep = col_str(_family_culture_group_separators, culture, "·");
            if (sep.is_empty()) sep = String::utf8("·");
            if (given.is_empty()) base = surname;
            else if (surname.is_empty()) base = given;
            else base = given + sep + surname;
        } else {
            base = surname + given;
        }
        const uint32_t disambig = persons.name_disambiguator[p];
        return disambig == 0 ? base : base + String::utf8("·") + String::num_int64(int64_t(disambig) + 1);
    };
    const auto person_in_cell = [&](int32_t p, int32_t cell) -> bool {
        int32_t slot = -1;
        if (population_store().valid_handle(persons.cohort_handle[p], slot) &&
                population_store().page_cell[slot / COHORT_PAGE_SIZE] == cell)
            return true;
        const int32_t group = building_index_for_handle(persons.building_handle[p]);
        return group >= 0 && buildings_store().cell[group] == cell;
    };
    const bool family_csr = !_family_indices_dirty &&
        _family_cell_offsets.size() == size_t(_cell_count.get()) + 1u;
    const bool person_csr = !_person_indices_dirty &&
        _person_family_offsets.size() == families.active.size() + 1u;

    Dictionary speakers;
    Dictionary city_names;
    for (int32_t city : focus_cities) {
        if (city < 0 || city >= _cell_count.get()) continue;
        const String cname = String::utf8(settlement_name_for_cell(city).c_str()).strip_edges();
        if (!cname.is_empty()) city_names[city] = cname;
        std::vector<std::tuple<int64_t, int64_t, int32_t>> ranked_families;
        if (family_csr) {
            for (int32_t pos = _family_cell_offsets[city]; pos < _family_cell_offsets[city + 1]; ++pos) {
                const int32_t f = _family_cell_indices[pos];
                if (f < 0 || size_t(f) >= families.active.size() || families.active[f] == 0) continue;
                const uint64_t handle = families.handle_for_index(f);
                ranked_families.emplace_back(-family_population(handle), families.stable_id[f], f);
            }
        } else {
            for (int32_t f = 0; size_t(f) < families.active.size(); ++f) {
                if (families.active[f] == 0 || families.home_cell[f] != city) continue;
                const uint64_t handle = families.handle_for_index(f);
                ranked_families.emplace_back(-family_population(handle), families.stable_id[f], f);
            }
        }
        if (ranked_families.empty()) continue;
        std::sort(ranked_families.begin(), ranked_families.end());

        struct SpeakerRoster {
            int32_t family = -1;
            String family_name;
            std::vector<String> people;
        };
        std::vector<SpeakerRoster> rosters;
        const size_t max_families = std::min<size_t>(ranked_families.size(), 6);
        for (size_t fi = 0; fi < max_families; ++fi) {
            const int32_t f = std::get<2>(ranked_families[fi]);
            const uint64_t handle = families.handle_for_index(f);
            std::vector<std::tuple<int, int, int64_t, int64_t, int32_t>> ranked_people;
            if (person_csr) {
                for (int32_t pos = _person_family_offsets[f]; pos < _person_family_offsets[f + 1]; ++pos) {
                    const int32_t p = _person_family_indices[pos];
                    if (p < 0 || size_t(p) >= persons.active.size() || persons.active[p] == 0) continue;
                    ranked_people.emplace_back(
                        person_in_cell(p, city) ? 0 : 1,
                        (persons.flags[p] & 1u) ? 0 : 1,
                        -persons.family_equity_share_q32[p],
                        persons.stable_id[p],
                        p);
                }
            } else {
                for (int32_t p = 0; size_t(p) < persons.active.size(); ++p) {
                    if (persons.active[p] == 0 || persons.family_handle[p] != handle) continue;
                    ranked_people.emplace_back(
                        person_in_cell(p, city) ? 0 : 1,
                        (persons.flags[p] & 1u) ? 0 : 1,
                        -persons.family_equity_share_q32[p],
                        persons.stable_id[p],
                        p);
                }
            }
            std::sort(ranked_people.begin(), ranked_people.end());
            SpeakerRoster roster;
            roster.family = f;
            roster.family_name = format_family(f);
            for (size_t pi = 0; pi < ranked_people.size() && roster.people.size() < 3; ++pi) {
                const String pname = format_person(f, std::get<4>(ranked_people[pi])).strip_edges();
                if (!pname.is_empty()) roster.people.push_back(pname);
            }
            rosters.push_back(std::move(roster));
        }

        // Round-robin across distinct families first so multiple hints in the same city
        // feature distinct notable figures whenever available.
        Array cell_speakers;
        for (size_t depth = 0; depth < 3 && cell_speakers.size() < 3; ++depth) {
            for (const auto &r : rosters) {
                if (cell_speakers.size() >= 3) break;
                if (depth < r.people.size()) {
                    Dictionary entry;
                    entry["person"] = r.people[depth];
                    if (!r.family_name.is_empty()) entry["family"] = r.family_name;
                    cell_speakers.push_back(entry);
                } else if (depth == 0 && r.people.empty() && !r.family_name.is_empty()) {
                    Dictionary entry;
                    entry["family"] = r.family_name;
                    cell_speakers.push_back(entry);
                }
            }
        }
        if (!cell_speakers.is_empty()) speakers[city] = cell_speakers;
    }
    if (!speakers.is_empty()) out["speakers"] = speakers;
    if (!city_names.is_empty()) out["city_names"] = city_names;

    return out;
}

} // namespace pk
