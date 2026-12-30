#include "economy_runtime.h"

#include <algorithm>
#include <map>
#include <set>
#include <tuple>

namespace pk {
using namespace godot;

// Owned by Economy. Never run a quote while a settlement is still being planned.
// Expose only our residents, settled industry totals and visible frontier cells.
Dictionary NativeEconomyRuntime::council_facts(int64_t country, int32_t capital,
        const PackedInt32Array &cells, const std::vector<uint8_t> &visible,
        int64_t day, int64_t year) {
    Dictionary out;
    if (!_bootstrapped || _fatal || _epoch_active || _restore.active || !_country_runtime ||
        !country_reads().valid_handle(country) || year <= 0) return out;
    const auto allocation = _country_procurement.find(uint64_t(country));
    if (allocation != _country_procurement.end() && _sample_day >= 0 && _sample_day <= day) {
        const auto &state = allocation->second;
        Dictionary budget, policy;
        Array orders;
        for (const auto &receipt : _committed_budgets) {
            if (receipt.country != uint64_t(country) || receipt.sample_day != _sample_day) continue;
            Dictionary order;
            order["sequence"] = receipt.sequence;
            order["effective_day"] = receipt.effective_day;
            orders.push_back(order);
        }
        policy["treasury_share_bp"] = state.treasury_share_bp;
        policy["research_share_bp"] = state.research_share_bp;
        policy["era_share_bp"] = state.era_share_bp;
        policy["colonization_share_bp"] = state.colonization_share_bp;
        PackedInt64Array daily, paid;
        for (int64_t value : {state.national_daily, state.research_daily, state.era_daily, state.colonization_daily}) daily.push_back(value);
        // At the next freeze the previous counters become final. Never use a
        // partial current period or add the treasury limit to actual expenses.
        for (int64_t value : {state.research_cash_last_epoch, state.era_last_epoch_cash, state.colonization_cash_last_epoch}) paid.push_back(value);
        budget["sample"] = _sample_day;
        budget["orders"] = orders;
        budget["applied"] = policy;
        budget["daily"] = daily;
        budget["previous_paid"] = paid;
        out["procurement"] = budget;
    }
    const auto domestic = [&](int32_t cell) {
        return cell >= 0 && cell < _cell_count.get() && country_reads().country_handle_for_cell(cell) == country;
    };
    const auto id_for = [&](int32_t type) {
        return type >= 0 && size_t(type) < _building_type_ids.size()
            ? String::utf8(_building_type_ids[type].c_str()) : String();
    };
    // A funded queue can still receive no deliveries. For the next step, use
    // the actual output recipes and a new one-unit capital quote. A lack of
    // purchases alone does not prove why the market failed to supply points.
    if (domestic(capital) && out.has("procurement") && allocation->second.research_daily > 0 &&
            allocation->second.research_cash_last_epoch == 0) {
        const auto points = country_reads().technology_points_good_id();
        PackedInt32Array producers;
        for (int32_t id = 0; points >= 0 && size_t(id) < _building_types.size(); ++id) {
            const auto &type = _building_types[id];
            if (type.kind == 3) continue;
            for (int j = 0; j < type.output_count; ++j) {
                if (_building_outputs[type.output_begin + j].good_id != points) continue;
                if (building_available(capital, id, false) && building_constructible(capital, id, false)) producers.push_back(id);
                break;
            }
        }
        if (!producers.is_empty()) {
            const Dictionary quotes = treasury_construction_quotes(country, capital, producers, 1);
            if (bool(quotes.get("ok", false))) {
                const PackedInt64Array existing = quotes["existing_counts"], pending = quotes["pending_counts"], ordered = quotes["ordered_counts"];
                const PackedInt64Array cash = quotes["cash_required"], stock = quotes["material_available"], needed = quotes["material_market"];
                const PackedStringArray reasons = quotes["reason_codes"];
                const PackedInt32Array offsets = quotes["material_offsets"], goods = quotes["material_good_ids"];
                Dictionary option;
                for (int i = 0; i < producers.size(); ++i) {
                    // If production already exists, inspect it before adding more.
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
                    Dictionary budget = out["procurement"];
                    budget["source"] = option;
                }
            }
        }
    }
    PackedInt64Array deaths;
    for (const auto &[cell, id] : _settled_person_deaths) if (domestic(cell)) deaths.push_back(id);
    out["deaths"] = deaths;
    // A successful choice reserves a candidate. Only a matching domestic
    // identity in the committed family registry proves that it was founded.
    PackedInt64Array founded, reviewing;
    const auto &families = families_store();
    for (size_t i = 0; i < families.active.size(); ++i)
        if (families.active[i] && domestic(families.home_cell[i])) founded.push_back(families.stable_id[i]);
    for (const auto &offer : _family_founding_offers)
        if (domestic(offer.cell) && offer.status == FAMILY_FOUNDING_SELECTED) reviewing.push_back(offer.offer_id);
    out["founded"] = founded;
    out["reviewing"] = reviewing;
    Array people;
    std::map<int64_t, PackedInt32Array> family_types;
    const auto &persons = persons_store();
    for (size_t i = 0; i < persons.active.size(); ++i) {
        if (!persons.active[i]) continue;
        int32_t slot = -1;
        if (!population_store().valid_handle(persons.cohort_handle[i], slot) ||
            !domestic(population_store().page_cell[slot / COHORT_PAGE_SIZE])) continue;
        const Dictionary source = notable_person_snapshot(persons.handle_for_index(static_cast<int32_t>(i)));
        if (!bool(source.get("ok", false)) || bool(source.get("in_transit", false))) continue;
        Dictionary person;
        for (const char *key : {"stable_id", "surname", "given_name", "name_disambiguator", "profession_id",
                "family_handle", "building_type_id", "job_kind", "culture_group_naming_format", "culture_group_separator"})
            person[key] = source[key];
        // Only the date of recognition is a saved event. Birth precedes it by
        // whole years and a distinct fraction of a year, even for a founder.
        const int64_t elapsed = year > 1 ? 1 + (year - 1) * int64_t(source["birthday_phase"]) / 65536 : 0;
        const int64_t birth = int64_t(source["notable_since_day"]) - year * int64_t(source["age_at_recognition"]) - elapsed;
        person["birth_day"] = birth;
        person["retirement_day"] = birth + 65 * year;
        person["age"] = (day - birth) / year;
        const int64_t family = person["family_handle"];
        if (!family_types.count(family)) {
            auto &held = family_types[family];
            for (int32_t at = 0;; at += 256) {
                const Dictionary assets = family_industries(family, at, 256);
                const PackedInt32Array types = assets.get("building_type_ids", PackedInt32Array());
                const PackedInt32Array locations = assets.get("cell_indices", PackedInt32Array());
                for (int32_t k = 0; k < types.size() && k < locations.size(); ++k)
                    if (domestic(locations[k]) && !held.has(types[k])) held.push_back(types[k]);
                if (!bool(assets.get("has_more", false)) || types.is_empty()) break;
            }
        }
        person["holdings"] = family_types[family];
        person["work"] = id_for(int32_t(person["building_type_id"]));
        people.push_back(person);
    }
    out["people"] = people;
    Array active;
    std::set<int32_t> destinations;
    for (int32_t offset = 0;; offset += 256) {
        const Dictionary list = family_expeditions(country, offset, 256);
        const PackedInt64Array handles = list.get("expedition_handles", PackedInt64Array());
        const PackedInt32Array targets = list.get("target_cells", PackedInt32Array());
        const PackedInt32Array states = list.get("states", PackedInt32Array());
        const PackedInt64Array due = list.get("due_days", PackedInt64Array());
        for (int32_t i = 0; i < handles.size(); ++i) {
            Dictionary mission;
            mission["subject"] = handles[i];
            mission["cell"] = targets[i];
            mission["due"] = due[i];
            mission["stage"] = states[i] == 4 ? "PREPARING" : states[i] == 3 ? "RETURNING" : "STARTED";
            if (states[i] != 3) destinations.insert(targets[i]);
            active.push_back(mission);
        }
        if (!bool(list.get("has_more", false)) || handles.is_empty()) break;
    }
    out["active"] = active;
    Array frontier;
    // Bound route work independently of world area. No foreign or unseen cell can be proposed.
    if (domestic(capital) && visible.size() == size_t(_cell_count.get()) &&
            _trade_topology.ready && _trade_topology.neighbors.size() == visible.size() * 6u) {
        std::vector<std::tuple<int32_t,int32_t,int32_t,int64_t>> routes;
        std::set<int32_t> tried;
        const auto nearby = [&](int32_t from) {
            for (int side = 0; side < 6 && tried.size() < 12 && routes.size() < 4; ++side) {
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
        nearby(capital);
        for (int32_t i = 0; i < cells.size() && tried.size() < 12 && routes.size() < 4; ++i)
            if (domestic(cells[i]) && cells[i] != capital) nearby(cells[i]);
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
    // Use the same funded shortage signal and 25% threshold as the goods
    // dossier. A dormant lane or an unaffordable wish is not a stockout.
    Dictionary shortage;
    if (domestic(capital)) {
        const auto &markets = market_store();
        const int32_t market = markets.cell_to_market[capital];
        if (market >= 0 && market < markets.market_count.get()) {
            int64_t best = Q16_ONE / 4 - 1;
            for (int32_t good = 0; good < markets.good_count.get(); ++good) {
                const auto index = markets.index(market, good);
                const int64_t gap = markets.last_shortage_q16[index];
                if (gap <= best || markets.demand_ema[index] <= 0) continue;
                best = gap;
                shortage["good"] = good;
                shortage["percent"] = (gap * 100 + Q16_ONE / 2) / Q16_ONE;
            }
        }
    }
    out["shortage"] = shortage;
    Dictionary industry;
    std::set<int32_t> sampled;
    for (int32_t n = -1; n < cells.size(); ++n) {
        const int32_t cell = n < 0 ? capital : cells[n];
        if (!domestic(cell) || !sampled.insert(cell).second || _building_cell_offsets.size() !=
            size_t(_cell_count.get()) + 1u) continue;
        int64_t jobs = 0, filled = 0, saturated = 0;
        Dictionary types;
        std::map<int32_t, int32_t> local_users;
        for (int g = _building_cell_offsets[cell]; g < _building_cell_offsets[cell + 1]; ++g) {
            const auto group = building_view(size_t(g));
            if (group.count <= 0 || group.type_id < 0) continue;
            int64_t capacity = 0, employed = 0;
            group_job_totals(group, capacity, employed, saturated);
            jobs += capacity;
            filled += employed;
            const int32_t type = group.type_id;
            Dictionary stats = types.get(type, Dictionary());
            if (stats.is_empty() && size_t(type) < _building_types.size()) {
                const auto &recipe = _building_types[type];
                int64_t seats = recipe.owner_slots_per_building;
                for (int32_t i = 0; i < recipe.employee_count; ++i)
                    seats += _building_employee_roles[recipe.employee_begin + i].slots_per_building;
                stats["seats"] = seats;
                for (int32_t i = 0; i < recipe.input_count; ++i) {
                    const auto &input = _building_inputs[recipe.input_begin + i];
                    if (input.quantity <= 0) continue;
                    if (input.preferred_good_id >= 0) local_users.emplace(input.preferred_good_id, type);
                    for (int32_t j = 0; j < input.candidate_count; ++j)
                        local_users.emplace(_building_input_candidates[input.candidate_begin + j].good_id, type);
                }
                const int32_t market = market_store().cell_to_market[cell];
                const int32_t good = recipe.output_count > 0 ? _building_outputs[recipe.output_begin].good_id : -1;
                if (market >= 0 && market < market_store().market_count.get() && good >= 0 && good < market_store().good_count.get()) {
                    const auto lane = market_store().index(market, good);
                    stats["product"] = good;
                    stats["market"] = market;
                    stats["stock"] = market_store().stock[lane];
                    stats["demand"] = market_store().demand_ema[lane];
                }
            }
            stats["count"] = int64_t(stats.get("count", 0)) + group.count;
            stats["filled"] = int64_t(stats.get("filled", 0)) + employed;
            stats["output"] = int64_t(stats.get("output", 0)) + group.last_output;
            stats["sold"] = int64_t(stats.get("sold", 0)) + group.last_sold;
            stats["retained"] = int64_t(stats.get("retained", 0)) +
                std::max<int64_t>(0, group.last_output - group.last_sold - group.last_discarded);
            stats["stamp"] = _cell_last_settlement_day[cell];
            stats["id"] = id_for(type);
            types[type] = stats;
        }
        const Array type_ids = types.keys();
        PackedInt32Array candidates;
        for (int i = 0; i < type_ids.size(); ++i) {
            Dictionary stats = types[type_ids[i]];
            const int32_t product = stats.get("product", -1);
            auto user = local_users.find(product);
            if (user != local_users.end() && user->second != int32_t(type_ids[i])) stats["processor"] = user->second;
            // Quote alternatives in a single read against the same treasury.
            // Restrict the slate to already operating, player-visible civilian types.
            const int32_t id = type_ids[i];
            if (cell == capital && candidates.size() < 12 && size_t(id) < _building_types.size() && _building_types[id].kind != 3)
                candidates.push_back(id);
        }
        if (!candidates.is_empty()) {
            const Dictionary offers = treasury_construction_quotes(country, cell, candidates, 1);
            const PackedByteArray allowed = offers.get("eligible", PackedByteArray());
            const PackedInt64Array quote = offers.get("cash_required", PackedInt64Array());
            const PackedInt64Array goods = offers.get("treasury_goods_used", PackedInt64Array());
            const PackedStringArray reason = offers.get("reason_codes", PackedStringArray());
            for (int i = 0; i < candidates.size() && i < allowed.size() && i < quote.size() && i < goods.size(); ++i) {
                Dictionary stats = types[candidates[i]];
                stats["eligible"] = allowed[i] != 0;
                if (allowed[i]) {
                    stats["quote"] = quote[i];
                    stats["materials"] = goods[i];
                } else if (i < reason.size()) stats["blocked"] = reason[i];
            }
        }
        industry[cell] = types;
        if (cell == capital) {
            const auto pop = population_cell_summary(cell);
            out["unemployed"] = pop.get("unemployed_population", 0);
            out["vacancies"] = std::max<int64_t>(0, jobs - filled);
            out["settlement"] = _cell_last_settlement_day[cell];
        }
    }
    out["industry"] = industry;
    Dictionary schedule;
    for (const auto project : pending_construction()) {
        if (!sampled.count(project.cell) || project.sequence <= 0) continue;
        Dictionary site = schedule.get(project.cell, Dictionary());
        Dictionary type = site.get(project.type_id, Dictionary());
        type[project.sequence] = project.ready_day;
        site[project.type_id] = type;
        schedule[project.cell] = site;
    }
    out["schedule"] = schedule;
    // A neighbouring investment or a demolition on the same date can make
    // net building counts misleading. Only report a committed order as built.
    Dictionary completed;
    for (const auto &done : _published_completions) {
        if (done.day != day || !sampled.count(done.cell)) continue;
        Dictionary site = completed.get(done.cell, Dictionary());
        Dictionary type = site.get(done.type, Dictionary());
        type[done.sequence] = done.units;
        site[done.type] = type;
        completed[done.cell] = site;
    }
    out["completed_orders"] = completed;
    return out;
}
} // namespace pk
