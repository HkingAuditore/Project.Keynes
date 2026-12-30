#include "economy_runtime_family_founding_includes.inc"

#include <algorithm>
#include <limits>
#include <tuple>
#include <unordered_set>
#include <vector>

namespace pk {

using namespace godot;
using namespace variant_helpers;

int64_t NativeEconomyRuntime::family_milestone_hash() const {
    uint64_t hash = 1469598103934665603ULL;
    hash = economy_hash_u64(hash, _family_milestone_populations.size());
    for (int64_t value : _family_milestone_populations)
        hash = economy_hash_u64(hash, static_cast<uint64_t>(value));
    return static_cast<int64_t>(hash & 0x7fffffffffffffffULL);
}

void NativeEconomyRuntime::clear_family_founding_state() {
    _family_milestones_reached.assign(
        static_cast<size_t>(std::max(0, _cell_count.get())), 0);
    _family_founding_offers.clear();
    _family_founding_choices.clear();
    _family_founding_effects.clear();
    _family_split_parents.clear();
    _family_flywheel_states.clear();
    _next_family_founding_offer_id = 1;
    _family_founding_offer_by_cell.clear();
    _family_founding_offer_index_dirty = true;
    _lineage_district_fanout_dirty = false;
    _lineage_flywheel_dirty = false;
}

void NativeEconomyRuntime::rebuild_family_founding_offer_index() {
    _family_founding_offer_by_cell.assign(
        static_cast<size_t>(std::max(0, _cell_count.get())), -1);
    for (size_t i = 0; i < _family_founding_offers.size(); ++i) {
        const int32_t cell = _family_founding_offers[i].cell;
        if (cell >= 0 && cell < _cell_count.get())
            _family_founding_offer_by_cell[static_cast<size_t>(cell)] =
                static_cast<int32_t>(i);
    }
    _family_founding_offer_index_dirty = false;
}

int32_t NativeEconomyRuntime::family_founding_offer_for_cell(int32_t cell) {
    if (cell < 0 || cell >= _cell_count.get() || _family_founding_offers.empty())
        return -1;
    if (_family_founding_offer_index_dirty ||
        _family_founding_offer_by_cell.size() != static_cast<size_t>(_cell_count.get()))
        rebuild_family_founding_offer_index();
    return _family_founding_offer_by_cell[static_cast<size_t>(cell)];
}

bool NativeEconomyRuntime::family_founding_player_choice(int32_t cell) const {
    if (_family_founding_choice_mode != 1 || cell < 0 || cell >= _cell_count.get())
        return false;
    // A paired CLAIM can commit after EPOCH_BEGIN. Only the player-decision
    // gate sees committed ownership; economic inputs remain frozen.
    if (_country_runtime == nullptr) return false;
    const int32_t player = country_reads().starting_country_slot();
    const int64_t owner = country_reads().country_handle_for_cell(cell);
    return player >= 0 && owner != 0 &&
        static_cast<int32_t>(static_cast<uint64_t>(owner) & 0xffffffffU) == player;
}

int32_t NativeEconomyRuntime::family_founding_effect_for(int64_t stable_id) const {
    const auto it = std::lower_bound(_family_founding_effects.begin(),
        _family_founding_effects.end(), std::make_pair(stable_id,
            std::numeric_limits<int32_t>::min()));
    return it != _family_founding_effects.end() && it->first == stable_id &&
        it->second >= 0 ? it->second : -1;
}

void NativeEconomyRuntime::prune_family_founding_effects() {
    _family_split_parents.erase_if(
        [&](const std::pair<int64_t, int64_t> &row) {
            return _family_stable_ids.count(row.first) == 0;
        });
    _family_founding_effects.erase_if(
        [&](const std::pair<int64_t, int32_t> &row) {
            return _family_stable_ids.count(row.first) == 0;
        });
    if (!_family_flywheel_states.empty()) {
        std::unordered_set<int64_t> active_branches;
        active_branches.reserve(family_influences().active.size());
        for (size_t i = 0; i < family_influences().active.size(); ++i) {
            if (family_influences().active[i] != 0)
                active_branches.insert(family_influences().stable_id[i]);
        }
        _family_flywheel_states.erase_if(
            [&](const auto &row) {
                return active_branches.count(row.branch_stable_id) == 0 ||
                    (row.active_stacks <= 0 && row.accumulator <= 0);
            });
    }
}

// Founders a group could contribute to a brand-new family: the owner-signature
// household (owner posts x dependents per post), minus existing family claims.
// The half-city cap may shrink the household but never below the founder
// minimum.
int64_t NativeEconomyRuntime::family_founding_founders_for_group(
        int32_t cell, int32_t group_index, bool allow_small_starter) const {
    if (cell < 0 || cell >= _cell_count.get() || group_index < 0 ||
        group_index >= static_cast<int32_t>(building_count())) return 0;
    const auto group = building_view(static_cast<size_t>(group_index));
    if (group.cell != cell || group.count <= 0 || group.modifier_handle == 0 ||
        group.operating_state != 0 || group.type_id < 0 ||
        group.type_id >= static_cast<int32_t>(_building_types.size()))
        return 0;
    const int64_t owner_slots =
        _building_types[static_cast<size_t>(group.type_id)].owner_slots_per_building;
    if (owner_slots <= 0 || group.filled_owner < owner_slots) return 0;
    const bool csr_exact = !_family_indices_dirty;
    int64_t family_owned = 0;
    if (csr_exact && _family_building_offsets.size() == building_count() + 1) {
        for (int32_t p = _family_building_offsets[group_index];
             p < _family_building_offsets[group_index + 1]; ++p)
            family_owned += family_ownerships().read_at(
                _family_building_edge_indices[p], __FILE__, __LINE__).owned_count;
    } else {
        for (const FamilyBuildingOwnership &edge : family_ownerships())
            if (edge.building_handle == group.modifier_handle)
                family_owned += std::max<int64_t>(0, edge.owned_count);
    }
    if (family_owned >= group.count) return 0;
    const int32_t slot = find_cohort_slot(cell, group.owner_signature_id);
    if (slot < 0) return 0;
    auto people_on_slot = [&](int32_t s) -> int64_t {
        if (csr_exact) return family_people_on_slot(s);
        const uint64_t cohort = population_store().handle_for_slot(s);
        int64_t people = 0;
        for (const FamilyMembershipEdge &edge : family_memberships())
            if (edge.cohort_handle == cohort)
                people += std::max<int64_t>(0, edge.people);
        return people;
    };
    int64_t cell_population = 0;
    int64_t cell_family_people = 0;
    population_store().for_each_in_cell(cell, [&](int32_t s) {
        cell_population += std::max<int64_t>(0, population_store().population[s]);
        cell_family_people += people_on_slot(s);
    });
    const int64_t available = std::max<int64_t>(0,
        population_store().population[slot] - people_on_slot(slot));
    if (available < owner_slots) return 0;
    int64_t room_sat = 0;
    const int64_t room = std::max<int64_t>(0, mul_div_sat(cell_population,
        FAMILY_TARGET_SHARE_TOTAL_Q16, Q16_ONE, room_sat) - cell_family_people);
    const int64_t cap = std::max(_family_min_founder_people.get(), room);
    const int64_t founders = std::min({family_household_target_people(owner_slots),
        available, cap});
    if (allow_small_starter)
        return founders > 0 ? founders : 0;
    return founders >= _family_min_founder_people.get() ? founders : 0;
}

int32_t NativeEconomyRuntime::build_family_founding_candidates(
        int32_t cell, int32_t milestone_index,
        std::vector<FamilyFoundingCandidate> &out,
        bool allow_small_starter, int32_t starter_group) const {
    out.clear();
    if (cell < 0 || cell >= _cell_count.get() ||
        _building_cell_offsets.size() != static_cast<size_t>(_cell_count.get() + 1))
        return 0;
    struct Ranked {
        int32_t group = -1;
        int64_t founders = 0;
        int32_t margin = 0;
        int64_t revenue = 0;
        int32_t type_id = -1;
        int32_t signature = -1;
    };
    std::vector<Ranked> ranked;
    for (int32_t g = _building_cell_offsets[cell];
         g < _building_cell_offsets[cell + 1]; ++g) {
        if (starter_group >= 0 && g != starter_group) continue;
        const int64_t founders = family_founding_founders_for_group(
            cell, g, allow_small_starter);
        if (founders <= 0) continue;
        const auto group = building_view(static_cast<size_t>(g));
        ranked.push_back({g, founders, group.realized_profit_margin_q16,
            group.last_revenue, group.type_id, group.owner_signature_id});
    }
    if (ranked.empty()) return 0;
    std::sort(ranked.begin(), ranked.end(), [](const Ranked &a, const Ranked &b) {
        return std::tie(b.margin, b.revenue, b.type_id, b.signature, a.group) <
            std::tie(a.margin, a.revenue, a.type_id, a.signature, b.group);
    });
    std::vector<Ranked> picks;
    for (const Ranked &row : ranked) {
        bool duplicate = false;
        for (const Ranked &pick : picks)
            duplicate = duplicate || (pick.type_id == row.type_id &&
                pick.signature == row.signature);
        if (duplicate) continue;
        picks.push_back(row);
        if (static_cast<int32_t>(picks.size()) >= FAMILY_FOUNDING_CARD_COUNT) break;
    }
    const bool player = family_founding_player_choice(cell);
    const auto batch = trace_hash_mix(trace_hash_mix(static_cast<uint64_t>(_seed.get()),
        static_cast<uint32_t>(cell)), static_cast<uint32_t>(milestone_index));
    const int32_t wild = static_cast<int32_t>(batch % FAMILY_FOUNDING_CARD_COUNT);
    std::vector<int32_t> used_surnames;
    std::vector<int32_t> used_effects;
    std::unordered_set<int64_t> used_ids;
    for (int32_t card = 0; card < FAMILY_FOUNDING_CARD_COUNT; ++card) {
        const Ranked &pick = picks[static_cast<size_t>(card) % picks.size()];
        const auto group = building_view(static_cast<size_t>(pick.group));
        FamilyFoundingCandidate candidate;
        uint64_t hash = 1469598103934665603ULL;
        hash = trace_hash_mix(hash, static_cast<uint64_t>(_seed.get()));
        hash = trace_hash_mix(hash, 0x464f554e44435244ULL); // "FOUNDCRD"
        hash = trace_hash_mix(hash, static_cast<uint32_t>(cell));
        hash = trace_hash_mix(hash, static_cast<uint32_t>(milestone_index));
        hash = trace_hash_mix(hash, static_cast<uint32_t>(card));
        hash = trace_hash_mix(hash, static_cast<uint64_t>(
            _next_family_founding_offer_id.get()));
        int64_t stable_id = static_cast<int64_t>(
            (hash & 0x7fffffffffffffffULL) | 1ULL);
        for (uint64_t probe = 1; _family_stable_ids.count(stable_id) != 0 ||
             used_ids.count(stable_id) != 0; ++probe)
            stable_id = static_cast<int64_t>((trace_hash_mix(hash, probe) &
                0x7fffffffffffffffULL) | 1ULL);
        used_ids.insert(stable_id);
        candidate.stable_id = stable_id;
        candidate.building_handle = group.modifier_handle;
        candidate.building_type_id = group.type_id;
        candidate.owner_signature_id = group.owner_signature_id;
        candidate.founders = pick.founders;
        const int32_t ethnicity = group.owner_signature_id >= 0 &&
            group.owner_signature_id < static_cast<int32_t>(_signatures.size())
            ? _signatures[static_cast<size_t>(group.owner_signature_id)].ethnicity_id
            : -1;
        const int32_t culture_group = resolve_family_culture_group(
            ethnicity, static_cast<uint64_t>(stable_id));
        candidate.culture_group_id = culture_group;
        auto surname_weight = [&](int32_t id, bool avoid_used) -> int64_t {
            if (_family_surname_culture_group_ids[static_cast<size_t>(id)] !=
                culture_group) return 0;
            if (avoid_used && std::find(used_surnames.begin(), used_surnames.end(),
                    id) != used_surnames.end()) return 0;
            return std::max(0, _family_surname_weights[static_cast<size_t>(id)]);
        };
        const int32_t surname_count =
            static_cast<int32_t>(_family_surname_weights.size());
        for (int32_t attempt = 0; attempt < 2 && candidate.surname_id < 0; ++attempt) {
            const bool avoid_used = attempt == 0;
            int64_t total = 0;
            for (int32_t id = 0; id < surname_count; ++id)
                total += surname_weight(id, avoid_used);
            if (total <= 0) continue;
            int64_t roll = static_cast<int64_t>(trace_hash_mix(
                trace_hash_mix(static_cast<uint64_t>(stable_id),
                    static_cast<uint64_t>(culture_group)),
                0x5355524eULL) % static_cast<uint64_t>(total));
            for (int32_t id = 0; id < surname_count; ++id) {
                const int64_t weight = surname_weight(id, avoid_used);
                if (weight <= 0) continue;
                if (roll < weight) { candidate.surname_id = id; break; }
                roll -= weight;
            }
        }
        if (candidate.surname_id < 0 && surname_count > 0) candidate.surname_id = 0;
        if (candidate.surname_id >= 0) used_surnames.push_back(candidate.surname_id);
        roll_core_family_traits(static_cast<uint64_t>(stable_id), cell, cell,
            candidate.trait_ids, candidate.trait_strength_q16);
        const std::vector<int32_t> none;
        const int32_t count = player ?
            (trace_hash_mix(batch, static_cast<uint64_t>(stable_id)) % 100 < static_cast<uint64_t>(_build_policy.dual_percent) ? 2 : 1) : -1;
        roll_random_pool_family_effects(static_cast<uint64_t>(stable_id), cell,
            allow_small_starter, none, used_effects, candidate.effect_ids, count,
            player && card != wild ? &candidate.trait_ids : nullptr);
        // Match the canonical effect order persisted by set_family_founding_effects.
        std::sort(candidate.effect_ids.begin(), candidate.effect_ids.end());
        candidate.effect_id = candidate.effect_ids.empty()
            ? -1 : candidate.effect_ids[0];
        for (int32_t eid : candidate.effect_ids)
            used_effects.push_back(eid);
        out.push_back(std::move(candidate));
    }
    return static_cast<int32_t>(out.size());
}

int32_t NativeEconomyRuntime::family_founding_auto_choice(
        const FamilyFoundingOffer &offer) const {
    if (offer.candidates.empty()) return -1;
    const int32_t ai_choice = family_founding_ai_choice(offer);
    if (ai_choice >= 0) return ai_choice;
    uint64_t hash = 1469598103934665603ULL;
    hash = trace_hash_mix(hash, static_cast<uint64_t>(_seed.get()));
    hash = trace_hash_mix(hash, 0x4155544f5049434bULL); // "AUTOPICK"
    hash = trace_hash_mix(hash, static_cast<uint64_t>(offer.offer_id));
    hash = trace_hash_mix(hash, static_cast<uint32_t>(offer.cell));
    hash = trace_hash_mix(hash, static_cast<uint32_t>(offer.milestone_index));
    return static_cast<int32_t>(hash % offer.candidates.size());
}

bool NativeEconomyRuntime::resolve_family_founding_offer(
        FamilyFoundingOffer &offer, int32_t choice_index) {
    if (!family_place_available(offer.cell, offer.offer_id)) return false;
    if (offer.source_family_handle != 0)
        return resolve_family_split_offer(offer, choice_index);
    if (choice_index < 0 ||
        choice_index >= static_cast<int32_t>(offer.candidates.size()))
        return false;
    const FamilyFoundingCandidate &candidate =
        offer.candidates[static_cast<size_t>(choice_index)];
    const int32_t cell = offer.cell;
    int32_t group_index = building_index_for_handle(candidate.building_handle);
    const bool starter = offer.milestone_index < 0;
    int64_t founders = group_index >= 0
        ? family_founding_founders_for_group(cell, group_index, starter) : 0;
    if (founders <= 0) {
        // The chosen house keeps its name, traits and effect; only the
        // founding industry is rebound to the best building still eligible.
        group_index = -1;
        std::tuple<int32_t, int64_t, int32_t, int32_t> best_key{};
        if (_building_cell_offsets.size() == static_cast<size_t>(_cell_count.get() + 1)) {
            for (int32_t g = _building_cell_offsets[cell];
                 g < _building_cell_offsets[cell + 1]; ++g) {
                const int64_t available = family_founding_founders_for_group(
                    cell, g, starter);
                if (available <= 0) continue;
                const auto group = building_view(static_cast<size_t>(g));
                const auto key = std::make_tuple(group.realized_profit_margin_q16,
                    group.last_revenue, group.type_id, group.owner_signature_id);
                if (group_index < 0 || key > best_key) {
                    group_index = g;
                    founders = available;
                    best_key = key;
                }
            }
        }
    }
    if (group_index < 0 || founders <= 0) return false;
    const auto group = building_view(static_cast<size_t>(group_index));
    const int64_t owner_slots =
        _building_types[static_cast<size_t>(group.type_id)].owner_slots_per_building;
    FamilyFoundingIdentity identity;
    identity.stable_id = candidate.stable_id;
    identity.surname_id = candidate.surname_id;
    identity.effect_id = candidate.effect_id;
    identity.effect_ids = &candidate.effect_ids;
    identity.explicit_effects = true;
    identity.trait_ids = &candidate.trait_ids;
    identity.trait_strength_q16 = &candidate.trait_strength_q16;
    const int32_t family = create_family_for_building(cell, group_index, founders, owner_slots,
        starter, &identity);
    if (family < 0) return false;
    _district_families[district_index(cell)][families_store().handle_for_index(family)] = 1;
    return true;
}

void NativeEconomyRuntime::review_family_milestone(int32_t cell, int32_t starter_group) {
    if (_family_runtime_mode.get() != 2 || cell < 0 || cell >= _cell_count.get()) return;
    if (_family_milestones_reached.size() != static_cast<size_t>(_cell_count.get()))
        _family_milestones_reached.resize(static_cast<size_t>(_cell_count.get()), 0);
    auto milestone_write = EconomyRowWriteLease::create();
    uint8_t &reached = _family_milestones_reached.borrow_row(static_cast<size_t>(cell), *milestone_write);
    auto finish_offer = [&](int32_t index) {
        if (_family_founding_offers[static_cast<size_t>(index)].status != FAMILY_FOUNDING_WAIT_POOL)
            --_district_reserved[district_index(cell)];
        const int64_t offer_id = _family_founding_offers[
            static_cast<size_t>(index)].offer_id;
        _family_founding_offers.erase(_family_founding_offers.begin() + index);
        _family_founding_choices.erase_if(
            [&](const FamilyFoundingChoiceCommand &command) {
                return command.offer_id == offer_id;
            });
        _family_founding_offer_index_dirty = true;
    };
    if (starter_group >= 0) {
        if (family_founding_offer_for_cell(cell) >= 0 ||
            !family_place_available(cell))
            return;
        FamilyFoundingOffer starter_offer;
        if (build_family_founding_candidates(
                cell, -1, starter_offer.candidates, true, starter_group) <= 0)
            return;
        if (family_founding_player_choice(cell) && starter_offer.candidates.front().effect_ids.empty())
            starter_offer.status = FAMILY_FOUNDING_WAIT_POOL;
        starter_offer.offer_id = _next_family_founding_offer_id++;
        starter_offer.cell = cell;
        starter_offer.milestone_index = -1;
        starter_offer.milestone_population = 0;
        starter_offer.created_day = _current_day.get();
        if (family_founding_player_choice(cell)) {
            if (starter_offer.status != FAMILY_FOUNDING_WAIT_POOL) ++_district_reserved[district_index(cell)];
            _family_founding_offers.push_back(std::move(starter_offer));
            _family_founding_offer_index_dirty = true;
            ++_family_offers_opened;
            return;
        }
        if (resolve_family_founding_offer(
                starter_offer, family_founding_auto_choice(starter_offer)))
            ++_family_offers_auto_resolved;
        return;
    }
    const int32_t existing = family_founding_offer_for_cell(cell);
    if (existing >= 0) {
        const bool finished = [&] {
            auto offer_write = _family_founding_offers.edit_row(static_cast<size_t>(existing));
            FamilyFoundingOffer &offer = offer_write[0];
            if (offer.status == FAMILY_FOUNDING_WAIT_POOL) {
                if (!family_place_available(cell)) return false;
                std::vector<FamilyFoundingCandidate> ready;
                const bool starter = offer.milestone_index < 0 && offer.source_family_handle == 0;
                const int32_t group = starter && !offer.candidates.empty()
                    ? building_index_for_handle(offer.candidates.front().building_handle) : -1;
                if (starter && group < 0) {
                    // The waiting starter had no reservation to return.
                    ++_family_offers_voided;
                    return true;
                }
                if (build_family_founding_candidates(cell, offer.milestone_index, ready,
                        starter, group) <= 0 || ready.front().effect_ids.empty()) return false;
                offer.candidates = std::move(ready);
                ++offer.generation;
                ++_district_reserved[district_index(cell)];
                offer.status = FAMILY_FOUNDING_OPEN;
            }
            int32_t choice = -1;
            bool automatic = false;
            if (offer.status == FAMILY_FOUNDING_SELECTED) choice = offer.chosen_index;
            else if (!family_founding_player_choice(cell)) {
                choice = family_founding_auto_choice(offer); automatic = true;
            }
            if (choice < 0) return false;
            if (resolve_family_founding_offer(offer, choice)) {
                if (offer.source_family_handle == 0 &&
                    offer.milestone_index >= 0 && reached < 255) ++reached;
                if (automatic) ++_family_offers_auto_resolved;
                return true;
            }
            offer.status = FAMILY_FOUNDING_SELECTED; offer.chosen_index = choice;
            if (++offer.failed_reviews >= FAMILY_FOUNDING_MAX_FAILED_REVIEWS) {
                ++_family_offers_voided; return true;
            }
            return false;
        }();
        if (finished) finish_offer(existing);
        return;
    }
    if (reached >= _family_milestone_populations.size()) return;
    const int64_t threshold = _family_milestone_populations[reached];
    if (_committed_cells[cell].population < threshold) return;
    if (!family_place_available(cell)) return;
    FamilyFoundingOffer offer;
    if (build_family_founding_candidates(cell, reached, offer.candidates) <= 0)
        return;
    if (family_founding_player_choice(cell) && offer.candidates.front().effect_ids.empty())
        offer.status = FAMILY_FOUNDING_WAIT_POOL;
    offer.offer_id = _next_family_founding_offer_id++;
    offer.cell = cell;
    offer.milestone_index = reached;
    offer.milestone_population = threshold;
    offer.created_day = _current_day.get();
    if (family_founding_player_choice(cell)) {
        if (offer.status != FAMILY_FOUNDING_WAIT_POOL) ++_district_reserved[district_index(cell)];
        _family_founding_offers.push_back(std::move(offer));
        _family_founding_offer_index_dirty = true;
        ++_family_offers_opened;
        return;
    }
    if (resolve_family_founding_offer(offer, family_founding_auto_choice(offer))) {
        if (reached < 255) ++reached;
        ++_family_offers_auto_resolved;
    }
}

// An issued identity can be withdrawn by a boundary change. Distinguish
// that stale UI card from a malformed request for a never-issued identity.
static bool retired_offer(int64_t id, int64_t next_id) {
    return id > 0 && id < next_id;
}

void NativeEconomyRuntime::apply_due_family_founding_choices() {
    if (!_family_founding_choices.empty()) {
        _family_founding_choices.stable_sort(
            [](const FamilyFoundingChoiceCommand &a,
               const FamilyFoundingChoiceCommand &b) {
                return std::tie(a.effective_day, a.sequence, a.submit_order) <
                    std::tie(b.effective_day, b.sequence, b.submit_order);
            });
        std::vector<FamilyFoundingChoiceCommand> retained;
        for (const FamilyFoundingChoiceCommand &command : _family_founding_choices) {
            if (command.effective_day > _current_day.get()) {
                retained.push_back(command);
                continue;
            }
            auto it = std::find_if(_family_founding_offers.begin(),
                _family_founding_offers.end(), [&](const FamilyFoundingOffer &offer) {
                    return offer.offer_id == command.offer_id;
                });
            const char *reason = it == _family_founding_offers.end() &&
                    retired_offer(command.offer_id, _next_family_founding_offer_id.get())
                ? "family_founding_offer_stale" : family_founding_choice_error(
                it - _family_founding_offers.begin(),
                command.generation, command.choice_index);
            publish_family_founding_choice_result(command.sequence, command.effective_day, reason);
            if (!_family_founding_receipts.is_empty()) {
                Dictionary receipt = _family_founding_receipts[_family_founding_receipts.size() - 1];
                if (int64_t(receipt["sequence"]) == command.sequence) {
                    receipt["choice"] = command.choice_index;
                    receipt["offer_id"] = command.offer_id;
                    if (!reason) {
                        const auto &candidate = it->candidates[command.choice_index];
                        receipt["subject"] = candidate.stable_id;
                        receipt["target_cell"] = it->cell;
                        if (candidate.surname_id >= 0 && size_t(candidate.surname_id) < _family_surname_text.size())
                            receipt["label"] = from_utf8(_family_surname_text[candidate.surname_id]);
                    }
                }
            }
            if (reason) {
                ++_family_offer_choice_rejected;
                continue;
            }
            auto offer_write = _family_founding_offers.edit_row(it - _family_founding_offers.begin());
            auto &offer = offer_write[0];
            offer.status = FAMILY_FOUNDING_SELECTED;
            offer.chosen_index = command.choice_index;
            offer.failed_reviews = 0;
        }
        _family_founding_choices.swap(retained);
    }
    if (_family_founding_choice_mode == 0) {
        for (size_t offer_row = 0; offer_row < _family_founding_offers.size(); ++offer_row) {
        auto offer_write = _family_founding_offers.edit_row(offer_row);
        FamilyFoundingOffer &offer = offer_write[0];
            if (offer.status != FAMILY_FOUNDING_OPEN) continue;
            offer.status = FAMILY_FOUNDING_SELECTED;
            offer.chosen_index = family_founding_auto_choice(offer);
            ++_family_offers_auto_resolved;
        }
    }
}

Dictionary NativeEconomyRuntime::family_founding_offers(int32_t offset,
                                                      int32_t limit) const {
    Dictionary out;
    if (!_configured) {
        out["ok"] = false;
        out["reason"] = "economy_not_configured";
        return out;
    }
    const int32_t total = static_cast<int32_t>(_family_founding_offers.size());
    const int32_t begin = std::clamp(offset, 0, total);
    const int32_t end = std::min(total, begin + std::clamp(limit, 1, 256));
    Array offers;
    for (int32_t i = begin; i < end; ++i) {
        const FamilyFoundingOffer &offer = _family_founding_offers[static_cast<size_t>(i)];
        int32_t queued_choice = -1;
        for (const FamilyFoundingChoiceCommand &command : _family_founding_choices)
            if (command.offer_id == offer.offer_id) queued_choice = command.choice_index;
        Dictionary row;
        row["offer_id"] = offer.offer_id;
        row["generation"] = static_cast<int64_t>(offer.generation);
        row["cell"] = offer.cell;
        describe_district(row, offer.cell);
        row["milestone_index"] = offer.milestone_index;
        row["milestone_population"] = offer.milestone_population;
        if (offer.status == FAMILY_FOUNDING_WAIT_POOL)
            row["reason"] = "family_effect_pool_unavailable";
        row["status"] = offer.status == FAMILY_FOUNDING_WAIT_POOL ? String("WAIT_POOL")
            : offer.status == FAMILY_FOUNDING_SELECTED ? String("SELECTED")
            : (queued_choice >= 0 ? String("SELECTED_PENDING") : String("OPEN"));
        row["chosen_index"] = offer.status == FAMILY_FOUNDING_SELECTED
            ? offer.chosen_index : queued_choice;
        row["created_day"] = offer.created_day;
        row["failed_reviews"] = offer.failed_reviews;
        row["kind"] = offer.milestone_index < 0 ? String("STARTER")
            : (offer.source_family_handle == 0 ? String("FOUNDING") : String("SPLIT"));
        row["starter"] = offer.milestone_index < 0;
        row["source_family_handle"] = static_cast<int64_t>(offer.source_family_handle);
        // Offers only persist when opened for the player; before the first
        // post-restore epoch captures country ownership, trust that origin.
        row["player_choice"] = _family_founding_choice_mode == 1 &&
            (_epoch_player_country_slot < 0 ||
             family_founding_player_choice(offer.cell));
        row["cell_population"] = offer.cell >= 0 &&
            offer.cell < static_cast<int32_t>(_committed_cells.size())
            ? _committed_cells[static_cast<size_t>(offer.cell)].population : 0;
        Array candidates;
        for (const FamilyFoundingCandidate &candidate : offer.candidates) {
            if (offer.status == FAMILY_FOUNDING_WAIT_POOL) break;
            Dictionary card;
            card["stable_id"] = candidate.stable_id;
            card["surname_index"] = candidate.surname_id;
            const bool surname_ok = candidate.surname_id >= 0 &&
                candidate.surname_id < static_cast<int32_t>(_family_surname_ids.size());
            card["surname_id"] = surname_ok
                ? from_utf8(_family_surname_ids[static_cast<size_t>(candidate.surname_id)])
                : String();
            card["surname"] = surname_ok && candidate.surname_id <
                    static_cast<int32_t>(_family_surname_text.size())
                ? from_utf8(_family_surname_text[static_cast<size_t>(candidate.surname_id)])
                : String();
            card["culture_group_id"] = candidate.culture_group_id;
            const int32_t culture = candidate.culture_group_id;
            card["culture_group_naming_format"] = culture >= 0 && culture <
                    static_cast<int32_t>(_family_culture_group_naming_formats.size())
                ? from_utf8(_family_culture_group_naming_formats[static_cast<size_t>(culture)])
                : String();
            card["culture_group_separator"] = culture >= 0 && culture <
                    static_cast<int32_t>(_family_culture_group_separators.size())
                ? from_utf8(_family_culture_group_separators[static_cast<size_t>(culture)])
                : String();
            card["culture_group_suffix"] = culture >= 0 && culture <
                    static_cast<int32_t>(_family_culture_group_suffixes.size())
                ? from_utf8(_family_culture_group_suffixes[static_cast<size_t>(culture)])
                : String();
            card["building_handle"] = static_cast<int64_t>(candidate.building_handle);
            card["building_type_index"] = candidate.building_type_id;
            card["building_type_id"] = candidate.building_type_id >= 0 &&
                    candidate.building_type_id < static_cast<int32_t>(_building_type_ids.size())
                ? from_utf8(_building_type_ids[static_cast<size_t>(candidate.building_type_id)])
                : String();
            card["owner_signature_id"] = candidate.owner_signature_id;
            const int32_t profession = candidate.owner_signature_id >= 0 &&
                    candidate.owner_signature_id < static_cast<int32_t>(_signatures.size())
                ? _signatures[static_cast<size_t>(candidate.owner_signature_id)].profession_id
                : -1;
            card["owner_profession_id"] = profession >= 0 &&
                    profession < static_cast<int32_t>(_profession_ids.size())
                ? from_utf8(_profession_ids[static_cast<size_t>(profession)]) : String();
            card["founders"] = candidate.founders;
            const int32_t primary_effect = !candidate.effect_ids.empty()
                ? candidate.effect_ids[0] : candidate.effect_id;
            card["effect_index"] = primary_effect;
            card["effect_key"] = primary_effect >= 0 &&
                    primary_effect < static_cast<int32_t>(_family_effect_keys.size())
                ? from_utf8(_family_effect_keys[static_cast<size_t>(primary_effect)])
                : String();
            PackedInt32Array effect_indices;
            PackedStringArray effect_keys;
            if (!candidate.effect_ids.empty()) {
                for (int32_t eid : candidate.effect_ids) {
                    if (eid < 0 || eid >= static_cast<int32_t>(_family_effect_keys.size()))
                        continue;
                    effect_indices.push_back(eid);
                    effect_keys.push_back(from_utf8(
                        _family_effect_keys[static_cast<size_t>(eid)]));
                }
            } else if (primary_effect >= 0 &&
                       primary_effect < static_cast<int32_t>(_family_effect_keys.size())) {
                effect_indices.push_back(primary_effect);
                effect_keys.push_back(from_utf8(
                    _family_effect_keys[static_cast<size_t>(primary_effect)]));
            }
            godot::PackedStringArray connections;
            for (int32_t eid : candidate.effect_ids) {
                if (eid < 0 || static_cast<size_t>(eid) >= _family_effect_keys.size()) continue;
                const auto &key = _family_effect_keys[eid];
                if (key == "family.effect.trade_sparks_industry" &&
                        build_partner(offer.cell, 0, "family.effect.crossroads_emporium"))
                    connections.push_back("商路织造 · 六衢商驿");
                if (key == "family.effect.colonial_tribute" &&
                        build_partner(offer.cell, 0, "family.effect.expansionism"))
                    connections.push_back("同乡远拓 · 扩张主义");
                if (key == "family.effect.valley_farm" && build_water_partner(offer.cell, 0))
                    connections.push_back("联渠共耕 · 共用水利");
            }
            card["build_connections"] = connections;
            card["effect_indices"] = effect_indices;
            card["effect_keys"] = effect_keys;
            PackedStringArray trait_keys;
            PackedInt32Array strengths;
            for (size_t t = 0; t < candidate.trait_ids.size(); ++t) {
                const int32_t trait_id = candidate.trait_ids[t];
                if (trait_id < 0 || trait_id >= static_cast<int32_t>(_family_trait_ids.size()))
                    continue;
                trait_keys.push_back(from_utf8(_family_trait_ids[static_cast<size_t>(trait_id)]));
                strengths.push_back(candidate.trait_strength_q16[t]);
            }
            card["trait_keys"] = trait_keys;
            card["trait_strength_q16"] = strengths;
            candidates.push_back(card);
        }
        row["candidates"] = candidates;
        offers.push_back(row);
    }
    out["ok"] = true;
    out["total"] = total;
    out["offset"] = begin;
    out["offers"] = offers;
    out["choice_mode"] = _family_founding_choice_mode == 0 ? String("AUTO")
                                                           : String("PLAYER");
    return out;
}

Dictionary NativeEconomyRuntime::submit_family_founding_choice(
        int64_t offer_id, int64_t generation, int32_t choice_index,
        int64_t effective_day, int64_t sequence, bool check_now) {
    Dictionary out;
    auto reject = [&](const char *reason) {
        ++_family_offer_choice_rejected;
        out["ok"] = false;
        out["reason"] = reason;
        return out;
    };
    if (!_configured) return reject("economy_not_configured");
    if (effective_day < 0 || generation < 0 || generation > UINT32_MAX)
        return reject("family_founding_command_invalid");
    if (check_now) {
        const auto it = std::find_if(_family_founding_offers.begin(),
            _family_founding_offers.end(), [offer_id](const auto &offer) {
                return offer.offer_id == offer_id;
            });
        if (it == _family_founding_offers.end() && retired_offer(offer_id, _next_family_founding_offer_id.get()))
            return reject("family_founding_offer_stale");
        if (const char *reason = family_founding_choice_error(
                it - _family_founding_offers.begin(), generation, choice_index))
            return reject(reason);
        for (const auto &command : _family_founding_choices)
            if (command.offer_id == offer_id)
                return reject("family_founding_offer_already_chosen");
    }
    FamilyFoundingChoiceCommand command;
    command.offer_id = offer_id;
    command.generation = static_cast<uint32_t>(generation);
    command.choice_index = choice_index;
    command.effective_day = effective_day;
    command.sequence = sequence;
    command.submit_order = ++_next_submit_order;
    _family_founding_choices.push_back(command);
    out["ok"] = true;
    out["request_order"] = static_cast<int64_t>(command.submit_order);
    out["pending_count"] = static_cast<int64_t>(_family_founding_choices.size());
    return out;
}

} // namespace pk
