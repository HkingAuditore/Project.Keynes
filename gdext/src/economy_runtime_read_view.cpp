#include "economy_runtime.h"
#include "economy_host_port.h"

#include <algorithm>
#include <chrono>
#include <utility>

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/variant.hpp>

namespace pk {

using namespace godot;

namespace {

// Demand left untouched this long is dropped; an open panel touches its keys
// on every refresh.
constexpr uint64_t READ_VIEW_TTL_US = 5'000'000;
// Re-evaluating unchanged demand is throttled; brand-new keys are served at the
// next committed boundary regardless.
constexpr uint64_t READ_VIEW_MIN_INTERVAL_US = 100'000;
constexpr size_t READ_VIEW_MAX_SUBSCRIPTIONS = 128;

uint64_t read_mix(uint64_t hash, uint64_t value) {
    hash ^= value + 0x9e3779b97f4a7c15ULL + (hash << 6U) + (hash >> 2U);
    return hash;
}

uint64_t steady_now_us() {
    return static_cast<uint64_t>(std::chrono::duration_cast<std::chrono::microseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count());
}

} // namespace

void NativeEconomyRuntime::ReadKey::seal() {
    uint64_t h = read_mix(0x52454144ULL, static_cast<uint64_t>(query));
    for (const int64_t value : args) h = read_mix(h, static_cast<uint64_t>(value));
    h = read_mix(h, static_cast<uint64_t>(text.hash()));
    h = read_mix(h, static_cast<uint64_t>(ints.size()));
    for (int64_t i = 0; i < ints.size(); ++i)
        h = read_mix(h, static_cast<uint64_t>(static_cast<uint32_t>(ints[i])));
    hash = h;
}

bool NativeEconomyRuntime::ReadKey::same(const ReadKey &other) const {
    if (hash != other.hash || query != other.query || args != other.args ||
        text != other.text || ints.size() != other.ints.size()) return false;
    for (int64_t i = 0; i < ints.size(); ++i)
        if (ints[i] != other.ints[i]) return false;
    return true;
}

const NativeEconomyRuntime::ReadViewEntry *NativeEconomyRuntime::ReadView::find(
        const ReadKey &key) const {
    auto it = std::lower_bound(entries.begin(), entries.end(), key.hash,
        [](const ReadViewEntry &entry, uint64_t hash) { return entry.key.hash < hash; });
    for (; it != entries.end() && it->key.hash == key.hash; ++it)
        if (it->key.same(key)) return &*it;
    return nullptr;
}

Dictionary NativeEconomyRuntime::evaluate_read_query(const ReadKey &key) {
    const auto &a = key.args;
    const auto i32 = [](int64_t value) { return static_cast<int32_t>(value); };
    switch (key.query) {
    case ReadQuery::POPULATION_CELL_SNAPSHOT:
        return population_cell_snapshot(i32(a[0]), a[1] != 0);
    case ReadQuery::POPULATION_CELL_SUMMARY:
        return population_cell_summary(i32(a[0]));
    case ReadQuery::NAMED_SETTLEMENT_SNAPSHOT:
        return named_settlement_snapshot();
    case ReadQuery::SETTLEMENT_DELTA:
        return settlement_delta(a[0]);
    case ReadQuery::MARKET_CELL_SNAPSHOT:
        return market_cell_snapshot(i32(a[0]));
    case ReadQuery::EXPLAIN_COHORT_SATISFACTION:
        return explain_cohort_satisfaction(a[0]);
    case ReadQuery::CELL_SATISFACTION_ATTRACTIVENESS:
        return cell_satisfaction_attractiveness(i32(a[0]));
    case ReadQuery::CELL_MOBILIZATION_SNAPSHOT:
        return cell_mobilization_snapshot(i32(a[0]));
    case ReadQuery::COUNTRY_MOBILIZATION_SUMMARY:
        return country_mobilization_summary(i32(a[0]));
    case ReadQuery::FISCAL_SNAPSHOT:
        return fiscal_snapshot(a[0]);
    case ReadQuery::COUNTRY_TRADE_SNAPSHOT:
        return country_trade_snapshot(a[0], key.text, i32(a[1]), i32(a[2]));
    case ReadQuery::TRADE_ORDERS_FOR_CELL:
        return trade_orders_for_cell(i32(a[0]), i32(a[1]), i32(a[2]),
                                     i32(a[3]));
    case ReadQuery::BUILDING_CELL_SNAPSHOT:
        return building_cell_snapshot(i32(a[0]));
    case ReadQuery::TREASURY_CONSTRUCTION_QUOTES:
        return treasury_construction_quotes(a[0], i32(a[1]), key.ints, a[2]);
    case ReadQuery::TREASURY_CONSTRUCTION_MAP_QUOTES:
        return treasury_construction_map_quotes(a[0], i32(a[1]), a[2]);
    case ReadQuery::COLONIZATION_FRONTIER_PROSPECTS:
        return colonization_frontier_prospects(
            a[0], key.bytes.is_empty() ? nullptr : key.bytes.ptr(),
            static_cast<int32_t>(key.bytes.size()), i32(a[1]));
    case ReadQuery::DOMESTIC_MIGRATION_CANDIDATES:
        return domestic_migration_candidates(a[0], i32(a[1]), a[2] != 0);
    case ReadQuery::CONSTRUCTION_COMMAND_RECEIPTS:
        return construction_command_receipts(a[0], i32(a[1]));
    case ReadQuery::CANAL_ROUTE_QUOTE:
        return canal_route_quote(a[0], i32(a[1]), i32(a[2]), key.ints);
    case ReadQuery::CANAL_ROUTE_QUOTE_DETAIL:
        return canal_route_quote_detail(a[0], a[1]);
    case ReadQuery::CANAL_CONSTRUCTION_RECEIPTS:
        return canal_construction_receipts(a[0], a[1], i32(a[2]));
    case ReadQuery::DISTRICT_IMPACT:
        return district_impact(a[0], key.ints);
    case ReadQuery::COUNTRY_FAMILY_REGISTRY:
        return country_family_registry(a[0]);
    case ReadQuery::FAMILY_CELL_SNAPSHOT:
        return family_cell_snapshot(i32(a[0]), i32(a[1]), i32(a[2]));
    case ReadQuery::FAMILY_SNAPSHOT:
        return family_snapshot(a[0]);
    case ReadQuery::FAMILY_TRAITS:
        return family_traits(a[0]);
    case ReadQuery::FAMILY_BRANCHES:
        return family_branches(a[0], i32(a[1]), i32(a[2]));
    case ReadQuery::FAMILY_COLONIZATION_QUOTES:
        return family_colonization_quotes(a[0], i32(a[1]), a[2], i32(a[3]),
            i32(a[4]), i32(a[5]), key.bytes.ptr(), i32(key.bytes.size()),
            static_cast<uint64_t>(a[6]));
    case ReadQuery::FAMILY_COLONIZATION_QUOTE_DETAIL:
        return family_colonization_quote_detail(a[0], a[1]);
    case ReadQuery::FAMILY_EXPEDITIONS:
        return family_expeditions(a[0], i32(a[1]), i32(a[2]));
    case ReadQuery::FAMILY_EXPEDITION_SNAPSHOT:
        return family_expedition_snapshot(a[0], a[1]);
    case ReadQuery::FAMILY_COLONIZATION_RECEIPTS:
        return family_colonization_receipts(a[0], a[1], i32(a[2]));
    case ReadQuery::FAMILY_BRANCH_EFFECTS:
        return family_branch_effects(a[0], i32(a[1]));
    case ReadQuery::FAMILY_FOUNDING_OFFERS:
        return family_founding_offers(i32(a[0]), i32(a[1]));
    case ReadQuery::FAMILY_INDUSTRIES:
        return family_industries(a[0], i32(a[1]), i32(a[2]));
    case ReadQuery::FAMILY_NOTABLE_PEOPLE:
        return family_notable_people(a[0], i32(a[1]), i32(a[2]));
    case ReadQuery::NOTABLE_PERSON_SNAPSHOT:
        return notable_person_snapshot(a[0]);
    case ReadQuery::NOTABLE_PERSON_NEEDS:
        return notable_person_needs(a[0], i32(a[1]), i32(a[2]));
    case ReadQuery::BUILDING_NOTABLE_PEOPLE:
        return building_notable_people(a[0], i32(a[1]), i32(a[2]));
    case ReadQuery::COUNTRY_CLASS_OPINION_SNAPSHOT:
        return country_class_opinion_snapshot_debug();
    case ReadQuery::COUNTRY_ECONOMY_OVERVIEW:
        return country_economy_overview(a[0], key.text, i32(a[1]), i32(a[2]),
                                        i32(a[3]), i32(a[4]));
    case ReadQuery::SITUATION_VISUAL_SNAPSHOT:
        return cell_situation_snapshot(key.ints);
    case ReadQuery::COUNTRY_PROCUREMENT_SNAPSHOT:
        return country_procurement_snapshot(a[0]);
    case ReadQuery::CELL_SECTOR_OUTPUT_EFFICIENCY:
        return cell_sector_output_efficiency(i32(a[0]));
    case ReadQuery::PRICE_INDICES_FOR_CELLS:
        return price_indices_for_cells(a[0], key.ints);
    case ReadQuery::NONE:
        break;
    }
    Dictionary out;
    out["ok"] = false;
    out["reason"] = "economy_read_query_unknown";
    return out;
}

const char *NativeEconomyRuntime::family_founding_choice_error(
        size_t offer_row, int64_t generation, int32_t choice) const {
    if (offer_row >= _family_founding_offers.size()) return "family_founding_offer_missing";
    const auto &offer = _family_founding_offers[offer_row];
    if (offer.generation != generation) return "family_founding_offer_stale";
    if (offer.status != FAMILY_FOUNDING_OPEN) return "family_founding_offer_already_chosen";
    if (!family_place_available(offer.cell, offer.offer_id)) return "family_district_unavailable";
    if (choice < 0 || choice >= static_cast<int32_t>(offer.candidates.size()))
        return "family_founding_choice_invalid";
    if (_simulation_host && _simulation_host->economy_worker_owns_execution() &&
            !family_founding_player_choice(offer.cell))
        return "family_founding_offer_not_player";
    return nullptr;
}

int32_t NativeEconomyRuntime::player_family_founding_offer() const {
    if (_family_founding_choice_mode != 1) return -1;
    for (size_t i = 0; i < _family_founding_offers.size(); ++i) {
        const auto &offer = _family_founding_offers[i];
        if (offer.status != FAMILY_FOUNDING_OPEN || !family_founding_player_choice(offer.cell) ||
            !family_place_available(offer.cell, offer.offer_id))
            continue;
        const auto answered = std::any_of(_family_founding_choices.begin(), _family_founding_choices.end(),
            [&](const auto &choice) { return choice.offer_id == offer.offer_id &&
                family_founding_choice_error(i, choice.generation, choice.choice_index) == nullptr; });
        if (!answered) return static_cast<int32_t>(i);
    }
    return -1;
}

void NativeEconomyRuntime::publish_family_founding_choice_result(
        int64_t sequence, int64_t day, const char *reason) {
    if (!_simulation_host || !_simulation_host->on_worker_thread() ||
            !_simulation_host->economy_worker_owns_execution()) return;
    Dictionary receipt;
    receipt["ok"] = !reason;
    receipt["code"] = reason ? reason : "ok";
    receipt["reason"] = reason ? reason : "";
    receipt["sequence"] = sequence;
    receipt["settled_day"] = _current_day.get();
    if (!reason) receipt["effective_day"] = day;
    _family_founding_receipts.push_back(receipt);
}

godot::Array NativeEconomyRuntime::take_family_founding_receipts() {
    return std::exchange(_family_founding_receipts, {});
}

bool NativeEconomyRuntime::read_view_subscribe(const ReadKey &key) {
    const uint64_t now_us = steady_now_us();
    std::lock_guard<std::mutex> lock(_read_subscription_mutex);
    if (key.query == ReadQuery::TREASURY_CONSTRUCTION_QUOTES ||
        key.query == ReadQuery::TREASURY_CONSTRUCTION_MAP_QUOTES) {
        _read_subscriptions.erase(std::remove_if(_read_subscriptions.begin(), _read_subscriptions.end(),
            [&](const ReadSubscription &s) {
                return s.key.query == key.query && s.key.args[3] < key.args[3];
            }), _read_subscriptions.end());
    }
    for (ReadSubscription &subscription : _read_subscriptions) {
        if (subscription.key.same(key)) {
            subscription.last_access_us = now_us;
            return false;
        }
    }
    if (_read_subscriptions.size() >= READ_VIEW_MAX_SUBSCRIPTIONS) {
        auto oldest = std::min_element(_read_subscriptions.begin(), _read_subscriptions.end(),
            [](const ReadSubscription &lhs, const ReadSubscription &rhs) {
                return lhs.last_access_us < rhs.last_access_us;
            });
        _read_subscriptions.erase(oldest);
        _read_view_evicted_count.fetch_add(1, std::memory_order_relaxed);
    }
    _read_subscriptions.push_back(ReadSubscription{key, now_us, true});
    _read_subscription_count.store(static_cast<uint32_t>(_read_subscriptions.size()),
                                   std::memory_order_release);
    return true;
}

void NativeEconomyRuntime::serve_read_view(bool requested) {
    if (!_bootstrapped || _epoch_active || _fatal || _save.active || _restore.active)
        return;
    publish_building_visual_view();
    trade_visual_cache.step(*this);
    if (_read_subscription_count.load(std::memory_order_acquire) == 0) return;
    const uint64_t now_us = steady_now_us();
    const auto previous = read_view();
    const bool stale = previous == nullptr || previous->generation != _committed_generation;
    std::vector<ReadKey> keys;
    {
        std::lock_guard<std::mutex> lock(_read_subscription_mutex);
        _read_subscriptions.erase(std::remove_if(_read_subscriptions.begin(),
            _read_subscriptions.end(), [&](const ReadSubscription &subscription) {
                return now_us > subscription.last_access_us &&
                    now_us - subscription.last_access_us > READ_VIEW_TTL_US;
            }), _read_subscriptions.end());
        _read_subscription_count.store(static_cast<uint32_t>(_read_subscriptions.size()),
                                       std::memory_order_release);
        const bool has_new = std::any_of(_read_subscriptions.begin(),
            _read_subscriptions.end(), [](const ReadSubscription &s) { return s.pending; });
        const bool due = stale && (requested || now_us - _read_view_last_refresh_us >= READ_VIEW_MIN_INTERVAL_US);
        if (_read_subscriptions.empty() || (!has_new && !due)) {
            if (_read_subscriptions.empty() && previous != nullptr)
                std::atomic_store_explicit(&_read_view,
                    std::shared_ptr<const ReadView>(), std::memory_order_release);
            return;
        }
        keys.reserve(_read_subscriptions.size());
        for (ReadSubscription &subscription : _read_subscriptions) {
            keys.push_back(subscription.key);
            subscription.pending = false;
        }
    }
    const uint64_t started_us = steady_now_us();
    const bool refresh_all = stale && (requested ||
        now_us - _read_view_last_refresh_us >= READ_VIEW_MIN_INTERVAL_US);
    // Sort keys by hash before evaluating queries so next->entries is already
    // ordered without invoking std::sort (and Dictionary move-assignment) on
    // ReadViewEntry values.
    std::sort(keys.begin(), keys.end(),
        [](const ReadKey &lhs, const ReadKey &rhs) {
            return lhs.hash < rhs.hash;
        });
    const int64_t day = last_committed_day();
    auto next = std::make_shared<ReadView>();
    next->entries.reserve(keys.size());
    uint64_t evaluated = 0;
    for (const ReadKey &key : keys) {
        if (previous != nullptr && !refresh_all) {
            if (const ReadViewEntry *entry = previous->find(key)) {
                next->entries.push_back(*entry);
                continue;
            }
        }
        next->entries.push_back(ReadViewEntry{key, evaluate_read_query(key), day,
                                              _committed_generation});
        ++evaluated;
    }
    if (refresh_all) _read_view_last_refresh_us = now_us;
    next->serial = ++_read_view_serial;
    // The view generation is that of its oldest entries, so a serve that only
    // added keys keeps the older ones due for refresh.
    next->generation = refresh_all || previous == nullptr
        ? _committed_generation : previous->generation;
    next->committed_day = refresh_all || previous == nullptr
        ? day : previous->committed_day;
    std::atomic_store_explicit(&_read_view, std::shared_ptr<const ReadView>(std::move(next)),
                               std::memory_order_release);
    const uint64_t spent_us = steady_now_us() - started_us;
    _read_view_serve_count.fetch_add(1, std::memory_order_relaxed);
    _read_view_eval_count.fetch_add(evaluated, std::memory_order_relaxed);
    _read_view_serve_us_total.fetch_add(spent_us, std::memory_order_relaxed);
    uint64_t max_us = _read_view_serve_us_max.load(std::memory_order_relaxed);
    while (spent_us > max_us && !_read_view_serve_us_max.compare_exchange_weak(
               max_us, spent_us, std::memory_order_relaxed)) {}
}

void NativeEconomyRuntime::publish_building_visual_view() {
    const auto current = building_visual_view();
    if (current == nullptr || current->generation != _building_visual_generation ||
        current->cell_count != _cell_count.get()) {
        auto next = std::make_shared<BuildingVisualView>();
        next->generation = _building_visual_generation;
        next->cell_count = _cell_count.get();
        next->cell_offsets = _building_visual_cell_offsets;
        next->type_indices = _building_visual_type_indices;
        next->counts = _building_visual_counts;
        const size_t cells = static_cast<size_t>(std::max(0, next->cell_count));
        next->settlement_tiers.assign(cells, 0);
        next->market_anchor_by_cell.resize(cells);
        for (int32_t cell = 0; cell < next->cell_count; ++cell)
            next->market_anchor_by_cell[cell] = visual_market_anchor(cell);
        for (size_t cell = 0; cell < cells && cell < _settlements.tier.size(); ++cell)
            next->settlement_tiers[cell] = _settlements.tier[cell];
        next->living_levels = _visual_living_level;
        next->rich_buckets = _visual_rich_bucket;
        next->poor_buckets = _visual_poor_bucket;
        std::atomic_store_explicit(&_building_visual_view,
            std::shared_ptr<const BuildingVisualView>(std::move(next)),
            std::memory_order_release);
    }
    if (_building_visual_dirty_cells.empty()) return;
    std::lock_guard<std::mutex> lock(_building_visual_outbox_mutex);
    _building_visual_outbox.insert(_building_visual_outbox.end(),
        _building_visual_dirty_cells.begin(), _building_visual_dirty_cells.end());
    std::sort(_building_visual_outbox.begin(), _building_visual_outbox.end());
    _building_visual_outbox.erase(std::unique(_building_visual_outbox.begin(),
        _building_visual_outbox.end()), _building_visual_outbox.end());
    _building_visual_dirty_cells.clear();
}

Dictionary NativeEconomyRuntime::building_visual_rows(
        const BuildingVisualView &view, const PackedInt32Array &requested_cells) {
    Dictionary out;
    out["ok"] = false;
    out["building_generation"] = static_cast<int64_t>(view.generation);
    std::vector<int32_t> cells;
    cells.reserve(static_cast<size_t>(requested_cells.size()));
    for (int64_t i = 0; i < requested_cells.size(); ++i) {
        const int32_t cell = requested_cells[i];
        if (cell < 0 || cell >= view.cell_count) {
            out["reason"] = "cell_out_of_range";
            out["invalid_cell"] = cell;
            return out;
        }
        cells.push_back(cell);
    }
    std::sort(cells.begin(), cells.end());
    cells.erase(std::unique(cells.begin(), cells.end()), cells.end());
    const bool has_rows = view.cell_offsets.size() ==
        static_cast<size_t>(view.cell_count) + 1U;
    PackedInt32Array cell_indices;
    PackedInt32Array type_offsets;
    PackedInt32Array type_indices;
    PackedInt64Array counts;
    PackedByteArray tiers;
    PackedInt32Array anchors;
    PackedByteArray living;
    PackedByteArray rich;
    PackedByteArray poor;
    auto column = [](const std::vector<uint8_t> &values, int32_t cell, uint8_t fallback) {
        return static_cast<size_t>(cell) < values.size()
            ? values[static_cast<size_t>(cell)] : fallback;
    };
    type_offsets.push_back(0);
    for (const int32_t cell : cells) {
        cell_indices.push_back(cell);
        const int32_t begin = has_rows ? view.cell_offsets[static_cast<size_t>(cell)] : 0;
        const int32_t end = has_rows ? view.cell_offsets[static_cast<size_t>(cell + 1)] : 0;
        for (int32_t row = begin; row < end; ++row) {
            type_indices.push_back(view.type_indices[static_cast<size_t>(row)]);
            counts.push_back(view.counts[static_cast<size_t>(row)]);
        }
        type_offsets.push_back(type_indices.size());
        tiers.push_back(column(view.settlement_tiers, cell, 0));
        anchors.push_back(view.market_anchor_by_cell[cell]);
        living.push_back(column(view.living_levels, cell, BUILDING_VISUAL_UNKNOWN));
        rich.push_back(column(view.rich_buckets, cell, BUILDING_VISUAL_UNKNOWN));
        poor.push_back(column(view.poor_buckets, cell, BUILDING_VISUAL_UNKNOWN));
    }
    out["ok"] = true;
    out["cell_indices"] = cell_indices;
    out["type_offsets"] = type_offsets;
    out["type_indices"] = type_indices;
    out["counts"] = counts;
    out["settlement_tiers"] = tiers;
    out["market_anchor_cells"] = anchors;
    out["living_levels"] = living;
    out["rich_buckets"] = rich;
    out["poor_buckets"] = poor;
    return out;
}

PackedInt32Array NativeEconomyRuntime::drain_building_visual_outbox() {
    std::lock_guard<std::mutex> lock(_building_visual_outbox_mutex);
    PackedInt32Array cells;
    cells.resize(static_cast<int64_t>(_building_visual_outbox.size()));
    for (int64_t i = 0; i < cells.size(); ++i)
        cells.set(i, _building_visual_outbox[static_cast<size_t>(i)]);
    _building_visual_outbox.clear();
    return cells;
}

void NativeEconomyRuntime::read_view_reset() {
    trade_visual_cache.reset();
    {
        std::lock_guard<std::mutex> lock(_read_subscription_mutex);
        _read_subscriptions.clear();
        _read_subscription_count.store(0, std::memory_order_release);
    }
    {
        std::lock_guard<std::mutex> lock(_building_visual_outbox_mutex);
        _building_visual_outbox.clear();
    }
    std::atomic_store_explicit(&_read_view, std::shared_ptr<const ReadView>(),
                               std::memory_order_release);
    std::atomic_store_explicit(&_building_visual_view,
        std::shared_ptr<const BuildingVisualView>(), std::memory_order_release);
    rebuild_building_visual_social();
    _read_view_last_refresh_us = 0;
}

Dictionary NativeEconomyRuntime::read_view_status() const {
    Dictionary out;
    const auto view = read_view();
    const auto visual = building_visual_view();
    out["subscriptions"] = static_cast<int64_t>(
        _read_subscription_count.load(std::memory_order_acquire));
    out["view_entries"] = view ? static_cast<int64_t>(view->entries.size()) : int64_t{0};
    out["view_serial"] = view ? static_cast<int64_t>(view->serial) : int64_t{0};
    out["view_generation"] = view ? static_cast<int64_t>(view->generation) : int64_t{0};
    out["view_committed_day"] = view ? view->committed_day : int64_t{-1};
    out["building_visual_generation"] = visual
        ? static_cast<int64_t>(visual->generation) : int64_t{-1};
    out["serve_count"] = static_cast<int64_t>(
        _read_view_serve_count.load(std::memory_order_relaxed));
    out["eval_count"] = static_cast<int64_t>(
        _read_view_eval_count.load(std::memory_order_relaxed));
    out["serve_us_total"] = static_cast<int64_t>(
        _read_view_serve_us_total.load(std::memory_order_relaxed));
    out["serve_us_max"] = static_cast<int64_t>(
        _read_view_serve_us_max.load(std::memory_order_relaxed));
    out["evicted_count"] = static_cast<int64_t>(
        _read_view_evicted_count.load(std::memory_order_relaxed));
    return out;
}

} // namespace pk
