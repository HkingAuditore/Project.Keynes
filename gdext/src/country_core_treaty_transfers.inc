    case 23: // transfer cash between countries
    case 24: { // transfer goods between countries
        if (!country_core_validate_target(state, command, slot, error)) return false;
        RuntimeCountryCommand receiver_command = command;
        receiver_command.target_handle =
            (static_cast<uint64_t>(static_cast<uint32_t>(command.aux)) << 32u) |
            static_cast<uint64_t>(static_cast<uint32_t>(command.cell));
        int32_t receiver = -1;
        if (!country_core_validate_target(state, receiver_command, receiver, error))
            return false;
        if (receiver == slot || command.value <= 0) {
            error = "country_transfer_between_command_invalid";
            return false;
        }
        if (command.opcode == 23) {
            int64_t &from = state.country_cash[static_cast<size_t>(slot)];
            int64_t &to = state.country_cash[static_cast<size_t>(receiver)];
            // domain 1: the whole sum or nothing (gifts and paid treaties). A
            // short purse is a zero transfer, never a failed day.
            const int64_t moved = command.domain == 1 && from < command.value ? 0
                : std::min(command.value, std::max<int64_t>(0, from));
            if (moved > std::numeric_limits<int64_t>::max() - to) {
                error = "country_treasury_overflow";
                return false;
            }
            from -= moved;
            to += moved;
            plan.transferred[command.request_id] = moved;
        } else {
            if (command.domain < 0 || command.domain >= static_cast<int32_t>(state.good_count)) {
                error = "country_transfer_between_command_invalid";
                return false;
            }
            const size_t from_index = static_cast<size_t>(slot) * state.good_count +
                static_cast<size_t>(command.domain);
            const size_t to_index = static_cast<size_t>(receiver) * state.good_count +
                static_cast<size_t>(command.domain);
            if (from_index >= state.country_goods.size() ||
                to_index >= state.country_goods.size()) {
                error = "country_transfer_between_command_invalid";
                return false;
            }
            const int64_t moved = std::min(
                command.value, std::max<int64_t>(0, state.country_goods[from_index]));
            if (moved > std::numeric_limits<int64_t>::max() - state.country_goods[to_index]) {
                error = "country_treasury_overflow";
                return false;
            }
            state.country_goods[from_index] -= moved;
            state.country_goods[to_index] += moved;
            plan.transferred[command.request_id] = moved;
        }
        ++state.country_state_version[static_cast<size_t>(slot)];
        ++state.country_state_version[static_cast<size_t>(receiver)];
        plan.header.dirty_families |= RUNTIME_DIRTY_COUNTRY_STATE;
        return true;
    }
    case 27: { // annex country: victim = target_handle, annexer = cell/aux
        int32_t victim = -1;
        if (!country_core_validate_target(state, command, victim, error)) return false;
        RuntimeCountryCommand annexer_command = command;
        annexer_command.target_handle =
            (static_cast<uint64_t>(static_cast<uint32_t>(command.aux)) << 32u) |
            static_cast<uint64_t>(static_cast<uint32_t>(command.cell));
        int32_t annexer = -1;
        if (!country_core_validate_target(state, annexer_command, annexer, error))
            return false;
        if (annexer == victim) {
            error = "country_annex_command_invalid";
            return false;
        }
        const size_t v = static_cast<size_t>(victim);
        const size_t a = static_cast<size_t>(annexer);
        const size_t goods = state.good_count;
        if ((v + 1u) * goods > state.country_goods.size() ||
            (a + 1u) * goods > state.country_goods.size() ||
            state.country_cash[v] > std::numeric_limits<int64_t>::max() - state.country_cash[a]) {
            error = "country_annex_assets_invalid";
            return false;
        }
        for (size_t good = 0; good < goods; ++good) {
            if (state.country_goods[v * goods + good] >
                std::numeric_limits<int64_t>::max() - state.country_goods[a * goods + good]) {
                error = "country_annex_assets_invalid";
                return false;
            }
        }
        int32_t moved_cells = 0;
        for (size_t cell = 0; cell < state.cell_country_slot.size(); ++cell) {
            if (state.cell_country_slot[cell] != victim) continue;
            state.cell_country_slot[cell] = annexer;
            state.cell_admin_manual_release.erase(
                std::remove_if(
                    state.cell_admin_manual_release.begin(),
                    state.cell_admin_manual_release.end(),
                    [&](const std::pair<int32_t, int32_t> &entry) {
                        return entry.first == static_cast<int32_t>(cell);
                    }),
                state.cell_admin_manual_release.end());
            if (cell < state.cell_tax_policy_ids.size())
                state.cell_tax_policy_ids[cell] = 0;
            ++moved_cells;
        }
        // The seat of a fallen state marks its heir: country_core_settling_slot.
        if (v < state.capital_cell.size()) {
            int32_t &seat = state.capital_cell[v];
            const auto &owners = state.cell_country_slot;
            if (seat < 0 || static_cast<size_t>(seat) >= owners.size() || owners[static_cast<size_t>(seat)] != annexer) {
                const auto land = std::find(owners.begin(), owners.end(), annexer);
                seat = land == owners.end() ? -1 : static_cast<int32_t>(land - owners.begin());
            }
        }
        state.territory_count[a] += moved_cells;
        plan.transferred[command.request_id] = moved_cells; // excludes cells already ceded
        state.territory_count[v] = 0;
        state.country_cash[a] += state.country_cash[v];
        state.country_cash[v] = 0;
        for (size_t good = 0; good < goods; ++good) {
            state.country_goods[a * goods + good] += state.country_goods[v * goods + good];
            state.country_goods[v * goods + good] = 0;
        }
        for (uint32_t word = 0; word < state.technology_words; ++word) {
            const size_t index = v * state.technology_words + word;
            if (index < state.country_pending_technologies.size())
                state.country_pending_technologies[index] = 0;
        }
        for (size_t i = 0; i < RUNTIME_COUNTRY_RESEARCH_DOMAIN_COUNT * COUNTRY_QUEUE_SLOTS; ++i) {
            const size_t index = v * RUNTIME_COUNTRY_RESEARCH_DOMAIN_COUNT * COUNTRY_QUEUE_SLOTS + i;
            if (index < state.research_queues.size()) state.research_queues[index] = -1;
        }
        for (size_t i = 0; i < RUNTIME_COUNTRY_RESEARCH_DOMAIN_COUNT; ++i) {
            const size_t index = v * RUNTIME_COUNTRY_RESEARCH_DOMAIN_COUNT + i;
            if (index < state.research_queue_lengths.size())
                state.research_queue_lengths[index] = 0;
        }
        if (v < state.research_deferred_points.size())
            state.research_deferred_points[v] = 0;
        if (v < state.research_peer_flags.size() / std::max<uint32_t>(state.technology_count, 1u)) {
            for (uint32_t technology = 0; technology < state.technology_count; ++technology)
                state.research_peer_flags[v * state.technology_count + technology] = 0;
        }
        auto &active_slots = state.research_active_country_slots;
        active_slots.erase(std::remove(active_slots.begin(), active_slots.end(), victim),
                           active_slots.end());
        state.country_active[v] = 0;
        ++state.country_generation[v];
        ++state.country_state_version[v];
        ++state.country_state_version[a];
        pod_recompute_country_districts(state, catalog, victim);
        pod_recompute_country_districts(state, catalog, static_cast<int32_t>(a));
        plan.header.dirty_families |= RUNTIME_DIRTY_COUNTRY_TERRITORY |
                                      RUNTIME_DIRTY_COUNTRY_STATE;
        return true;
    }
