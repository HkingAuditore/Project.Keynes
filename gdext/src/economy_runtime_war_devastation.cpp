#include "economy_runtime_includes.inc"

#include <algorithm>
#include <cstdint>
#include <limits>
#include <string>
#include <vector>

namespace pk {

namespace {

constexpr int64_t kMinCellPopulationAfterWar = 5;
constexpr int64_t kWarSalvageMaterialPercent = 15;
constexpr int64_t kWarDeathLootCashPercent = 40;

uint64_t devastation_hash(uint64_t seed, uint64_t salt) {
    uint64_t x = seed ^ (salt * 0x9e3779b97f4a7c15ull);
    x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9ull;
    x = (x ^ (x >> 27)) * 0x94d049bb133111ebull;
    return x ^ (x >> 31);
}

int64_t devastation_mul_div_floor(int64_t a, int64_t b, int64_t d) {
    if (a <= 0 || b <= 0 || d <= 0) return 0;
#if defined(_MSC_VER) && !defined(__clang__)
    if (a <= std::numeric_limits<int64_t>::max() / b) return (a * b) / d;
    const unsigned __int64 hi = 0;
    (void)hi;
    // Saturating fallback using double-free long-division split.
    const int64_t q = a / d;
    const int64_t r = a % d;
    const int64_t part1 = q <= std::numeric_limits<int64_t>::max() / b
        ? q * b : std::numeric_limits<int64_t>::max();
    const int64_t part2 = (r <= std::numeric_limits<int64_t>::max() / b)
        ? (r * b) / d : (b / d) * r;
    return part1 > std::numeric_limits<int64_t>::max() - part2
        ? std::numeric_limits<int64_t>::max() : part1 + part2;
#else
    const __int128 q = (static_cast<__int128>(a) * static_cast<__int128>(b)) /
                       static_cast<__int128>(d);
    return q > std::numeric_limits<int64_t>::max()
        ? std::numeric_limits<int64_t>::max() : static_cast<int64_t>(q);
#endif
}

int64_t roll_binomial_count(int64_t count, int32_t bp, uint64_t seed, uint64_t salt) {
    if (count <= 0 || bp <= 0) return 0;
    const int32_t clamped_bp = std::min<int32_t>(bp, 10000);
    const int64_t num = devastation_mul_div_floor(count, clamped_bp, 1);
    const int64_t whole = num / 10000;
    const int64_t rem = num % 10000;
    const uint64_t draw = devastation_hash(seed, salt) % 10000ull;
    const int64_t extra = static_cast<int64_t>(draw) < rem ? 1 : 0;
    return std::min<int64_t>(count, whole + extra);
}

} // namespace

bool NativeEconomyRuntime::apply_military_war_devastation_command(
        const Command &cmd, std::string &error) {
    error.clear();
    const int32_t cell = cmd.i32_0;
    const int64_t attacker_handle = static_cast<int64_t>(cmd.target_handle);
    const int64_t seed_raw = cmd.i64_1;
    int32_t civil_bp = 0, state_bp = 0, pop_bp = 0;
    if (cell < 0 || cell >= _cell_count.get() || seed_raw <= 0 ||
        !EconomyApi::unpack_war_devastation_bp(cmd.i64_0, civil_bp, state_bp, pop_bp)) {
        error = "military_war_devastation_invalid";
        return false;
    }
    const uint64_t seed = static_cast<uint64_t>(seed_raw);
    const bool loot_receiver_valid = _country_runtime != nullptr && attacker_handle > 0 &&
        country_reads().valid_handle(attacker_handle);

    int64_t total_buildings_destroyed = 0;
    int64_t total_civilians_killed = 0;
    int64_t total_loot_cash = 0;
    int64_t total_loot_goods = 0;
    int64_t sat = 0;

    // ------------------------------------------------------------------
    // 1. Building destruction (civil kind 0/1 & state kind 3; protect kind 2)
    // ------------------------------------------------------------------
    if ((civil_bp > 0 || state_bp > 0) &&
        _building_cell_offsets.size() == static_cast<size_t>(_cell_count.get() + 1)) {
        struct GroupRef { int32_t group_id; int32_t type_id; int32_t owner_sig; };
        std::vector<GroupRef> groups;
        const int32_t begin = _building_cell_offsets[cell];
        const int32_t end = _building_cell_offsets[cell + 1];
        for (int32_t g = begin; g < end; ++g) {
            if (buildings_store().group_units[g] <= 0) continue;
            const int32_t type_id = buildings_store().type_id[g];
            if (type_id < 0 || type_id >= static_cast<int32_t>(_building_types.size())) continue;
            const int32_t kind = _building_types[type_id].kind;
            // Service / market anchor buildings (kind == 2) are protected.
            if (kind == 2) continue;
            if (kind != 0 && kind != 1 && kind != 3) continue;
            groups.push_back({g, type_id, buildings_store().owner_signature_id[g]});
        }
        std::sort(groups.begin(), groups.end(), [](const GroupRef &a, const GroupRef &b) {
            if (a.type_id != b.type_id) return a.type_id < b.type_id;
            return a.owner_sig < b.owner_sig;
        });

        std::vector<std::pair<int32_t, int64_t>> salvage_by_good;
        auto add_salvage = [&](int32_t good_id, int64_t qty) {
            if (good_id < 0 || good_id >= market_store().good_count.get() || qty <= 0) return;
            for (auto &entry : salvage_by_good) {
                if (entry.first == good_id) {
                    entry.second = saturating_add(entry.second, qty, sat);
                    return;
                }
            }
            salvage_by_good.emplace_back(good_id, qty);
        };

        bool removed_empty_group = false;
        for (const GroupRef &ref : groups) {
            const int64_t before = buildings_store().group_units[ref.group_id];
            if (before <= 0) continue;
            const BuildingType &type = _building_types[ref.type_id];
            const bool is_state = (type.kind == 3);
            const int32_t bp = is_state ? state_bp : civil_bp;
            if (bp <= 0) continue;
            const uint64_t salt = (static_cast<uint64_t>(ref.type_id) << 32) |
                                  static_cast<uint32_t>(ref.owner_sig) | 0x424c444700000000ull;
            const int64_t remove_count = roll_binomial_count(before, bp, seed, salt);
            if (remove_count <= 0) continue;

            record_annual_event(cell, AnnualMetric::REMOVED, remove_count);
            if (is_state) {
                buildings_store().group_units.write_scalar(ref.group_id, before - remove_count);
                _building_handle_index_clean = false;
            } else {
                remove_civil_units(ref.group_id, remove_count, false);
            }
            if (buildings_store().group_units[ref.group_id] <= 0)
                removed_empty_group = true;
            _structural_touched_cells.push_back(cell);
            total_buildings_destroyed = saturating_add(total_buildings_destroyed, remove_count, sat);

            std::vector<EventLeg> event_legs;
            if (trace_detail_for_cell(cell)) {
                event_legs.push_back({FIELD_BUILDING_COUNT, SUBJECT_BUILDING_GROUP,
                                      ref.owner_sig, ref.type_id, before,
                                      buildings_store().group_units[ref.group_id]});
            }
            trace_append(EVENT_BUILDING_DEMOLISHED, static_cast<int32_t>(Stage::LEDGER_APPLY),
                         cell, SUBJECT_BUILDING_GROUP, ref.owner_sig, ref.type_id, -1,
                         remove_count, before, buildings_store().group_units[ref.group_id],
                         cmd.sequence, event_legs.empty() ? nullptr : &event_legs);

            // Compute 15% material salvage from preferred construction materials.
            if (loot_receiver_valid && type.construction_begin >= 0 && type.construction_count > 0 &&
                type.construction_begin + type.construction_count <=
                    static_cast<int32_t>(_building_construction_goods.size())) {
                for (int32_t gi = 0; gi < type.construction_count; ++gi) {
                    const GoodAmount &mat = _building_construction_goods[type.construction_begin + gi];
                    if (mat.good_id < 0 || mat.quantity <= 0) continue;
                    const int64_t total_mat = devastation_mul_div_floor(mat.quantity, remove_count, 1);
                    const int64_t salvage = devastation_mul_div_floor(
                        total_mat, kWarSalvageMaterialPercent, 100);
                    add_salvage(mat.good_id, salvage);
                }
            }
        }
        if (removed_empty_group) note_building_group_emptied();

        std::sort(salvage_by_good.begin(), salvage_by_good.end());
        for (const auto &[good_id, qty] : salvage_by_good) {
            if (qty <= 0) continue;
            int64_t moved = 0;
            std::string asset_error;
            if (!credit_war_loot_asset(attacker_handle, false, good_id, qty, moved, asset_error)) {
                error = asset_error;
                return false;
            }
            if (moved > 0) {
                total_loot_goods = saturating_add(total_loot_goods, moved, sat);
            }
        }
    }

    // ------------------------------------------------------------------
    // 2. Civilian casualties (non-soldier, non-merchant; keep cell floor >= 5)
    // ------------------------------------------------------------------
    if (pop_bp > 0) {
        struct CohortRef {
            int32_t slot;
            uint64_t handle;
            int32_t signature;
            int64_t pop;
            int64_t dead = 0;
            uint64_t remainder = 0;
        };
        std::vector<CohortRef> eligible;
        int64_t total_cell_pop = 0;
        int64_t eligible_pop = 0;
        int32_t largest_other_slot = -1;
        int64_t largest_other_pop = -1;

        for (size_t s = 0; s < population_store().active.size(); ++s) {
            if (!population_store().active[s]) continue;
            const int32_t slot = static_cast<int32_t>(s);
            if (population_store().page_cell[s / COHORT_PAGE_SIZE] != cell) continue;
            const int64_t pop = std::max<int64_t>(0, population_store().population[s]);
            if (pop <= 0) continue;
            total_cell_pop = saturating_add(total_cell_pop, pop, sat);
            const uint32_t sig = population_store().signature_id[s];
            const int32_t prof = sig < _signatures.size() ? _signatures[sig].profession_id : -1;
            const bool is_soldier = (prof == _soldier_profession_id && _soldier_profession_id >= 0);
            const bool is_merchant = is_merchant_slot(slot);
            if (!is_soldier && !is_merchant) {
                eligible.push_back({slot, population_store().handle_for_slot(slot),
                                    static_cast<int32_t>(sig), pop});
                eligible_pop = saturating_add(eligible_pop, pop, sat);
            } else if (pop > largest_other_pop) {
                largest_other_pop = pop;
                largest_other_slot = slot;
            }
        }

        const int64_t max_killable = std::max<int64_t>(0, total_cell_pop - kMinCellPopulationAfterWar);
        const int64_t want_dead = std::min<int64_t>(
            std::min<int64_t>(max_killable, eligible_pop),
            roll_binomial_count(eligible_pop, pop_bp, seed, 0x434956494c49414eull));

        if (want_dead > 0 && eligible_pop > 0 && !eligible.empty()) {
            std::sort(eligible.begin(), eligible.end(), [](const CohortRef &a, const CohortRef &b) {
                if (a.signature != b.signature) return a.signature < b.signature;
                return a.handle < b.handle;
            });

            int64_t left = want_dead;
            for (CohortRef &row : eligible) {
                row.dead = devastation_mul_div_floor(row.pop, want_dead, eligible_pop);
                const uint64_t rem = static_cast<uint64_t>(row.pop) * static_cast<uint64_t>(want_dead) -
                                     static_cast<uint64_t>(row.dead) * static_cast<uint64_t>(eligible_pop);
                row.remainder = rem;
                left -= row.dead;
            }
            std::sort(eligible.begin(), eligible.end(), [](const CohortRef &a, const CohortRef &b) {
                if (a.remainder != b.remainder) return a.remainder > b.remainder;
                return a.handle < b.handle;
            });
            for (CohortRef &row : eligible) {
                if (left <= 0) break;
                if (row.dead < row.pop) {
                    ++row.dead;
                    --left;
                }
            }

            // Pick a surviving cohort to inherit any unlooted cash if one cohort hits 0.
            int32_t survivor_slot = largest_other_slot;
            int64_t survivor_pop = largest_other_pop;
            for (const CohortRef &row : eligible) {
                const int64_t after = row.pop - row.dead;
                if (after > survivor_pop) {
                    survivor_pop = after;
                    survivor_slot = row.slot;
                }
            }

            for (const CohortRef &row : eligible) {
                if (row.dead <= 0) continue;
                const int32_t slot = row.slot;
                const int64_t before = population_store().population[slot];
                const int64_t dead = std::min<int64_t>(row.dead, before);
                if (dead <= 0) continue;
                const int64_t after = before - dead;

                audit_touch_population_lane(slot);
                touch_accounting_slot(slot);

                // Deceased cash share: 40% looted to attacker treasury, 60% stays in cell.
                const int64_t funds_before = std::max<int64_t>(0, population_store().funds[slot]);
                const int64_t dead_funds = (dead == before)
                    ? funds_before
                    : devastation_mul_div_floor(funds_before, dead, before);
                const int64_t want_loot = devastation_mul_div_floor(
                    dead_funds, kWarDeathLootCashPercent, 100);
                int64_t loot_moved = 0;
                if (loot_receiver_valid && want_loot > 0) {
                    std::string asset_error;
                    if (!credit_war_loot_asset(attacker_handle, true, -1, want_loot, loot_moved, asset_error)) {
                        error = asset_error;
                        return false;
                    }
                    if (loot_moved > 0) {
                        // Neutralize the synthetic mint so net money delta is strictly 0.
                        _explicit_money_mint = saturating_sub(
                            _explicit_money_mint, loot_moved, _saturation_count);
                        const int64_t cur_funds = population_store().funds[slot];
                        population_store().funds.write_scalar(
                            slot, cur_funds - loot_moved, market_mutation_sink());
                        population_store().epoch_expense.write_scalar(
                            slot, population_store().epoch_expense[slot] + loot_moved,
                            market_mutation_sink());
                        total_loot_cash = saturating_add(total_loot_cash, loot_moved, sat);
                    }
                }
                if (after == 0 && survivor_slot >= 0 && survivor_slot != slot) {
                    const int64_t remaining_funds = std::max<int64_t>(0, population_store().funds[slot]);
                    if (remaining_funds > 0) {
                        audit_touch_population_lane(survivor_slot);
                        touch_accounting_slot(survivor_slot);
                        population_store().funds.write_scalar(slot, 0, market_mutation_sink());
                        population_store().funds.write_scalar(
                            survivor_slot,
                            saturating_add(population_store().funds[survivor_slot],
                                           remaining_funds, _saturation_count),
                            market_mutation_sink());
                    }
                }

                population_store().population.write_scalar(slot, after, market_mutation_sink());
                population_store().owner_employed.write_scalar(
                    slot, std::clamp<int64_t>(population_store().owner_employed[slot], 0, after),
                    market_mutation_sink());
                population_store().employee_employed.write_scalar(
                    slot, std::clamp<int64_t>(population_store().employee_employed[slot], 0,
                                              after - population_store().owner_employed[slot]),
                    market_mutation_sink());
                _external_population_delta = saturating_sub(
                    _external_population_delta, dead, _saturation_count);
                if (static_cast<size_t>(cell) < _cell_deaths.size()) {
                    _cell_deaths[static_cast<size_t>(cell)] = saturating_add(
                        _cell_deaths[static_cast<size_t>(cell)], dead, _saturation_count);
                }
                _structural_touched_cells.push_back(cell);
                total_civilians_killed = saturating_add(total_civilians_killed, dead, sat);

                if (after == 0) {
                    _structural_commands.push_back({0, slot, cell, row.signature, 0, 0, cmd.sequence});
                }
            }
        }
    }

    if (!_epoch_active && (total_civilians_killed > 0 || total_loot_cash > 0 || total_loot_goods > 0)) {
        _opening_audit_force_full = true;
    }

    record_war_devastation_receipt(cmd.sequence, total_buildings_destroyed,
                                   total_civilians_killed, total_loot_cash, total_loot_goods);
    return true;
}

} // namespace pk
