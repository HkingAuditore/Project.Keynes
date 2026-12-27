    // Military consumes state lots in ledger order. An unavailable ledger
    // must preserve the prior digest, while an empty answer clears it.
    {
        auto runtime = std::make_unique<NativeEconomyRuntime>();
        auto &ledger = *runtime;
        std::vector<int32_t> cells{9}, types{9}, roles{9};
        std::vector<int64_t> units{9};
        auto read = [&]() {
            return ledger.military_read_state_buildings(cells, types, roles, units);
        };
        auto empty = [&]() {
            return cells.empty() && types.empty() && roles.empty() && units.empty();
        };
        if (read() || !empty()) {
            error = "military_building_ledger_not_ready";
            return false;
        }
        ledger._bootstrapped = true;
        ledger._cell_count = 8;
        if (!read() || !empty()) {
            error = "military_building_empty_ledger";
            return false;
        }
        ledger._building_types.resize(3);
        ledger._building_types[1].kind = ledger._building_types[2].kind = 3;
        ledger._building_types[1].state_role = 4;
        ledger._building_types[2].state_role = 2;
        auto add = [&](int32_t cell, int32_t type, int64_t count) {
            NativeEconomyRuntime::BuildingGroup lot;
            lot.cell = cell;
            lot.type_id = type;
            lot.count = count;
            ledger.append_building_group(lot);
        };
        add(1, 0, 7);
        add(2, 2, 3);
        add(2, 1, 0);
        add(3, -1, 1);
        add(4, 3, 1);
        add(5, 1, 5000000000LL);
        if (!read() || cells != std::vector<int32_t>{2, 5} ||
                types != std::vector<int32_t>{2, 1} ||
                roles != std::vector<int32_t>{2, 4} ||
                units != std::vector<int64_t>{3, 5000000000LL}) {
            error = "military_building_ledger_order_or_units";
            return false;
        }
        ledger._save.active = true;
        if (read() || !empty()) {
            error = "military_building_ledger_during_save";
            return false;
        }
        ledger._save.active = false;
        ledger._restore.active = true;
        if (read() || !empty()) {
            error = "military_building_ledger_during_restore";
            return false;
        }
    }

    // Supply quotes keep good-major / market-minor order, even when the
    // market anchors run backwards. A zero-stock unlocked good can quote
    // unmet demand. A locked good must have stock to enter the digest.
    {
        auto runtime = std::make_unique<NativeEconomyRuntime>();
        auto &r = *runtime;
        r._cell_count = 4;
        r._merchant_profession_id = 0;
        r._signatures = {{0, 0, 0}};
        r._good_ids = {"food", "locked"};
        r._good_technology_offsets = {0, 0, 1};
        r._good_required_technologies = {0};
        auto &market = r.market_store();
        market.market_count = 3;
        market.good_count = 2;
        market.cell_to_market = {2, 1, 0, 0};
        market.stock = {0, 0, 0, 0, 0, 0};
        market.price = {0, 0, 0, 0, 0, 0};
        auto set = [&](int32_t m, int32_t good, int64_t stock, int32_t price) {
            const auto idx = market.index(m, good);
            market.stock.write_scalar(idx, stock, r.market_mutation_sink());
            market.price.write_scalar(idx, price, r.market_mutation_sink());
        };
        set(0, 0, 0, 11);
        set(0, 1, 16, 12);
        set(1, 0, 999, 13);
        set(2, 0, 9, 14);
        set(2, 1, 0, 15);
        r._market_anchor_cells = {3, 1, 0};
        auto &people = r.population_store();
        people.clear(4);
        const auto a = people.allocate_slot(2, 0);
        const auto b = people.allocate_slot(0, 0);
        if (a < 0 || b < 0) {
            error = "military_market_merchant_setup";
            return false;
        }
        people.population.write_scalar(a, 1, r.market_mutation_sink());
        people.population.write_scalar(b, 1, r.market_mutation_sink());
        r._market_merchant_offsets = {0, 1, 1, 2};
        r._market_merchant_slots = {a, b};
        std::vector<int32_t> cells, goods;
        std::vector<int64_t> sellable, prices;
        std::vector<uint8_t> stocked;
        auto read = [&](const std::vector<int32_t> &requested) {
            r.military_read_markets(requested, cells, goods, sellable, prices, stocked);
        };
        read({-1, 0, 1, 2});
        if (cells != std::vector<int32_t>{3, 0, 3} ||
                goods != std::vector<int32_t>{0, 0, 1} ||
                sellable != std::vector<int64_t>{0, 8, 14} ||
                prices != std::vector<int64_t>{11, 14, 12} ||
                stocked != std::vector<uint8_t>{0, 1, 1}) {
            error = "military_market_sparse_quotes";
            return false;
        }
        people.population.write_scalar(a, 0, r.market_mutation_sink());
        read({1, 0});
        if (cells != std::vector<int32_t>{0} || goods != std::vector<int32_t>{0} ||
                sellable != std::vector<int64_t>{8} || prices != std::vector<int64_t>{14} ||
                stocked != std::vector<uint8_t>{1}) {
            error = "military_market_stale_merchant";
            return false;
        }
        read({});
        if (!cells.empty() || !goods.empty() || !sellable.empty() ||
                !prices.empty() || !stocked.empty()) {
            error = "military_market_stale_rows";
            return false;
        }
    }
