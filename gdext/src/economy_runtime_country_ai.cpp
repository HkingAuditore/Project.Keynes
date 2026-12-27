#include "economy_runtime.h"
#include "economy_cost_probe.h"
#include "runtime_switch_registry.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include "country_api.h"
#include "country_ai_core.h"
#include "economy_hash.h"
#include "runtime_economy_family_side_tables.h"

#include <algorithm>
#include <limits>
#include <tuple>
#include <unordered_map>
#include <vector>

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/variant.hpp>

namespace pk {

using namespace godot;

struct CountryAiShared {
    std::mutex mutex;
    std::shared_ptr<const CountryAiEconomyDigest> digest;
    std::shared_ptr<const std::vector<CountryAiFamilyPreferenceRow>> family_preferences;
    std::vector<CountryAiColonizationIntent> colonization_inbox;
    std::vector<NativeEconomyRuntime::CountryAiColonizationStat> colonization_stats; // sorted by handle
    // Kept by the economy executor until same-epoch settlement, keyed by submit order.
    std::unordered_map<uint64_t, std::vector<int32_t>> expedition_visible_cells;
    int64_t receipt_cursor = 0; // last colonization receipt_id scanned
    uint64_t digest_revision = 0;
};

NativeEconomyRuntime::NativeEconomyRuntime()
    : _country_ai(std::make_unique<CountryAiShared>()) {
    register_builtin_formulas();
    trade_orders_store().clear();
}

NativeEconomyRuntime::~NativeEconomyRuntime() = default;

void NativeEconomyRuntime::reset_country_ai_pending() {
    import_country_ai_pending({}, {}, 0);
    restore_country_ai_digest(nullptr);
    _country_ai->expedition_visible_cells.clear();
}

std::shared_ptr<const CountryAiEconomyDigest> NativeEconomyRuntime::country_ai_digest() const {
    std::lock_guard<std::mutex> lock(_country_ai->mutex);
    return _country_ai->digest;
}

void NativeEconomyRuntime::restore_country_ai_digest(
        std::shared_ptr<const CountryAiEconomyDigest> digest) {
    std::lock_guard<std::mutex> lock(_country_ai->mutex);
    _country_ai->digest_revision = digest ? digest->revision : 0;
    _country_ai->digest = std::move(digest);
}

void NativeEconomyRuntime::set_country_ai_family_preferences(
        std::vector<CountryAiFamilyPreferenceRow> rows) {
    std::sort(rows.begin(), rows.end(), [](const auto &l, const auto &r) {
        return l.country_handle < r.country_handle;
    });
    auto frozen = rows.empty() ? nullptr
        : std::make_shared<const std::vector<CountryAiFamilyPreferenceRow>>(std::move(rows));
    std::lock_guard<std::mutex> lock(_country_ai->mutex);
    _country_ai->family_preferences = std::move(frozen);
}

int32_t NativeEconomyRuntime::country_ai_output_factor_q16(uint64_t country_handle) const {
    if (country_handle == 0 || !_country_ai) return Q16_ONE;
    decltype(_country_ai->family_preferences) prefs;
    {
        std::lock_guard<std::mutex> lock(_country_ai->mutex);
        prefs = _country_ai->family_preferences;
    }
    if (!prefs || prefs->empty()) return Q16_ONE;
    const auto it = std::lower_bound(prefs->begin(), prefs->end(), country_handle,
        [](const auto &r, uint64_t h) {
            return r.country_handle < h;
        });
    if (it == prefs->end() || it->country_handle != country_handle) return Q16_ONE;
    return std::clamp<int32_t>(it->production_output_factor_q16, Q16_ONE, Q16_ONE * 10);
}

void NativeEconomyRuntime::queue_country_ai_colonization(
        std::vector<CountryAiColonizationIntent> intents) {
    if (intents.empty()) return;
    std::lock_guard<std::mutex> lock(_country_ai->mutex);
    for (CountryAiColonizationIntent &intent : intents)
        _country_ai->colonization_inbox.push_back(std::move(intent));
}

void NativeEconomyRuntime::queue_research_procurement_policy(
        uint64_t country_handle, int32_t research_share_bp,
        int64_t effective_day, int64_t sequence) {
    PendingProcurementUpdate update;
    update.kind = 1;
    update.country_handle = country_handle;
    update.flag = true;
    update.treasury_share_bp = 10000;
    update.research_share_bp = std::clamp(research_share_bp, 0, 10000);
    update.effective_day = std::max<int64_t>(0, effective_day);
    update.sequence = sequence;
    std::lock_guard<std::mutex> lock(_procurement_inbox->mutex);
    update.order = _procurement_inbox->next_order++;
    _procurement_inbox->updates.push_back(std::move(update));
}

void NativeEconomyRuntime::export_country_ai_pending(
        std::vector<CountryAiColonizationIntent> &intents,
        std::vector<CountryAiColonizationStat> &stats,
        int64_t &receipt_cursor) const {
    std::lock_guard<std::mutex> lock(_country_ai->mutex);
    intents = _country_ai->colonization_inbox;
    stats = _country_ai->colonization_stats;
    receipt_cursor = _country_ai->receipt_cursor;
}

void NativeEconomyRuntime::import_country_ai_pending(
        std::vector<CountryAiColonizationIntent> intents,
        std::vector<CountryAiColonizationStat> stats,
        int64_t receipt_cursor) {
    std::sort(stats.begin(), stats.end(), [](const auto &l, const auto &r) {
        return l.country_handle < r.country_handle;
    });
    std::lock_guard<std::mutex> lock(_country_ai->mutex);
    _country_ai->colonization_inbox = std::move(intents);
    _country_ai->colonization_stats = std::move(stats);
    _country_ai->receipt_cursor = receipt_cursor;
}

namespace {

void fill_colonization_visibility(std::vector<uint8_t> &visible, int32_t cell_count,
                                  const std::vector<int32_t> &visible_cells) {
    visible.assign(static_cast<size_t>(cell_count), 0);
    for (const int32_t cell : visible_cells)
        if (cell >= 0 && cell < cell_count) visible[static_cast<size_t>(cell)] = 1;
}

// Local deltas or shared stats under the mutex. `started` counts queued commands;
// an execution rejection moves one queued command into `failures`.
void add_colonization_stat(std::vector<NativeEconomyRuntime::CountryAiColonizationStat> &stats,
                           uint64_t handle, int32_t started, int32_t failures) {
    auto it = std::lower_bound(stats.begin(), stats.end(), handle,
        [](const auto &s, uint64_t h) { return s.country_handle < h; });
    if (it == stats.end() || it->country_handle != handle)
        it = stats.insert(it, NativeEconomyRuntime::CountryAiColonizationStat{handle, 0, 0});
    it->started = static_cast<uint32_t>(std::max<int64_t>(0, int64_t{it->started} + started));
    it->failures += static_cast<uint32_t>(std::max(0, failures));
}

} // namespace

void NativeEconomyRuntime::publish_country_ai_digest() {
    EconomyCostProbe probe("publish.country_ai", _current_day.get());
    if (_epoch_country_count <= 0 ||
        _epoch_country_handles.size() != static_cast<size_t>(_epoch_country_count))
        return;
    {
        std::lock_guard<std::mutex> lock(_country_ai->mutex);
        int64_t cursor = _country_ai->receipt_cursor;
        for (const ColonizationReceipt &receipt : _colonization_receipts) {
            if (receipt.receipt_id <= _country_ai->receipt_cursor) continue;
            cursor = std::max(cursor, receipt.receipt_id);
            if (receipt.kind == 7 && receipt.country_handle != 0 &&
                (receipt.sequence & COUNTRY_AI_COLONIZATION_SEQUENCE_TAG) != 0)
                add_colonization_stat(_country_ai->colonization_stats,
                                      receipt.country_handle, -1, 1);
        }
        _country_ai->receipt_cursor = cursor;
    }
    const size_t countries = static_cast<size_t>(_epoch_country_count);
    struct Acc {
        int64_t population = 0;
        int64_t satisfaction_weighted = 0;
        int64_t essentials_weighted = 0;
        int64_t tax_paid = 0;
        int64_t subsidy = 0;
        int64_t income = 0;
        int64_t expense = 0;
        int32_t families = 0;
        int32_t expeditions = 0;
        int64_t k_eff = 0;
        int64_t k_geo = 0;
        int64_t load_weighted = 0;
        int64_t hungry = 0;
        CountryAiResearchMarket research;
    };
    std::vector<Acc> acc(countries);
    const auto country_of_cell = [&](int32_t cell) -> int32_t {
        if (cell < 0 || static_cast<size_t>(cell) >= _epoch_cell_country.size()) return -1;
        const int32_t slot = _epoch_cell_country[static_cast<size_t>(cell)];
        return slot >= 0 && static_cast<size_t>(slot) < countries ? slot : -1;
    };
    const RuntimeEconomyPopulationStore &pop = population_store();
    const int32_t slots = static_cast<int32_t>(pop.active.size());
    std::vector<int64_t> cell_people(_epoch_cell_country.size(), 0);
    for (int32_t slot = 0; slot < slots; ++slot) {
        if (pop.active[slot] == 0) continue;
        const int64_t people = std::max<int64_t>(0, pop.population[slot]);
        if (people <= 0) continue;
        const int32_t cell = pop.page_cell[slot / RuntimeEconomyPopulationStore::COHORT_PAGE_SIZE];
        const int32_t country = country_of_cell(cell);
        if (country < 0) continue;
        cell_people[static_cast<size_t>(cell)] += people;
        Acc &a = acc[static_cast<size_t>(country)];
        a.population += people;
        a.satisfaction_weighted += people * static_cast<int64_t>(pop.composite_satisfaction[slot]);
        a.essentials_weighted += people * static_cast<int64_t>(pop.needs_satisfaction[slot]);
        if (static_cast<int32_t>(pop.needs_satisfaction[slot]) < COUNTRY_AI_HUNGRY_ESSENTIALS_Q16)
            a.hungry += people;
        const int64_t days = cell_elapsed_days(cell);
        a.tax_paid += pop.epoch_tax_paid[slot] / days;
        a.subsidy += pop.epoch_subsidy_received[slot] / days;
        a.income += pop.epoch_income[slot] / days;
        a.expense += pop.epoch_expense[slot] / days;
    }
    // Only the completed pass can distinguish an empty market from an
    // unobserved one. Reuse the exact eligibility/ownership set that procured
    // points, not every market reachable by trade or every cell in a market.
    const int32_t good = _epoch_research_good_id;
    bool sampled = _country_research_procurement_initialized && _country_research_procurement_done &&
        good >= 0 && good < market_store().good_count.get() &&
        _epoch_research_demand_by_cell.size() == cell_people.size() &&
        _market_signals.cell_offsets.size() == cell_people.size()+1 &&
        _market_signals.good_ids.size() == _market_signals.offered_supply_ema.size();
    const auto add = [](int64_t &sum, int64_t value) {
        if (value > 0) sum += std::min(value, std::numeric_limits<int64_t>::max()-sum);
    };
    if (sampled) for (const auto &candidate : _country_research_procurement_candidates) {
        const size_t market = static_cast<size_t>(candidate.market);
        if (candidate.good != good || static_cast<size_t>(candidate.country) >= countries ||
            candidate.market < 0 || candidate.market >= market_store().market_count.get() ||
            market >= _epoch_ceiling_research_requested.size() || market >= _epoch_ceiling_research_delivered.size()) {
            sampled = false;
            break;
        }
        auto &supply = acc[candidate.country].research;
        ++supply.markets;
        if (candidate.price > 0) add(supply.stock, market_store().stock[market_store().index(candidate.market,good)]);
        add(supply.requested,_epoch_ceiling_research_requested[market]);
        add(supply.delivered,_epoch_ceiling_research_delivered[market]);
    }
    for (size_t cell = 0; cell < cell_people.size(); ++cell) {
        const int32_t country = country_of_cell(static_cast<int32_t>(cell));
        if (country < 0) continue;
        Acc &a = acc[static_cast<size_t>(country)];
        if (sampled) {
            add(a.research.demand,_epoch_research_demand_by_cell[cell]);
            const int32_t signal = market_signal_index(static_cast<int32_t>(cell),good);
            if (signal >= 0 && static_cast<size_t>(signal) >= _market_signals.offered_supply_ema.size()) sampled=false;
            else if (signal >= 0) add(a.research.offered_daily,_market_signals.offered_supply_ema[signal]);
        }
        const int64_t k_eff = cell < _cell_carrying_k_eff.size() ? _cell_carrying_k_eff[cell] : 0;
        a.k_eff += std::max<int64_t>(0, k_eff);
        if (cell < _cell_carrying_k_geo.size()) a.k_geo += std::max<int64_t>(0, _cell_carrying_k_geo[cell]);
        const int64_t people = cell_people[cell];
        if (people <= 0) continue;
        const int64_t load = k_eff > 0
            ? std::min<int64_t>(Q16_ONE * 4, people * Q16_ONE / k_eff) : Q16_ONE * 4;
        a.load_weighted += people * load;
    }
    const auto &families = families_store();
    for (size_t f = 0; f < families.active.size(); ++f) {
        if (families.active[f] == 0) continue;
        const int32_t country = country_of_cell(families.home_cell[f]);
        if (country >= 0) ++acc[static_cast<size_t>(country)].families;
    }
    const auto &expeditions = family_expeditions_store();
    std::vector<std::pair<uint64_t, int32_t>> expedition_counts;
    for (size_t e = 0; e < expeditions.active.size(); ++e) {
        if (expeditions.active[e] == 0) continue;
        const uint8_t state = expeditions.state[e];
        if (state != EXPEDITION_OUTBOUND && state != EXPEDITION_PREPARING &&
            state != EXPEDITION_SETTLING) continue;
        const uint64_t handle = expeditions.country_handle[e];
        for (size_t c = 0; c < countries; ++c)
            if (_epoch_country_handles[c] == handle) { ++acc[c].expeditions; break; }
    }
    auto digest = std::make_shared<CountryAiEconomyDigest>();
    digest->commit_day = _current_day.get();
    digest->rows.reserve(countries);
    std::vector<CountryAiColonizationStat> stats;
    {
        std::lock_guard<std::mutex> lock(_country_ai->mutex);
        stats = _country_ai->colonization_stats;
        digest->revision = ++_country_ai->digest_revision;
    }
    for (size_t c = 0; c < countries; ++c) {
        const uint64_t handle = _epoch_country_handles[c];
        if (handle == 0) continue;
        const Acc &a = acc[c];
        CountryAiEconomyRow row;
        row.country_handle = handle;
        row.population = a.population;
        if (sampled) {
            auto supply = a.research;
            supply.observed = 1;
            if (supply.valid()) row.research_market = supply;
        }
        // composite/needs satisfaction columns are Q16 stored as uint16.
        row.satisfaction_q16 = a.population > 0
            ? static_cast<int32_t>(std::min<int64_t>(Q16_ONE, a.satisfaction_weighted / a.population)) : 0;
        row.essentials_q16 = a.population > 0
            ? static_cast<int32_t>(std::min<int64_t>(Q16_ONE, a.essentials_weighted / a.population)) : 0;
        row.tax_paid = a.tax_paid;
        row.subsidy_received = a.subsidy;
        row.income = a.income;
        row.expense = a.expense;
        row.family_count = a.families;
        row.expeditions_active = a.expeditions;
        row.carrying_k_eff = a.k_eff;
        row.carrying_k_geo = a.k_geo;
        row.carrying_load_q16 = a.population > 0
            ? static_cast<int32_t>(a.load_weighted / a.population) : 0;
        row.hungry_share_q16 = a.population > 0
            ? static_cast<int32_t>(a.hungry * Q16_ONE / a.population) : 0;
        const auto it = std::lower_bound(stats.begin(), stats.end(), handle,
            [](const CountryAiColonizationStat &s, uint64_t h) { return s.country_handle < h; });
        if (it != stats.end() && it->country_handle == handle) {
            row.ai_colonization_failures = it->failures;
            row.ai_colonization_started = it->started;
        }
        digest->rows.push_back(row);
    }
    std::sort(digest->rows.begin(), digest->rows.end(), [](const auto &l, const auto &r) {
        return l.country_handle < r.country_handle;
    });
    digest->food_building_types.assign(_building_types.size(), 0);
    for (size_t t = 0; t < _building_types.size(); ++t) {
        const BuildingType &type = _building_types[t];
        for (int32_t i = 0; i < type.output_count; ++i) {
            const int32_t good = _building_outputs[static_cast<size_t>(type.output_begin + i)].good_id;
            if (good >= 0 && static_cast<size_t>(good) < _survival_food_good_mask.size() &&
                _survival_food_good_mask[static_cast<size_t>(good)] != 0) {
                digest->food_building_types[t] = 1;
                break;
            }
        }
    }
    auto &facts = digest->district_facts;
    facts.assign(cell_people.size(), 0);
    // Only the room flag is published. Stop collecting distinct residents as
    // soon as that cell is full. Reuse capacity, never counts, between days.
    const size_t limit = static_cast<size_t>(_family_max_per_district.get());
    thread_local std::vector<std::vector<uint64_t>> residents;
    residents.resize(cell_people.size());
    for (auto &ids : residents) ids.clear();
    {
        EconomyCostProbe resident_probe("publish.country_ai.residents", _current_day.get());
        resident_probe.set_work(family_memberships().size());
        for (const auto &edge : family_memberships()) {
            int32_t slot = -1, family = -1;
            if (edge.people <= 0 || !pop.valid_handle(edge.cohort_handle, slot)) continue;
            const int32_t cell = pop.page_cell[slot / COHORT_PAGE_SIZE];
            if (static_cast<size_t>(cell) >= cell_people.size() || cell_people[cell] <= 0 ||
                district_index(cell) >= 0) continue;
            auto &ids = residents[cell];
            if (ids.size() >= limit || !families.valid_handle(edge.family_handle, family)) continue;
            if (std::find(ids.begin(), ids.end(), edge.family_handle) == ids.end())
                ids.push_back(edge.family_handle);
        }
    }
    for (size_t c = 0; c < cell_people.size(); ++c) {
        if (cell_people[c] <= 0 || district_index(static_cast<int32_t>(c)) >= 0) continue;
        if (!national_market()) facts[c] |= CountryAiEconomyDigest::REGIONAL;
        if (residents[c].size() < limit) facts[c] |= CountryAiEconomyDigest::FAMILY_ROOM;
        const size_t reached = c < _family_milestones_reached.size() ? _family_milestones_reached[c] : 0;
        if (reached < _family_milestone_populations.size() && cell_people[c] >= _family_milestone_populations[reached])
            facts[c] |= CountryAiEconomyDigest::MILESTONE;
        if (c + 1 >= _building_cell_offsets.size()) continue;
        for (int32_t g = _building_cell_offsets[c]; g < _building_cell_offsets[c+1]; ++g) {
            const auto group = building_view(static_cast<size_t>(g));
            if (group.count <= 0 || static_cast<size_t>(group.type_id) >= _building_types.size()) continue;
            const int32_t sector = _building_types[group.type_id].economic_sector;
            if (sector >= 0 && sector < 5) facts[c] |= static_cast<uint8_t>(1u << sector);
        }
    }
    digest->cell_population = std::move(cell_people);
#include "economy_runtime_country_ai_construction.inc"
    std::lock_guard<std::mutex> lock(_country_ai->mutex);
    _country_ai->digest = std::move(digest);
}

void NativeEconomyRuntime::mark_country_ai_colonization_demand(
        std::vector<uint8_t> &demand) const {
    // The procurement freeze runs before these intents become START commands
    // in the same epoch start. Counting them keeps the expedition's first
    // epoch from getting a zero colonization reserve allowance.
    std::lock_guard<std::mutex> lock(_country_ai->mutex);
    for (const auto &intent : _country_ai->colonization_inbox) {
        const int32_t slot = static_cast<int32_t>(intent.country_handle & 0xffffffffULL);
        if (slot >= 0 && static_cast<size_t>(slot) < demand.size() &&
            static_cast<size_t>(slot) < _epoch_country_handles.size() &&
            _epoch_country_handles[static_cast<size_t>(slot)] == intent.country_handle)
            demand[static_cast<size_t>(slot)] = 1;
    }
}

void NativeEconomyRuntime::process_country_ai_colonization_intents(int64_t day_index) {
    _country_ai->expedition_visible_cells.clear();
    std::vector<CountryAiColonizationIntent> intents;
    {
        std::lock_guard<std::mutex> lock(_country_ai->mutex);
        if (_country_ai->colonization_inbox.empty()) return;
        intents.swap(_country_ai->colonization_inbox);
    }
    std::stable_sort(intents.begin(), intents.end(), [](const auto &l, const auto &r) {
        return std::tie(l.day, l.country_handle, l.target_cell) <
               std::tie(r.day, r.country_handle, r.target_cell);
    });
    std::vector<CountryAiColonizationStat> deltas;
    const auto note = [&](uint64_t handle, bool started) {
        add_colonization_stat(deltas,handle,started ? 1 : 0,started ? 0 : 1);
    };
    const int32_t cells = _cell_count.get();
    std::vector<uint8_t> visible;
    std::vector<uint64_t> route_hashes;
    for (auto &intent : intents) {
        if (intent.target_cell < 0 || intent.target_cell >= cells ||
            _country_runtime == nullptr ||
            !country_reads().valid_handle(static_cast<int64_t>(intent.country_handle))) {
            note(intent.country_handle, false);
            continue;
        }
        fill_colonization_visibility(visible, cells, intent.visible_cells);
        // Vision revision is the intent day so quote tokens are reproducible.
        const Dictionary quotes = family_colonization_quotes(
            static_cast<int64_t>(intent.country_handle), intent.target_cell, 0, -1, 0, 8,
            visible.data(), cells, static_cast<uint64_t>(intent.day), &route_hashes);
        if (!static_cast<bool>(quotes.get("ok", false)) ||
            static_cast<int64_t>(quotes.get("total", 0)) <= 0) {
            note(intent.country_handle, false);
            continue;
        }
        const PackedInt64Array family_handles = quotes.get("family_handles", PackedInt64Array());
        const PackedInt32Array sources = quotes.get("source_cells", PackedInt32Array());
        const PackedInt64Array maximums = quotes.get("maximum_populations", PackedInt64Array());
        const PackedInt32Array costs = quotes.get("route_costs", PackedInt32Array());
        // Quotes are sorted by route cost, which prefers the nearest (often
        // tiniest) branch. Pick the largest viable party so AI colonies can
        // staff kit buildings instead of founding three-person dead ends.
        const bool reinforce_target =
            country_reads().country_handle_for_cell(intent.target_cell) ==
            static_cast<int64_t>(intent.country_handle);
        int64_t best_i = -1;
        int64_t best_population = -1;
        int32_t best_cost = std::numeric_limits<int32_t>::max();
        for (int64_t i = 0; i < family_handles.size(); ++i) {
            const int64_t maximum = maximums[i];
            if (maximum < intent.min_population) continue;
            const int64_t share = maximum * std::max(0, intent.population_share_bp) / 10000;
            const int64_t population = std::clamp<int64_t>(share, intent.min_population, maximum);
            if (pending_family_expedition_target_taken(intent.country_handle, intent.target_cell) ||
                family_population_in_cell(static_cast<uint64_t>(family_handles[i]), sources[i]) <
                    population)
                continue;
            // Relocate must not strip a healthy source city below the AI floor;
            // otherwise reinforce just moves the dead-end problem around.
            if (reinforce_target) {
                const int32_t src = sources[i];
                const int64_t source_cell_pop =
                    src >= 0 && static_cast<size_t>(src) < _cell_population_total.size()
                        ? _cell_population_total[static_cast<size_t>(src)] : 0;
                if (source_cell_pop - population < intent.min_population) continue;
            }
            const int32_t cost = i < costs.size() ? costs[i] : std::numeric_limits<int32_t>::max();
            if (best_i >= 0 && (population < best_population ||
                    (population == best_population && cost >= best_cost)))
                continue;
            best_i = i;
            best_population = population;
            best_cost = cost;
        }
        if (best_i >= 0) {
            Command command;
            command.opcode = COMMAND_START_FAMILY_EXPEDITION;
            command.effective_day = day_index;
            command.sequence = COUNTRY_AI_COLONIZATION_SEQUENCE_TAG |
                static_cast<int64_t>(intent.sequence &
                    static_cast<uint64_t>(COUNTRY_AI_COLONIZATION_SEQUENCE_TAG - 1));
            command.target_handle = static_cast<uint64_t>(family_handles[best_i]);
            command.i32_0 = sources[best_i];
            command.i32_1 = intent.target_cell;
            command.i64_0 = best_population;
            command.i64_1 = static_cast<int64_t>(intent.country_handle);
            command.expedition_route_hash = route_hashes[best_i];
            command.submit_order = _next_submit_order++;
            _country_ai->expedition_visible_cells.emplace(command.submit_order,
                std::move(intent.visible_cells));
            _pending_commands.push_back(command);
        }
        note(intent.country_handle, best_i >= 0);
    }
    if (deltas.empty()) return;
    std::lock_guard<std::mutex> lock(_country_ai->mutex);
    for (const auto &d : deltas)
        add_colonization_stat(_country_ai->colonization_stats, d.country_handle,
                              static_cast<int32_t>(d.started), static_cast<int32_t>(d.failures));
}

bool NativeEconomyRuntime::apply_queued_family_expedition_start(
        const Command &cmd, std::string &error) {
    const auto ai_sight = _country_ai->expedition_visible_cells.extract(cmd.submit_order);
    if (ai_sight.empty()) return apply_start_family_expedition(cmd, error);
    std::vector<uint8_t> visible;
    fill_colonization_visibility(visible, _cell_count.get(), ai_sight.mapped());
    return apply_start_family_expedition(cmd, error, visible.data(), _cell_count.get());
}

int32_t NativeEconomyRuntime::family_founding_ai_choice(const FamilyFoundingOffer &offer) const {
    if (offer.candidates.empty() || offer.cell < 0 ||
        static_cast<size_t>(offer.cell) >= _epoch_cell_country.size())
        return -1;
    const int32_t slot = _epoch_cell_country[static_cast<size_t>(offer.cell)];
    if (slot < 0 || static_cast<size_t>(slot) >= _epoch_country_handles.size()) return -1;
    std::shared_ptr<const std::vector<CountryAiFamilyPreferenceRow>> prefs;
    {
        std::lock_guard<std::mutex> lock(_country_ai->mutex);
        prefs = _country_ai->family_preferences;
    }
    if (!prefs) return -1;
    const uint64_t handle = _epoch_country_handles[static_cast<size_t>(slot)];
    const auto it = std::lower_bound(prefs->begin(), prefs->end(), handle,
        [](const CountryAiFamilyPreferenceRow &r, uint64_t h) { return r.country_handle < h; });
    if (it == prefs->end() || it->country_handle != handle) return -1;
    const auto &w = it->weights;
    int64_t max_revenue = 1;
    int64_t max_founders = 1;
    struct Facts { int64_t margin = 0; int64_t revenue = 0; int64_t founders = 0; };
    std::vector<Facts> facts(offer.candidates.size());
    for (size_t i = 0; i < offer.candidates.size(); ++i) {
        const FamilyFoundingCandidate &c = offer.candidates[i];
        const int32_t group = building_index_for_handle(c.building_handle);
        if (group >= 0) {
            const auto row = building_view(static_cast<size_t>(group));
            facts[i].margin = std::clamp<int64_t>(row.realized_profit_margin_q16, -Q16_ONE, Q16_ONE);
            facts[i].revenue = std::max<int64_t>(0, row.last_revenue);
        }
        facts[i].founders = std::max<int64_t>(0, c.founders);
        max_revenue = std::max(max_revenue, facts[i].revenue);
        max_founders = std::max(max_founders, facts[i].founders);
    }
    int32_t best = -1;
    int64_t best_score = 0;
    for (size_t i = 0; i < offer.candidates.size(); ++i) {
        uint64_t hash = 1469598103934665603ULL;
        hash = trace_hash_mix(hash, static_cast<uint64_t>(_seed.get()));
        hash = trace_hash_mix(hash, 0x4149464fULL); // "AIFO"
        hash = trace_hash_mix(hash, static_cast<uint64_t>(offer.offer_id));
        hash = trace_hash_mix(hash, static_cast<uint64_t>(i));
        const int64_t jitter = static_cast<int64_t>(hash % static_cast<uint64_t>(Q16_ONE));
        const int64_t revenue_q16 = facts[i].revenue * Q16_ONE / max_revenue;
        const int64_t founders_q16 = facts[i].founders * Q16_ONE / max_founders;
        const int64_t score = (static_cast<int64_t>(w[0]) * facts[i].margin +
                               static_cast<int64_t>(w[1]) * revenue_q16 +
                               static_cast<int64_t>(w[2]) * founders_q16 +
                               static_cast<int64_t>(w[3]) * jitter) / 10000;
        if (best < 0 || score > best_score) {
            best = static_cast<int32_t>(i);
            best_score = score;
        }
    }
    return best;
}

} // namespace pk
