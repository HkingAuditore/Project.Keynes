#include "economy_runtime.h"

#include <algorithm>
#include <map>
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
    if (domestic(capital) && visible.size() == size_t(_cell_count.get()) &&
            _trade_topology.ready && _trade_topology.neighbors.size() == visible.size() * 6u) {
        std::set<int32_t> destinations;
        for (int32_t offset = 0;; offset += 256) {
            const Dictionary list = family_expeditions(country, offset, 256);
            const PackedInt32Array targets = list.get("target_cells", PackedInt32Array());
            const PackedInt32Array states = list.get("states", PackedInt32Array());
            for (int32_t i = 0; i < targets.size() && i < states.size(); ++i) {
                if (states[i] != 3) destinations.insert(targets[i]);
            }
            if (!bool(list.get("has_more", false)) || targets.is_empty()) break;
        }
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

    // 3. Worst market shortage (>= 25% unmet demand) across focus cities.
    Dictionary shortage;
    const auto &markets = market_store();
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
                shortage["good"] = good;
                shortage["cell"] = city;
                shortage["percent"] = (gap * 100 + Q16_ONE / 2) / Q16_ONE;
            }
        }
    }
    out["shortage"] = shortage;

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
