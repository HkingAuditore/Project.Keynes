#include "economy_runtime.h"

#include <tuple>
#include <set>

namespace pk {

// Only positive, resident membership counts. Keep the number of occupied
// branches per handle so splitting the last branch can release its parent's place.
void NativeEconomyRuntime::rebuild_district_families() {
    _district_families.assign(_district_centers.size(), {});
    std::unordered_map<uint64_t, std::unordered_set<int32_t>> seen;
    for (const auto &edge : family_memberships()) {
        int32_t slot = -1, family = -1;
        if (edge.people <= 0 || !population_store().valid_handle(edge.cohort_handle, slot) ||
            !families_store().valid_handle(edge.family_handle, family)) continue;
        const int32_t cell = population_store().page_cell[slot / COHORT_PAGE_SIZE];
        const int32_t d = district_index(cell);
        if (d >= 0 && seen[edge.family_handle].insert(cell).second)
            ++_district_families[d][edge.family_handle];
    }
}

bool NativeEconomyRuntime::family_place_available(int32_t cell, int64_t offer_id) const {
    const int32_t d = district_index(cell);
    if (d < 0 || static_cast<size_t>(d) >= _district_families.size()) return false;
    int32_t used = static_cast<int32_t>(_district_families[d].size()) + _district_reserved[d];
    if (offer_id > 0 && _district_reserved[d] > 0) {
        for (const auto &offer : _family_founding_offers) {
            if (offer.cell == cell && offer.offer_id == offer_id && offer.status != FAMILY_FOUNDING_WAIT_POOL) {
                --used;
                break;
            }
        }
    }
    return used < _family_max_per_district.get();
}

bool NativeEconomyRuntime::reconcile_family_reservations(bool validate_only) {
    _district_reserved.assign(_district_centers.size(), 0);
    std::vector<size_t> order(_family_founding_offers.size());
    std::iota(order.begin(), order.end(), 0);
    std::sort(order.begin(), order.end(), [&](size_t a, size_t b) {
        const auto &x = _family_founding_offers[a];
        const auto &y = _family_founding_offers[b];
        return std::tie(x.created_day, x.offer_id, x.cell) < std::tie(y.created_day, y.offer_id, y.cell);
    });
    std::unordered_set<int64_t> invalid;
    for (const size_t i : order) {
        const auto &offer = _family_founding_offers[i];
        const int32_t d = district_index(offer.cell);
        const bool lost = _family_founding_choice_mode == 1 && !family_founding_player_choice(offer.cell);
        const bool lost_branch = offer.source_family_handle != 0 &&
            family_population_in_cell(offer.source_family_handle, offer.cell) <= 0;
        if (lost || lost_branch || d < 0 ||
            (offer.status != FAMILY_FOUNDING_WAIT_POOL && !family_place_available(offer.cell))) {
            if (validate_only) return false;
            invalid.insert(offer.offer_id);
        } else if (offer.status != FAMILY_FOUNDING_WAIT_POOL) {
            ++_district_reserved[d];
        }
    }
    if (!invalid.empty()) {
        _family_founding_choices.erase_if([&](const auto &choice) {
            if (!invalid.count(choice.offer_id)) return false;
            publish_family_founding_choice_result(choice.sequence, choice.effective_day, "family_founding_offer_stale");
            return true;
        });
        _family_founding_offers.erase_if([&](const auto &offer) {
            return invalid.count(offer.offer_id) != 0;
        });
        _family_founding_offer_index_dirty = true;
        _family_offers_voided += static_cast<int32_t>(invalid.size());
    }
    return true;
}

void NativeEconomyRuntime::describe_district(godot::Dictionary &out, int32_t cell) const {
    const int32_t d = district_index(cell);
    const int32_t count = d < 0 ? 0 : static_cast<int32_t>(_district_families[d].size());
    const int32_t reserved = d < 0 ? 0 : _district_reserved[d];
    const int32_t limit = _family_max_per_district.get();
    out["market_scope"] = _market_scope.get();
    out["world_difficulty"] = _world_difficulty.get();
    out["district_id"] = district_id_at(cell);
    out["family_count"] = count;
    out["family_limit"] = limit;
    out["family_reserved"] = reserved;
    out["family_remaining"] = d < 0 ? 0 : std::max(0, limit - count - reserved);
    out["family_founding_reason"] = d < 0 ? "no_district" : count >= limit ? "district_full" :
        count + reserved >= limit ? "district_reserved" : "";
}

godot::Dictionary NativeEconomyRuntime::district_impact(
        int64_t country, const godot::PackedInt32Array &changes) const {
    using namespace godot;
    Dictionary out;
    if (!_bootstrapped || !_country_runtime || country == 0 || changes.is_empty()) return out;
    // [changed cells, target ids, covered cells in ascending order, change count].
    const int64_t end = changes.size() - 1;
    const int32_t n = changes[end];
    if (n < 0 || n > (end / 2) || n > _cell_count.get()) return out;
    int64_t covered_people = 0;
    int32_t previous = -1;
    for (int64_t i = 2LL * n; i < end; ++i) {
        const int32_t cell = changes[i];
        if (cell <= previous || cell >= _cell_count.get() || static_cast<size_t>(cell) >= _committed_cells.size() ||
            country_reads().country_handle_for_cell(cell) != country) return {};
        previous = cell;
        covered_people += _committed_cells[cell].population;
    }
    std::map<int32_t, int32_t> moved;
    std::map<int32_t, std::map<uint64_t, int32_t>> counts;
    std::map<int32_t, int32_t> before;
    // Positive ids are country-local districts. Each uncovered cell is its own
    // origin/destination. Count partitions, never the number of moving households.
    std::map<int32_t, std::set<int32_t>> destinations, origins;
    std::map<int32_t, int32_t> leaving;
    auto link_market = [&](int32_t from, int32_t to) {
        destinations[from].insert(to);
        origins[to].insert(from);
    };
    int64_t people = 0, settlements = 0;
    for (int32_t i = 0; i < n; ++i) {
        const int32_t cell = changes[i], target = changes[n + i];
        if (cell < 0 || cell >= _cell_count.get() || country_reads().country_handle_for_cell(cell) != country ||
            !moved.emplace(cell, target).second) return {};
        const int32_t source = district_id_at(cell);
        for (int32_t id : {source, target}) if (id > 0) counts.try_emplace(id);
        if (!national_market()) {
            link_market(source > 0 ? source : -1 - cell, target > 0 ? target : -1 - cell);
            if (source > 0) ++leaving[source];
        }
        if (static_cast<size_t>(cell) < _committed_cells.size() && _committed_cells[cell].population > 0) {
            people += _committed_cells[cell].population;
            ++settlements;
        }
    }
    for (size_t d = 0; d < _district_centers.size(); ++d) {
        const int32_t seat = _district_centers[d], id = district_id_at(seat);
        if (!counts.count(id) || country_reads().country_handle_for_cell(seat) != country) continue;
        counts[id].insert(_district_families[d].begin(), _district_families[d].end());
        before[id] = static_cast<int32_t>(counts[id].size());
        // Unchanged members keep the old market in the partition. In particular
        // an existing receiving district counts as an origin in a merger.
        if (!national_market() && _district_offsets[d + 1] - _district_offsets[d] > leaving[id])
            link_market(id, id);
    }
    std::map<uint64_t, String> affected;
    std::set<std::pair<int32_t, uint64_t>> seen;
    for (const auto &edge : family_memberships()) {
        int32_t slot = -1, f = -1;
        if (edge.people <= 0 || !population_store().valid_handle(edge.cohort_handle, slot) ||
            !families_store().valid_handle(edge.family_handle, f)) continue;
        const int32_t cell = population_store().page_cell[slot / COHORT_PAGE_SIZE];
        const auto dest = moved.find(cell);
        if (dest == moved.end() || !seen.emplace(cell, edge.family_handle).second) continue;
        const int32_t old = district_id_at(cell);
        if (old > 0 && --counts[old][edge.family_handle] == 0) counts[old].erase(edge.family_handle);
        if (dest->second > 0) ++counts[dest->second][edge.family_handle];
        const auto surname = static_cast<size_t>(families_store().surname_id[f]);
        affected[edge.family_handle] = surname < _family_surname_text.size()
            ? String::utf8(_family_surname_text[surname].c_str()) : String();
    }
    Array rows, names;
    for (const auto &entry : counts) {
        Dictionary row;
        row["id"] = entry.first;
        row["before"] = before[entry.first];
        row["after"] = static_cast<int32_t>(entry.second.size());
        row["over_limit"] = entry.second.size() > static_cast<size_t>(_family_max_per_district.get());
        rows.append(row);
    }
    for (const auto &entry : affected) names.append(entry.second);
    out["ok"] = true;
    out["families"] = names;
    out["districts"] = rows;
    out["limit"] = _family_max_per_district.get();
    out["population"] = people;
    out["covered_population"] = covered_people;
    out["settlements"] = settlements;
    out["market_scope"] = _market_scope.get();
    out["market_cells_changed"] = national_market() ? 0 : n;
    out["market_count_before"] = static_cast<int32_t>(destinations.size());
    out["market_count_after"] = static_cast<int32_t>(origins.size());
    const auto has_multiple = [](const auto &entry) { return entry.second.size() > 1; };
    out["market_splits"] = static_cast<int32_t>(std::count_if(destinations.begin(), destinations.end(), has_multiple));
    out["market_merges"] = static_cast<int32_t>(std::count_if(origins.begin(), origins.end(), has_multiple));
    return out;
}

} // namespace pk
