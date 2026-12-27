// Included inside NativeEconomyRuntime::publish_country_ai_digest() in
// economy_runtime_country_ai.cpp. Collects deterministic, read-only top
// treasury-sponsored civil construction candidates for countries whose regime
// grants CAP_TREASURY_CONSTRUCTION and blocks private investment (early_clan).
{
    constexpr size_t kAiTreasuryMaxCellsPerCountry = 8u;
    constexpr size_t kAiTreasuryMaxCandidatesPerCountry = 4u;
    const std::vector<uint8_t> &food_building_types = digest->food_building_types;
    std::vector<CountryAiTreasuryBuildCandidate> &out = digest->treasury_build_candidates;
    out.clear();
    const size_t countries_tb = _epoch_country_handles.size();
    bool tb_ready = countries_tb > 0 && _country_runtime != nullptr && !_building_types.empty() &&
        _cell_count.get() > 0 &&
        _epoch_country_blocks_private_investment.size() >= countries_tb &&
        _epoch_country_political_regime_capabilities.size() >= countries_tb &&
        _epoch_cell_country.size() >= static_cast<size_t>(_cell_count.get());

    std::vector<uint8_t> eligible_country(tb_ready ? countries_tb : 0, 0);
    bool any_eligible = false;
    if (tb_ready) {
        for (size_t c = 0; c < countries_tb; ++c) {
            if (_epoch_country_handles[c] == 0) continue;
            const bool blocks_private = _epoch_country_blocks_private_investment[c] != 0;
            const bool can_treasury =
                (_epoch_country_political_regime_capabilities[c] & CountryApi::CAP_TREASURY_CONSTRUCTION) != 0u;
            if (blocks_private && can_treasury) {
                eligible_country[c] = 1;
                any_eligible = true;
            }
        }
    }
    if (any_eligible) {
    EconomyCostProbe construction_probe("publish.country_ai.treasury", _current_day.get());
    uint64_t dependency_checks = 0;
    static const bool verify_quotes = [] {
        const char *value = runtime_switch_value(RuntimeSwitch::PK_ECONOMY_MEMO_VERIFY);
        return value && std::strcmp(value, "1") == 0;
    }();
    int64_t checked_plans = 0;

    const int32_t cell_count = _cell_count.get();
    std::vector<uint8_t> cell_busy(static_cast<size_t>(cell_count), 0);
    for (const auto &lot : pending_construction()) {
        if (lot.cell >= 0 && lot.cell < cell_count)
            cell_busy[static_cast<size_t>(lot.cell)] = 1;
    }
    for (const Command &cmd : _pending_commands) {
        if (cmd.opcode == COMMAND_TREASURY_SPONSORED_BUILD &&
            cmd.i32_0 >= 0 && cmd.i32_0 < cell_count) {
            cell_busy[static_cast<size_t>(cmd.i32_0)] = 1;
        }
    }

    struct CellCandidateInfo {
        int32_t cell = -1;
        int64_t population = 0;
        int64_t unemployed = 0;
    };
    std::vector<std::vector<CellCandidateInfo>> country_cells(countries);
    int64_t sat = 0;
    for (const int32_t cell : _economy_live_cells) {
        if (cell < 0 || cell >= cell_count) continue;
        if (cell_busy[static_cast<size_t>(cell)] != 0) continue;
        const int32_t slot = _epoch_cell_country[static_cast<size_t>(cell)];
        if (slot < 0 || static_cast<size_t>(slot) >= countries ||
            eligible_country[static_cast<size_t>(slot)] == 0) {
            continue;
        }
        const int32_t market = market_store().cell_to_market[cell];
        if (market < 0 || market >= market_store().market_count.get()) continue;
        int64_t pop = 0;
        int64_t emp = 0;
        population_store().for_each_in_cell(cell, [&](int32_t pslot) {
            const int64_t p = std::max<int64_t>(0, population_store().population[pslot]);
            const int64_t e = saturating_add(
                std::max<int64_t>(0, population_store().owner_employed[pslot]),
                std::max<int64_t>(0, population_store().employee_employed[pslot]), sat);
            pop = saturating_add(pop, p, sat);
            emp = saturating_add(emp, std::min(p, e), sat);
        });
        if (pop <= 0) continue;
        const int64_t unemployed = std::max<int64_t>(0, pop - emp);
        if (unemployed <= 0) continue;
        country_cells[static_cast<size_t>(slot)].push_back({cell, pop, unemployed});
    }

    const bool has_building_index =
        _building_cell_offsets.size() == static_cast<size_t>(cell_count + 1);
    const bool has_merchants =
        _merchant_offsets.size() == static_cast<size_t>(cell_count + 1);
    std::vector<int64_t> country_stock(_good_ids.size(), 0);
    std::vector<int64_t> existing_count(_building_types.size(), 0);
    std::vector<uint8_t> existing_idle(_building_types.size(), 0);

    // Only the technology closure is country-wide. Use the same non-frozen
    // country lookup as cell_has_technology, even during a territory change.
    std::vector<int8_t> constructible(_building_types.size(), -1);
    // Only existence matters here. The fallback in treasury_build_owner_signature
    // starts at -1, so even a zero-population ethnicity with a signature qualifies.
    // If none exists, still check for an incumbent owner on this particular cell.
    std::vector<uint8_t> has_owner(_building_types.size(), 0);
    for (size_t t = 0; t < _building_types.size(); ++t) {
        const int32_t profession = _building_types[t].owner_profession_id;
        for (size_t e = 0; e < _ethnicity_ids.size(); ++e) {
            if (signature_for_profession_ethnicity(profession, static_cast<int32_t>(e)) >= 0) {
                has_owner[t] = 1;
                break;
            }
        }
    }
    std::vector<int64_t> opening_stock, trial_stock;
    int32_t technology_country = -1;
    const auto country_view = country_reads();
    for (size_t c = 0; c < countries; ++c) {
        if (eligible_country[c] == 0) continue;
        auto &cells = country_cells[c];
        if (cells.empty()) continue;
        std::sort(cells.begin(), cells.end(), [](const CellCandidateInfo &a, const CellCandidateInfo &b) {
            if (a.unemployed != b.unemployed) return a.unemployed > b.unemployed;
            if (a.population != b.population) return a.population > b.population;
            return a.cell < b.cell;
        });
        if (cells.size() > kAiTreasuryMaxCellsPerCountry)
            cells.resize(kAiTreasuryMaxCellsPerCountry);

        const uint64_t handle = _epoch_country_handles[c];
        const int32_t cost_factor = c < _epoch_country_construction_cost_factor_q16.size()
            ? _epoch_country_construction_cost_factor_q16[c] : Q16_ONE;
        for (size_t good = 0; good < country_stock.size(); ++good) {
            country_stock[good] = std::max<int64_t>(0,
                country_view.good_for_handle(
                    static_cast<int64_t>(handle), static_cast<int32_t>(good)));
        }

        std::vector<CountryAiTreasuryBuildCandidate> local_cands;
        for (const CellCandidateInfo &ci : cells) {
            const int32_t cell = ci.cell;
            const int32_t market = market_store().cell_to_market[cell];
            const bool cell_has_merchant = has_merchants &&
                _merchant_offsets[static_cast<size_t>(cell)] <
                _merchant_offsets[static_cast<size_t>(cell) + 1u];

            existing_count.assign(_building_types.size(), 0);
            existing_idle.assign(_building_types.size(), 0);
            if (has_building_index) {
                for (int32_t g = _building_cell_offsets[static_cast<size_t>(cell)];
                     g < _building_cell_offsets[static_cast<size_t>(cell) + 1u]; ++g) {
                    const auto group = building_view(static_cast<size_t>(g));
                    if (group.count <= 0 || group.type_id < 0 ||
                        static_cast<size_t>(group.type_id) >= _building_types.size()) continue;
                    existing_count[static_cast<size_t>(group.type_id)] = saturating_add(
                        existing_count[static_cast<size_t>(group.type_id)], group.count, sat);
                    if (group.operating_state != 0)
                        existing_idle[static_cast<size_t>(group.type_id)] = 1;
                }
            }

            const int32_t current_country = country_view.country_slot_for_cell(cell);
            if (technology_country != current_country) {
                std::fill(constructible.begin(), constructible.end(), int8_t{-1});
                technology_country = current_country;
            }
            // Rebuild lazily for each cell. Every independent proposal must start
            // with the same local and national balances, even after a failed plan.
            bool stock_ready = false;
            const size_t type_count = _building_types.size();
            for (size_t t = 0; t < type_count; ++t) {
                const int32_t type_id = static_cast<int32_t>(t);
                const BuildingType &type = _building_types[t];
                if (type.kind == 3) continue; // State/military buildings belong to Military AI.
                if (existing_idle[t] != 0) continue; // Do not build over idle/unprofitable shells.
                // building_constructible already checks building_available.
                if (constructible[t] < 0) {
                    constructible[t] = building_constructible(cell, type_id, false) ? 1 : 0;
                    ++dependency_checks;
                }
                if (!constructible[t]) continue;
                if (!evaluate_building_conditions(type_id, cell)) continue;
                if (!family_free_building_resources_legal(cell, type_id, 1)) continue;
                const bool owner_ok = has_owner[t] || treasury_build_owner_signature(cell, type_id) >= 0;
                if (verify_quotes && owner_ok != (treasury_build_owner_signature(cell, type_id) >= 0)) {
                    std::fprintf(stderr, "[treasury-owner-mismatch] cell=%d type=%d\n", cell, type_id);
                    std::abort();
                }
                if (!owner_ok) continue;
                if (!stock_ready) {
                    opening_stock = country_stock;
                    const auto goods = std::min<int32_t>(market_store().good_count.get(),
                        static_cast<int32_t>(opening_stock.size()));
                    for (int32_t good = 0; good < goods; ++good) {
                        const int64_t local = std::max<int64_t>(0,
                            market_store().stock[market_store().index(market, good)]);
                        opening_stock[good] = saturating_add(local, country_stock[good], sat);
                    }
                    stock_ready = true;
                }
                trial_stock = opening_stock;
                ConstructionMaterialPlan plan;
                // Passing both keeps treasury substitution rules; a trial balance
                // alone would request the market-only virtual quote preference.
                const bool feasible = plan_construction_materials(cell, type_id, 1, cost_factor,
                    plan, &country_stock, &trial_stock);
                if (verify_quotes) {
                    ConstructionMaterialPlan reference;
                    const bool expected = plan_construction_materials(cell, type_id, 1,
                        cost_factor, reference, &country_stock);
                    ++checked_plans;
                    if (feasible != expected || plan.feasible != reference.feasible ||
                        plan.failed_group != reference.failed_group || plan.total_cost != reference.total_cost ||
                        plan.good_ids != reference.good_ids || plan.quantities != reference.quantities) {
                        std::fprintf(stderr, "[treasury-plan-mismatch] cell=%d type=%d\n", cell, type_id);
                        std::abort();
                    }
                }
                if (!feasible) continue;
                bool stock_ok = true;
                int64_t total_cash = 0;
                GoodsBill bill;
                for (size_t m = 0; m < plan.good_ids.size(); ++m) {
                    const int32_t good = plan.good_ids[m];
                    const int64_t req = plan.quantities[m];
                    const int64_t from_treasury = std::min<int64_t>(req,
                        (good >= 0 && static_cast<size_t>(good) < country_stock.size())
                            ? country_stock[static_cast<size_t>(good)] : 0);
                    const int64_t from_market = req - from_treasury;
                    if (from_market > 0) {
                        const int64_t lane = market_store().index(market, good);
                        if (market_store().stock[lane] < from_market) {
                            stock_ok = false;
                            break;
                        }
                        total_cash = saturating_add(total_cash,
                            bill.add(from_market, market_store().price[lane], sat), sat);
                    }
                }
                if (!stock_ok) continue;
                if (total_cash > 0 && !cell_has_merchant) continue;

                // Estimate daily revenue and input/maintenance cost at local market prices.
                int64_t expected_rev = 0;
                GoodsBill rev_bill;
                for (int32_t i = 0; i < type.output_count; ++i) {
                    const GoodAmount &item = _building_outputs[static_cast<size_t>(type.output_begin + i)];
                    if (item.good_id < 0 || item.quantity <= 0) continue;
                    const int64_t lane = market_store().index(market, item.good_id);
                    expected_rev = saturating_add(expected_rev,
                        rev_bill.add(item.quantity, market_store().price[lane], sat), sat);
                }
                int64_t expected_cost = 0;
                GoodsBill cost_bill;
                for (int32_t i = 0; i < type.input_count; ++i) {
                    const auto &item = _building_inputs[static_cast<size_t>(type.input_begin + i)];
                    if (item.preferred_good_id < 0 || item.quantity <= 0) continue;
                    const int64_t lane = market_store().index(market, item.preferred_good_id);
                    expected_cost = saturating_add(expected_cost,
                        cost_bill.add(item.quantity, market_store().price[lane], sat), sat);
                }
                for (int32_t i = 0; i < type.maintenance_count; ++i) {
                    const GoodAmount &item = _building_maintenance_goods[static_cast<size_t>(type.maintenance_begin + i)];
                    if (item.good_id < 0 || item.quantity <= 0) continue;
                    const int64_t lane = market_store().index(market, item.good_id);
                    expected_cost = saturating_add(expected_cost,
                        cost_bill.add(item.quantity, market_store().price[lane], sat), sat);
                }

                const uint8_t is_food = (t < food_building_types.size() && food_building_types[t] != 0) ? 1u : 0u;
                const int64_t net_margin = expected_rev - expected_cost;
                if (net_margin <= 0 && !is_food) continue;

                int64_t jobs_cap = std::max<int64_t>(0, type.owner_slots_per_building);
                for (int32_t i = 0; i < type.employee_count; ++i) {
                    jobs_cap = saturating_add(jobs_cap,
                        std::max<int64_t>(0, _building_employee_roles[static_cast<size_t>(type.employee_begin + i)].slots_per_building),
                        sat);
                }
                const int64_t absorbed = std::min(ci.unemployed, std::max<int64_t>(1, jobs_cap));
                int64_t score = std::max<int64_t>(1, net_margin);
                score = saturating_add(score, saturating_mul(absorbed, 1000, sat), sat);
                if (is_food) score = saturating_add(score, 5000, sat);
                // Mild diversity penalty when the cell already has copies of this type.
                if (existing_count[t] > 0) {
                    score = std::max<int64_t>(1, score * 10 / (10 + std::min<int64_t>(existing_count[t], 20)));
                }
                if (score <= 0) score = 1;

                CountryAiTreasuryBuildCandidate cand;
                cand.country_handle = handle;
                cand.cell = cell;
                cand.type_id = type_id;
                cand.cash_required = total_cash;
                cand.score = score;
                cand.is_food = is_food;
                local_cands.push_back(cand);
            }
        }

        std::sort(local_cands.begin(), local_cands.end(),
            [](const CountryAiTreasuryBuildCandidate &a, const CountryAiTreasuryBuildCandidate &b) {
                if (a.score != b.score) return a.score > b.score;
                if (a.is_food != b.is_food) return a.is_food > b.is_food;
                if (a.cash_required != b.cash_required) return a.cash_required < b.cash_required;
                if (a.cell != b.cell) return a.cell < b.cell;
                return a.type_id < b.type_id;
            });
        if (local_cands.size() > kAiTreasuryMaxCandidatesPerCountry)
            local_cands.resize(kAiTreasuryMaxCandidatesPerCountry);
        for (const auto &cand : local_cands) out.push_back(cand);
    }

    if (verify_quotes) EconomyCostProbe::record("publish.treasury.checked_plans",
        _current_day.get(), 0.0, checked_plans);
    construction_probe.set_work(dependency_checks);
    std::sort(out.begin(), out.end(),
        [](const CountryAiTreasuryBuildCandidate &a, const CountryAiTreasuryBuildCandidate &b) {
            if (a.country_handle != b.country_handle) return a.country_handle < b.country_handle;
            if (a.score != b.score) return a.score > b.score;
            if (a.is_food != b.is_food) return a.is_food > b.is_food;
            if (a.cash_required != b.cash_required) return a.cash_required < b.cash_required;
            if (a.cell != b.cell) return a.cell < b.cell;
            return a.type_id < b.type_id;
        });
    }
}
