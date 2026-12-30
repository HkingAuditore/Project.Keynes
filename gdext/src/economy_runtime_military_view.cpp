// NativeEconomyRuntime military read view (owner: military bridge B).
//
// Narrow, allocation-free reads used by world_ext_military.cpp to build
// MilitaryWorldDigest. Everything here is read-only: the military bridge never
// mutates Economy state through this surface, because every Economy change it
// needs is expressed as a command batch (contract §0.2).
//
// The declarations live in one contiguous delimited block at the end of
// NativeEconomyRuntime's public section in economy_runtime.h.

#include "economy_runtime.h"
#include "country_api.h"

#include <algorithm>
#include <cstdint>
#include <limits>
#include <string>

namespace pk {

namespace {

// The merchant operating floor is 12.5% of a market's stock (design §9.3); the
// military "sellable" lane excludes it exactly like the research and
// procurement lanes do.
constexpr int64_t MILITARY_VIEW_MERCHANT_FLOOR_Q16 = 8192;

// Ration needs are supplied in kind by Military, so the wage basis excludes
// them (design §9.6). These are the same authored need ids the catalog compiler
// reads for the ration candidate table.
const char *const MILITARY_VIEW_RATION_NEEDS[2] = {"staple_food", "protein"};

int64_t military_view_floor(int64_t stock) {
    return (stock * MILITARY_VIEW_MERCHANT_FLOOR_Q16) /
        NativeEconomyRuntime::Q16_ONE;
}

} // namespace

int32_t NativeEconomyRuntime::military_soldier_profession() {
    if (_soldier_profession_id < 0) {
        for (size_t p = 0; p < _profession_ids.size(); ++p) {
            if (_profession_ids[p] == "soldier") {
                _soldier_profession_id = static_cast<int32_t>(p);
                break;
            }
        }
    }
    return _soldier_profession_id;
}

void NativeEconomyRuntime::military_read_fiscal_view(EconomyMilitaryCellView &out) const {
    out.fiscal_handles.clear();
    out.tax_received.clear();
    if (!_bootstrapped) return;
    out.fiscal_handles.assign(_epoch_country_handles.begin(), _epoch_country_handles.end());
    out.tax_received.assign(out.fiscal_handles.size(), 0);
    constexpr size_t kinds = CountryApi::TAX_KIND_COUNT;
    for (size_t slot = 0; slot < out.fiscal_handles.size(); ++slot) {
        auto &total = out.tax_received[slot];
        for (size_t kind = 0; kind < kinds; ++kind) {
            const size_t lane = slot * kinds + kind;
            if (lane >= _fiscal_cumulative_collected.size()) break;
            total += std::clamp<int64_t>(_fiscal_cumulative_collected[lane], 0, INT64_MAX - total);
        }
    }
}

void NativeEconomyRuntime::military_read_cell_view(
        EconomyMilitaryCellView &out, int32_t good_count) const {
    (void)good_count;  // reserved: per-good head lanes are not needed by v1
    const int32_t cells = std::max(0, cell_count());
    const size_t want = static_cast<size_t>(cells);
    out.population.assign(want, 0);
    out.unemployed.assign(want, 0);
    out.soldiers.assign(want, 0);
    out.has_merchant.assign(want, 0);
    if (!_bootstrapped || cells <= 0) return;
    const int32_t soldier_profession = _soldier_profession_id;
    const int32_t unemployed_profession = _unemployed_profession_id;
    const int32_t merchant_profession = _merchant_profession_id;
    // Dense (profession, ethnicity) -> signature table read backwards: one
    // signature only ever belongs to one profession, so a signature-id indexed
    // lane built once per call is the cheapest lookup for the cohort walk.
    const size_t n_eth = _ethnicity_ids.size();
    const size_t n_prof = _profession_ids.size();
    _military_signature_profession.assign(_signatures.size(), -1);
    for (size_t p = 0; p < n_prof; ++p) {
        for (size_t e = 0; e < n_eth; ++e) {
            const int32_t signature = signature_for_profession_ethnicity(
                static_cast<int32_t>(p), static_cast<int32_t>(e));
            if (signature >= 0 &&
                static_cast<size_t>(signature) < _military_signature_profession.size())
                _military_signature_profession[static_cast<size_t>(signature)] =
                    static_cast<int32_t>(p);
        }
    }
    const std::vector<int32_t> &signature_profession = _military_signature_profession;

    const RuntimeEconomyPopulationStore &pop = population_store();
    for (size_t slot = 0; slot < pop.active.size(); ++slot) {
        if (pop.active[slot] == 0) continue;
        const int64_t people = std::max<int64_t>(0, pop.population[slot]);
        if (people <= 0) continue;
        const int32_t cell =
            pop.page_cell[slot / RuntimeEconomyPopulationStore::COHORT_PAGE_SIZE];
        if (cell < 0 || cell >= cells) continue;
        const size_t lane = static_cast<size_t>(cell);
        out.population[lane] += people;
        const uint32_t signature = pop.signature_id[slot];
        const int32_t profession = signature < signature_profession.size()
            ? signature_profession[signature] : -1;
        if (profession < 0) continue;
        if (profession == soldier_profession)
            out.soldiers[lane] += people;
        else if (profession == unemployed_profession)
            out.unemployed[lane] += people;
        if (profession == merchant_profession) out.has_merchant[lane] = 1;
    }
    // A market whose primary merchant lane exists is a live market even when no
    // merchant cohort is currently resident (the merchant may be a lane on the
    // market rather than a cell cohort).
    const MarketStore &market = market_store();
    out.pickup_market_anchor.clear();
    if (national_market()) {
        out.pickup_market_anchor.assign(want, -1);
        for (size_t c = 0; c < want && c < market.cell_to_market.size(); ++c)
            if (out.has_merchant[c]) out.pickup_market_anchor[c] = market_anchor_cell(market.cell_to_market[c]);
        return;
    }
    for (size_t cell = 0; cell < _merchant_primary_slot.size() && cell < want; ++cell) {
        if (_merchant_primary_slot[cell] >= 0) out.has_merchant[cell] = 1;
    }
    const int32_t mcount = market.market_count.get();
    for (int32_t m = 0; m < mcount; ++m) {
        if (!market_has_living_merchant(m)) continue;
        const int32_t anchor = market_anchor_cell(m);
        if (anchor >= 0 && anchor < cells) out.has_merchant[static_cast<size_t>(anchor)] = 1;
    }
    (void)good_count;
}

bool NativeEconomyRuntime::military_read_state_buildings(
        std::vector<int32_t> &out_cells,
        std::vector<int32_t> &out_type_ids,
        std::vector<int32_t> &out_state_roles,
        std::vector<int64_t> &out_units) const {
    out_cells.clear();
    out_type_ids.clear();
    out_state_roles.clear();
    out_units.clear();
    // An empty answer and "no state buildings" look identical to the caller,
    // so the two cases have to be separated here: a runtime that has not
    // bootstrapped, or a save/restore mid-flight, is not an empty ledger.
    if (!_bootstrapped) return false;
    if (_save.active || _restore.active) return false;
    // One pass over the committed building groups. Groups are the ledger of
    // record for every kind; only kind 3 (state) rows are military buildings,
    // and a group whose units already reached 0 is "demolished but not yet
    // pruned" - it must not read as a standing building, so it is skipped
    // instead of reported with 0 units (the caller would otherwise create a
    // barracks at tier 0 that does not exist).
    // Read the type column first. Binding the entire building row for
    // civilian lots touches dozens of columns that this digest never uses.
    const auto &rows = buildings_store();
    const size_t groups = rows.cell.size();
    for (size_t row = 0; row < groups; ++row) {
        const int32_t type_id = rows.type_id[row];
        if (type_id < 0 || static_cast<size_t>(type_id) >= _building_types.size()) continue;
        const BuildingType &type = _building_types[static_cast<size_t>(type_id)];
        if (type.kind != 3) continue;
        const int64_t units = rows.group_units[row];
        if (units <= 0) continue;
        out_cells.push_back(rows.cell[row]);
        out_type_ids.push_back(type_id);
        out_state_roles.push_back(type.state_role);
        out_units.push_back(units);
    }
    return true;
}

void NativeEconomyRuntime::military_read_markets(
        const std::vector<int32_t> &goods, std::vector<int32_t> &out_cells,
        std::vector<int32_t> &out_goods, std::vector<int64_t> &out_sellable,
        std::vector<int64_t> &out_price, std::vector<uint8_t> &out_stocked) const {
    out_cells.clear();
    out_goods.clear();
    out_sellable.clear();
    out_price.clear();
    out_stocked.clear();
    const MarketStore &market = market_store();
    const int32_t markets = market.market_count.get();
    if (goods.empty() || markets <= 0) return;

    // Merchant liveness and the anchor are shared by all goods in this
    // committed read. Rebuild on each capture, including a same-day refresh.
    struct LiveMarket { int32_t index, cell; };
    std::vector<LiveMarket> live;
    for (int32_t m = 0; m < markets; ++m) {
        if (!market_has_living_merchant(m)) continue;
        const int32_t cell = market_anchor_cell(m);
        if (cell >= 0 && cell < cell_count()) live.push_back({m, cell});
    }
    if (live.empty()) return;

    const int32_t good_count = market.good_count.get();
    for (const int32_t good : goods) {
        if (good < 0 || good >= good_count) continue;
        for (const auto &entry : live) {
            const size_t index = static_cast<size_t>(market.index(entry.index, good));
            if (index >= market.stock.size() || index >= market.price.size()) continue;
            const int64_t stock = std::max<int64_t>(0, market.stock[index]);
            const int64_t sellable = std::max<int64_t>(0, stock - military_view_floor(stock));
            if (sellable <= 0 && !good_available(entry.cell, good, false)) continue;
            out_cells.push_back(entry.cell);
            out_goods.push_back(good);
            out_sellable.push_back(sellable);
            out_price.push_back(std::max<int64_t>(0, market.price[index]));
            out_stocked.push_back(stock > 0);
        }
    }
}

void NativeEconomyRuntime::military_read_equipment_production(
        const std::vector<int32_t> &cells, const std::vector<uint8_t> &equipment,
        std::vector<uint8_t> &out) const {
    out.assign(cells.size() * equipment.size(), 0);
    for (const BuildingType &type : _building_types) {
        const int32_t type_id = static_cast<int32_t>(&type - _building_types.data());
        for (int32_t col = 0; col < type.output_count; ++col) {
            const auto &output = _building_outputs[type.output_begin + col];
            const int32_t good = output.good_id;
            if (good < 0 || static_cast<size_t>(good) >= equipment.size() ||
                !equipment[good] || output.quantity <= 0)
                continue;
            for (size_t slot = 0; slot < cells.size(); ++slot) {
                auto &available = out[slot * equipment.size() + good];
                if (available || cells[slot] < 0) continue;
                available = good_production_available(cells[slot], good, false) &&
                    building_available(cells[slot], type_id, false);
            }
        }
    }
}

int64_t NativeEconomyRuntime::military_soldier_living_cost(
        int32_t country_slot) const {
    (void)country_slot;  // the soldier plan is country independent in v1
    // Resolve the cached profession through the same lazy initializer used by
    // the other military view helpers.  This method is called directly by the
    // military digest during wage planning, before `military_read_cell_view`
    // is guaranteed to have initialized the cache.  Reading the raw member
    // here leaves it at -1 on a fresh runtime and silently makes AUTO wages 0.
    const int32_t soldier_profession = const_cast<NativeEconomyRuntime *>(this)
        ->military_soldier_profession();
    if (soldier_profession < 0) return 0;
    // Soldier cohorts exist per (soldier, ethnicity); the plan is identical for
    // every ethnicity, so the first resolvable signature is representative.
    const int32_t signature = military_signature_for(soldier_profession, 0);
    if (signature < 0 || static_cast<size_t>(signature) >= _signatures.size()) return 0;
    const int32_t plan_id = _signatures[static_cast<size_t>(signature)].plan_id;
    if (plan_id < 0 || static_cast<size_t>(plan_id) >= _plans.size()) return 0;
    const Plan &plan = _plans[static_cast<size_t>(plan_id)];
    int64_t total = 0;
    for (int32_t k = 0; k < plan.need_count; ++k) {
        const int32_t need_index = plan.need_begin + k;
        if (need_index < 0 || static_cast<size_t>(need_index) >= _needs.size()) continue;
        const Need &need = _needs[static_cast<size_t>(need_index)];
        if (need.stable_id >= 0 &&
            static_cast<size_t>(need.stable_id) < _need_ids.size()) {
            const std::string &need_id = _need_ids[static_cast<size_t>(need.stable_id)];
            if (need_id == MILITARY_VIEW_RATION_NEEDS[0] ||
                need_id == MILITARY_VIEW_RATION_NEEDS[1])
                continue;  // supplied in kind from the military ration stock
        }
        if (need.living_cost_weight_q16 <= 0) continue;
        // Cheapest reachable variant: a household under wage pressure
        // substitutes down, so the wage basis has to reflect that price and not
        // the preferred one.
        int64_t need_cost = 0;
        for (int32_t v = 0; v < need.variant_count; ++v) {
            const int32_t variant_index = need.variant_begin + v;
            if (variant_index < 0 ||
                static_cast<size_t>(variant_index) >= _variants.size()) continue;
            const VariantChoice &variant =
                _variants[static_cast<size_t>(variant_index)];
            int64_t component_cost = 0;
            for (int32_t c = 0; c < variant.component_count; ++c) {
                const int32_t component_index = variant.component_begin + c;
                if (component_index < 0 ||
                    static_cast<size_t>(component_index) >= _components.size()) continue;
                const NeedComponent &component =
                    _components[static_cast<size_t>(component_index)];
                component_cost += (component.qty_per_need *
                    variant.reference_unit_price) / GOODS_SCALE;
            }
            if (component_cost <= 0) continue;
            if (need_cost == 0 || component_cost < need_cost) need_cost = component_cost;
        }
        if (need_cost <= 0) continue;
        total += (need.base_qty_per_person * need_cost) / GOODS_SCALE;
    }
    return total;
}

uint64_t NativeEconomyRuntime::military_cohort_handle(
        int32_t cell, int32_t signature) const {
    if (cell < 0 || cell >= cell_count() || signature < 0) return 0;
    const int32_t slot = population_store().find_signature(
        cell, static_cast<uint32_t>(signature));
    if (slot < 0 || population_store().active[slot] == 0) return 0;
    return population_store().handle_for_slot(slot);
}

uint64_t NativeEconomyRuntime::military_cohort_handle_any_ethnicity(
        int32_t cell, int32_t profession_id) const {
    if (cell < 0 || cell >= cell_count() || profession_id < 0) return 0;
    const int32_t ethnicity_count = static_cast<int32_t>(_ethnicity_ids.size());
    for (int32_t e = 0; e < ethnicity_count; ++e) {
        const int32_t signature = signature_for_profession_ethnicity(profession_id, e);
        if (signature < 0) continue;
        const int32_t slot = population_store().find_signature(
            cell, static_cast<uint32_t>(signature));
        if (slot >= 0 && population_store().active[slot] != 0 &&
            std::max<int64_t>(0, population_store().population[slot]) > 0)
            return population_store().handle_for_slot(slot);
    }
    return 0;
}

uint64_t NativeEconomyRuntime::military_cohort_handle_from_professions(
        int32_t cell, const int32_t *professions, int32_t count) const {
    if (cell < 0 || cell >= cell_count() || professions == nullptr || count <= 0) return 0;
    const int32_t n_prof = static_cast<int32_t>(_profession_ids.size());
    const int32_t n_eth = static_cast<int32_t>(_ethnicity_ids.size());
    for (int32_t i = 0; i < count; ++i) {
        const int32_t profession = professions[i];
        if (profession < 0 || profession >= n_prof) continue;
        for (int32_t e = 0; e < n_eth; ++e) {
            const int32_t signature = signature_for_profession_ethnicity(profession, e);
            if (signature < 0) continue;
            const int32_t slot = population_store().find_signature(
                cell, static_cast<uint32_t>(signature));
            if (slot >= 0 && population_store().active[slot] != 0 &&
                std::max<int64_t>(0, population_store().population[slot]) > 0)
                return population_store().handle_for_slot(slot);
        }
    }
    return 0;
}

int32_t NativeEconomyRuntime::military_cohort_signature(uint64_t handle) const {
    int32_t slot = -1;
    if (handle == 0 || !population_store().valid_handle(handle, slot)) return -1;
    return static_cast<int32_t>(population_store().signature_id[static_cast<size_t>(slot)]);
}
int32_t NativeEconomyRuntime::military_cohort_ethnicity(uint64_t handle) const {
    int32_t slot = -1;
    if (handle == 0 || !population_store().valid_handle(handle, slot)) return -1;
    const uint32_t signature = population_store().signature_id[static_cast<size_t>(slot)];
    if (static_cast<size_t>(signature) >= _signatures.size()) return -1;
    return _signatures[static_cast<size_t>(signature)].ethnicity_id;
}

int32_t NativeEconomyRuntime::military_signature_for_cell_ethnicity(
        int32_t cell, int32_t profession) const {
    if (cell < 0 || cell >= cell_count() || profession < 0) return -1;
    const int32_t n_eth = static_cast<int32_t>(_ethnicity_ids.size());
    // Prefer the ethnicity the profession already has in this cell, so the move
    // never invents a lane or shifts people into another ethnicity.
    for (int32_t e = 0; e < n_eth; ++e) {
        const int32_t signature = signature_for_profession_ethnicity(profession, e);
        if (signature < 0) continue;
        const int32_t slot = population_store().find_signature(
            cell, static_cast<uint32_t>(signature));
        if (slot >= 0 && population_store().active[slot] != 0 &&
            population_store().population[slot] > 0)
            return signature;
    }
    // Otherwise adopt the ethnicity of somebody already living in the cell.
    const std::vector<int32_t> &signature_profession = _military_signature_profession;
    const RuntimeEconomyPopulationStore &pop = population_store();
    for (size_t slot = 0; slot < pop.active.size(); ++slot) {
        if (pop.active[slot] == 0 || pop.population[slot] <= 0) continue;
        if (pop.page_cell[slot / RuntimeEconomyPopulationStore::COHORT_PAGE_SIZE] != cell) continue;
        const uint32_t signature = pop.signature_id[slot];
        if (signature >= _signatures.size()) continue;
        const int32_t ethnicity = _signatures[signature].ethnicity_id;
        if (ethnicity < 0) continue;
        const int32_t resolved = signature_for_profession_ethnicity(profession, ethnicity);
        if (resolved >= 0) return resolved;
    }
    (void)signature_profession;
    return signature_for_profession_ethnicity(profession, 0);
}
int64_t NativeEconomyRuntime::military_soldier_heads(int32_t cell) const {
    const int32_t soldier_profession = _soldier_profession_id;
    if (cell < 0 || cell >= cell_count() || soldier_profession < 0) return 0;
    const int32_t n_eth = static_cast<int32_t>(_ethnicity_ids.size());
    int64_t total = 0;
    for (int32_t e = 0; e < n_eth; ++e) {
        const int32_t signature = signature_for_profession_ethnicity(soldier_profession, e);
        if (signature < 0) continue;
        const int32_t slot = population_store().find_signature(
            cell, static_cast<uint32_t>(signature));
        if (slot < 0 || population_store().active[slot] == 0) continue;
        total += std::max<int64_t>(0, population_store().population[slot]);
    }
    return total;
}

int64_t NativeEconomyRuntime::military_collect_cash(int64_t country_handle,
                                                    int64_t amount) {
    if (country_handle == 0 || amount <= 0) return 0;
    if (_country_runtime == nullptr || !country_reads().economy_available()) return 0;
    // Preserve reserve then collect; this notification does not choose a payee.
    auto port = country_api::fiscal_return_port(*_country_runtime);
    const int64_t reserved = port.resolve_cash(port.reserve_intent(country_handle, amount, -1, -1));
    if (reserved <= 0) return 0;
    return port.resolve_cash(port.collect_intent(country_handle, reserved, -1, -1));
}

void NativeEconomyRuntime::record_personnel_receipt(int64_t request, int32_t opcode,
        int64_t actual, int64_t limit, int32_t fragments) {
    Command result;
    result.opcode = COMMAND_MILITARY_CONVERSION_RECEIPT;
    result.sequence = request;
    result.effective_day = _epoch_active ? _sample_day : std::max<int64_t>(0, _current_day.get());
    result.i32_0 = opcode;
    result.i32_1 = fragments;
    result.i64_0 = actual;
    result.i64_1 = limit;
    _pending_commands.push_back(result);
}

void NativeEconomyRuntime::record_war_devastation_receipt(int64_t request,
        int64_t buildings_destroyed, int64_t civilians_killed,
        int64_t loot_cash, int64_t loot_goods) {
    if (request <= 0) return;
    const int64_t day = _epoch_active ? _sample_day : std::max<int64_t>(0, _current_day.get());
    Command row0;
    row0.opcode = COMMAND_MILITARY_DEVASTATION_RECEIPT;
    row0.sequence = request;
    row0.effective_day = day;
    row0.i32_0 = 0;
    row0.i32_1 = 0;
    row0.i64_0 = std::max<int64_t>(0, buildings_destroyed);
    row0.i64_1 = std::max<int64_t>(0, civilians_killed);
    _pending_commands.push_back(row0);
    Command row1;
    row1.opcode = COMMAND_MILITARY_DEVASTATION_RECEIPT;
    row1.sequence = request;
    row1.effective_day = day;
    row1.i32_0 = 1;
    row1.i32_1 = 0;
    row1.i64_0 = std::max<int64_t>(0, loot_cash);
    row1.i64_1 = std::max<int64_t>(0, loot_goods);
    _pending_commands.push_back(row1);
}

bool NativeEconomyRuntime::military_war_devastation_receipt(int64_t request,
        int64_t &buildings_destroyed, int64_t &civilians_killed,
        int64_t &loot_cash, int64_t &loot_goods) const {
    bool found0 = false, found1 = false;
    int64_t b = 0, c = 0, lc = 0, lg = 0;
    const int64_t committed = _last_committed_day.get();
    for (const Command &row : _pending_commands) {
        if (row.opcode != COMMAND_MILITARY_DEVASTATION_RECEIPT || row.sequence != request ||
            row.effective_day > committed) continue;
        if (row.i32_0 == 0) {
            b = row.i64_0;
            c = row.i64_1;
            found0 = true;
        } else if (row.i32_0 == 1) {
            lc = row.i64_0;
            lg = row.i64_1;
            found1 = true;
        }
    }
    if (!found0 || !found1) return false;
    buildings_destroyed = b;
    civilians_killed = c;
    loot_cash = lc;
    loot_goods = lg;
    return true;
}

bool NativeEconomyRuntime::military_personnel_receipt(int64_t request, int32_t opcode, int64_t &heads) const {
    for (const Command &row : _pending_commands) {
        if (row.opcode == COMMAND_MILITARY_CONVERSION_RECEIPT && row.sequence == request &&
            row.i32_0 == opcode && row.i32_1 == 0 && row.effective_day <= _last_committed_day.get()) {
            heads = row.i64_0;
            return true;
        }
    }
    return false;
}

bool NativeEconomyRuntime::military_purchase_receipt(int64_t sequence, int64_t &quantity, int64_t &cash) const {
    for (const Command &row : _pending_commands) {
        if (row.opcode == COMMAND_MILITARY_PURCHASE_RECEIPT && row.sequence == sequence &&
            !(row.i32_0 == -1 && row.i32_1 == -1) &&
            row.effective_day <= _last_committed_day.get()) {
            quantity = row.i64_0; cash = row.i64_1; return true;
        }
    }
    return false;
}

int32_t NativeEconomyRuntime::military_market_for_cell(int32_t cell) const {
    const MarketStore &market = market_store();
    if (cell < 0 || static_cast<size_t>(cell) >= market.cell_to_market.size())
        return -1;
    const int32_t index = market.cell_to_market[static_cast<size_t>(cell)];
    return (index >= 0 && index < market.market_count.get()) ? index : -1;
}

bool NativeEconomyRuntime::military_command_window_open() const {
    return _bootstrapped && !_epoch_active && !_save.active && !_restore.active &&
        !_fatal;
}

int32_t NativeEconomyRuntime::military_queued_commands_through(int64_t day) const {
    int32_t count = 0;
    for (const Command &command : _pending_commands) {
        if (command.opcode != COMMAND_MILITARY_PROCUREMENT_DEMAND && command.opcode != COMMAND_MILITARY_PURCHASE_RECEIPT &&
            command.opcode != COMMAND_MILITARY_CONVERSION_RECEIPT &&
            command.opcode != COMMAND_MILITARY_DEVASTATION_RECEIPT &&
            command.effective_day <= day) ++count;
    }
    return count;
}

} // namespace pk
