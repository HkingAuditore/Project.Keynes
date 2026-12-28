#include "country_runtime_slice_commands_preflight_apply_staged_state.inc"
    for (; batch.cursor < cursor_limit; ++batch.cursor) {
        const Command &command = batch.commands[batch.cursor];
        uint64_t event_country_handle = 0;
        int32_t event_old_country_slot = NEUTRAL_SLOT;
        int32_t event_new_country_slot = NEUTRAL_SLOT;

        if (command.opcode == COMMAND_CREATE_COUNTRY) {
            if (command.stable_id.empty() || command.display_name.empty() ||
                std::find(batch.countries.stable_id.begin(), batch.countries.stable_id.end(),
                          command.stable_id) != batch.countries.stable_id.end()) {
                error = "country_create_identity_invalid"; break;
            }
            if (command.cell < 0 || command.cell >= _cell_count || cell_water_or_unknown(command.cell)) {
                error = "country_create_territory_invalid"; break;
            }
            const int32_t old_owner = batch.direct_unique_territory
                ? _cell_country_slot[static_cast<size_t>(command.cell)]
                : owner_of(command.cell);
            const int32_t new_slot = static_cast<int32_t>(batch.countries.active.size());
            batch.countries.active.push_back(1);
            batch.countries.generation.push_back(1);
            batch.countries.stable_id.push_back(command.stable_id);
            batch.countries.display_name.push_back(command.display_name);
            batch.countries.territory_count.push_back(1);
            batch.countries.capital_cell.push_back(command.cell);
            batch.countries.cash.push_back(std::max<int64_t>(0, command.value));
            batch.countries.state_version.push_back(1);
            const size_t regime_slot_count = _political_regime_slot_default_indices.size();
            uint32_t default_caps = 0u;
            for (size_t s = 0; s < regime_slot_count; ++s) {
                const int32_t law = _political_regime_slot_default_indices[s];
                batch.countries.political_regime_slot_laws.push_back(law);
                if (law >= 0 && static_cast<size_t>(law) < _political_regime_capability_bits.size())
                    default_caps |= _political_regime_capability_bits[static_cast<size_t>(law)];
            }
            const int32_t primary_regime = regime_slot_count > 0
                ? _political_regime_slot_default_indices[0] : 0;
            batch.countries.political_regime_id.push_back(primary_regime);
            batch.countries.political_regime_capability_bits.push_back(default_caps);
            batch.technologies.resize(static_cast<size_t>(new_slot + 1) * _technology_words, 0);
            batch.goods.resize(static_cast<size_t>(new_slot + 1) * _good_ids.size(), 0);
            batch.discovered.resize(static_cast<size_t>(new_slot + 1) * _technology_words, 0);
            batch.pending.resize(static_cast<size_t>(new_slot + 1) * _technology_words, 0);
            batch.progress.resize(static_cast<size_t>(new_slot + 1));
            batch.research_queues.resize(static_cast<size_t>(new_slot + 1) * 32U, -1);
            batch.research_queue_lengths.resize(static_cast<size_t>(new_slot + 1) * 4U, 0);
            batch.research_weights_bp.resize(static_cast<size_t>(new_slot + 1) * 4U, 2500);
            batch.research_auto_purchase.resize(static_cast<size_t>(new_slot + 1), 1);
            batch.research_deferred_points.resize(static_cast<size_t>(new_slot + 1), 0);
            batch.signals.resize(static_cast<size_t>(new_slot + 1) * _research_signal_words, 0);
            batch.signal_cells.resize(static_cast<size_t>(new_slot + 1));
            batch.signal_evidence.resize(static_cast<size_t>(new_slot + 1));
            batch.tax_defaults.resize(
                static_cast<size_t>(new_slot + 1) * TAX_KIND_COUNT, 0);
            batch.tax_default_modes.resize(
                static_cast<size_t>(new_slot + 1) * TAX_KIND_COUNT,
                TAX_MODE_PERCENT_BP);
            batch.income_tax_overrides.resize(
                static_cast<size_t>(new_slot + 1) * _profession_ids.size(),
                TAX_RATE_INHERIT);
            batch.consumption_tax_overrides.resize(
                static_cast<size_t>(new_slot + 1) * _good_ids.size(),
                TAX_RATE_INHERIT);
            batch.business_tax_overrides.resize(
                static_cast<size_t>(new_slot + 1) *
                    _building_type_ids.size(),
                TAX_RATE_INHERIT);
            batch.import_tax_overrides.resize(
                static_cast<size_t>(new_slot + 1) * _good_ids.size(),
                TAX_RATE_INHERIT);
            batch.export_tax_overrides.resize(
                static_cast<size_t>(new_slot + 1) * _good_ids.size(),
                TAX_RATE_INHERIT);
            batch.income_tax_mode_overrides.resize(
                static_cast<size_t>(new_slot + 1) * _profession_ids.size(),
                TAX_MODE_INHERIT);
            batch.consumption_tax_mode_overrides.resize(
                static_cast<size_t>(new_slot + 1) * _good_ids.size(),
                TAX_MODE_INHERIT);
            batch.business_tax_mode_overrides.resize(
                static_cast<size_t>(new_slot + 1) *
                    _building_type_ids.size(),
                TAX_MODE_INHERIT);
            batch.import_tax_mode_overrides.resize(
                static_cast<size_t>(new_slot + 1) * _good_ids.size(),
                TAX_MODE_INHERIT);
            batch.export_tax_mode_overrides.resize(
                static_cast<size_t>(new_slot + 1) * _good_ids.size(),
                TAX_MODE_INHERIT);
            if (old_owner >= 0) {
                --batch.countries.territory_count[static_cast<size_t>(old_owner)];
                for (int32_t word = 0; word < _technology_words; ++word)
                    batch.technologies[static_cast<size_t>(new_slot) * _technology_words + word] =
                        batch.technologies[static_cast<size_t>(old_owner) * _technology_words + word];
                for (int32_t word = 0; word < _technology_words; ++word)
                    batch.discovered[static_cast<size_t>(new_slot) * _technology_words + word] =
                        batch.discovered[static_cast<size_t>(old_owner) * _technology_words + word];
                mark_country(old_owner);
            } else {
                for (int32_t tech : _starting_technologies)
                    batch.technologies[static_cast<size_t>(new_slot) * _technology_words + tech / 64] |=
                        1ULL << (tech % 64);
                for (int32_t tech : _starting_technologies)
                    batch.discovered[static_cast<size_t>(new_slot) * _technology_words + tech / 64] |=
                        1ULL << (tech % 64);
            }
            if (batch.cell_delta.set(command.cell, new_slot))
                batch.cell_delta_order.push_back(command.cell);
            staged_cell_policy(command.cell) = CellTaxPolicy{};
            if (batch.stage_admin_districts) {
                batch.cell_district_override.erase(command.cell);
                batch.cell_admin_manual_release.erase(command.cell);
                AdminDistrict cap_dist;
                cap_dist.district_id = batch.next_admin_district_id++;
                cap_dist.country_slot = new_slot;
                cap_dist.center_cell = command.cell;
                cap_dist.tax_policy_id = 0u;
                batch.admin_districts.push_back(std::move(cap_dist));
            }
            mark_country(new_slot);
            event_country_handle = (1ULL << 32U) | static_cast<uint32_t>(new_slot);
            event_old_country_slot = old_owner;
            event_new_country_slot = new_slot;
        } else if (command.opcode == COMMAND_RENAME_COUNTRY) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) { error = "country_handle_invalid"; break; }
            if (command.display_name.empty()) { error = "country_name_empty"; break; }
            batch.countries.display_name[static_cast<size_t>(slot)] = command.display_name;
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
        } else if (command.opcode == COMMAND_TRANSFER_TERRITORY ||
                   command.opcode == COMMAND_CLAIM_UNOWNED_TERRITORY) {
            if (command.cell < 0 || command.cell >= _cell_count || cell_water_or_unknown(command.cell)) {
                error = "country_transfer_cell_invalid"; break;
            }
            int32_t target = NEUTRAL_SLOT;
            if (command.target_handle != 0 && !staged_handle(command.target_handle, target)) {
                error = "country_handle_invalid"; break;
            }
            const int32_t old_owner = batch.direct_unique_territory
                ? _cell_country_slot[static_cast<size_t>(command.cell)]
                : owner_of(command.cell);
            if (command.opcode == COMMAND_CLAIM_UNOWNED_TERRITORY &&
                old_owner != NEUTRAL_SLOT) {
                error = "country_claim_target_not_unowned";
                break;
            }
            if (old_owner == target) continue;
            if (old_owner >= 0) {
                --batch.countries.territory_count[static_cast<size_t>(old_owner)];
                ++batch.countries.state_version[static_cast<size_t>(old_owner)];
                mark_country(old_owner);
            }
            if (target >= 0) {
                ++batch.countries.territory_count[static_cast<size_t>(target)];
                ++batch.countries.state_version[static_cast<size_t>(target)];
                mark_country(target);
            } else if (old_owner >= 0 && command.producer_id == COUNTRY_DEPOPULATION_PRODUCER_ID &&
                       batch.countries.territory_count[static_cast<size_t>(old_owner)] <= 0) {
                // The last populated claim is gone. Dissolve instead of leaving
                // an active country with no land (country_last_territory_protected).
                batch.countries.active[static_cast<size_t>(old_owner)] = 0;
                ++batch.countries.generation[static_cast<size_t>(old_owner)];
                ++batch.countries.state_version[static_cast<size_t>(old_owner)];
                mark_country(old_owner);
            }
            if (batch.direct_unique_territory) {
                batch.cell_delta_order.push_back(command.cell);
                batch.direct_cell_owners.push_back(target);
            } else if (batch.cell_delta.set(command.cell, target)) {
                batch.cell_delta_order.push_back(command.cell);
            }
            staged_cell_policy(command.cell) = CellTaxPolicy{};
            if (batch.stage_admin_districts) {
                batch.cell_district_override.erase(command.cell);
                batch.cell_admin_manual_release.erase(command.cell);
                if (command.opcode == COMMAND_CLAIM_UNOWNED_TERRITORY &&
                    target >= 0) {
                    std::vector<AdminDistrictSpec> specs;
                    for (const AdminDistrict &district : batch.admin_districts) {
                        if (district.country_slot == target) {
                            specs.push_back(AdminDistrictSpec{
                                district.district_id, district.center_cell});
                        }
                    }
                    if (!specs.empty()) {
                        std::sort(
                            specs.begin(), specs.end(),
                            [](const AdminDistrictSpec &a,
                               const AdminDistrictSpec &b) {
                                return a.district_id < b.district_id;
                            });
                        std::vector<int32_t> owners = _cell_country_slot;
                        for (size_t i = 0; i < batch.cell_delta_order.size(); ++i) {
                            const int32_t changed_cell = batch.cell_delta_order[i];
                            owners[static_cast<size_t>(changed_cell)] =
                                batch.direct_unique_territory
                                    ? batch.direct_cell_owners[i]
                                    : owner_of(changed_cell);
                        }
                        owners[static_cast<size_t>(command.cell)] = target;
                        claim_newly_owned_cell_for_country(
                            _district_topology, owners, target,
                            staged_country_water_capability(target),
                            staged_country_district_radius(target), specs,
                            command.cell, batch.cell_district_override);
                    }
                }
            }
            event_country_handle = target >= 0 ? ((static_cast<uint64_t>(batch.countries.generation[target]) << 32U) |
                                                   static_cast<uint32_t>(target)) : 0;
            event_old_country_slot = old_owner;
            event_new_country_slot = target;
        } else if (command.opcode == COMMAND_GRANT_TECHNOLOGY) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) { error = "country_handle_invalid"; break; }
            if (command.aux < 0 || command.aux >= static_cast<int32_t>(_technology_ids.size())) {
                error = "country_technology_invalid"; break;
            }
            uint64_t &word = batch.pending[
                static_cast<size_t>(slot) * _technology_words + command.aux / 64];
            const uint64_t bit = 1ULL << (command.aux % 64);
            const uint64_t completed_word = batch.technologies[
                static_cast<size_t>(slot) * _technology_words + command.aux / 64];
            if ((completed_word & bit) == 0 && (word & bit) == 0) {
                word |= bit;
                ++batch.countries.state_version[static_cast<size_t>(slot)];
                mark_country(slot);
            }
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
#include "country_runtime_slice_regime_case.inc"
        } else if (command.opcode == COMMAND_CONSUME_TREASURY_GOODS) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) { error = "country_handle_invalid"; break; }
            if (command.aux < 0 || command.aux >= static_cast<int32_t>(_good_ids.size()) ||
                command.value <= 0) {
                error = "country_treasury_goods_command_invalid"; break;
            }
            const size_t goods_index = static_cast<size_t>(slot) * _good_ids.size() +
                static_cast<size_t>(command.aux);
            if (goods_index >= batch.goods.size()) {
                error = "country_treasury_goods_insufficient"; break;
            }
            // Goods currently reserved by an in-flight Economy asset
            // transaction are not spendable by the era sink.
            int64_t reserved = 0;
            if (goods_index < _economy_asset_reserved_goods.size())
                reserved = std::max<int64_t>(0, _economy_asset_reserved_goods[goods_index]);
            if (batch.goods[goods_index] - reserved < command.value) {
                error = "country_treasury_goods_insufficient"; break;
            }
            batch.goods[goods_index] -= command.value;
            batch.treasury_consumed.emplace_back(slot, command.value);
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
        } else if (command.opcode == COMMAND_TRANSFER_CASH_BETWEEN_COUNTRIES ||
                   command.opcode == COMMAND_TRANSFER_GOODS_BETWEEN_COUNTRIES) {
            int32_t payer = -1;
            int32_t receiver = -1;
            if (!staged_handle(command.target_handle, payer) ||
                !staged_handle(receiver_handle_from_payload(command.cell, command.aux),
                               receiver)) {
                error = "country_handle_invalid"; break;
            }
            if (payer == receiver || command.value <= 0) {
                error = "country_transfer_between_command_invalid"; break;
            }
            int64_t moved = 0;
            if (command.opcode == COMMAND_TRANSFER_CASH_BETWEEN_COUNTRIES) {
                int64_t reserved = 0;
                if (static_cast<size_t>(payer) < _economy_asset_reserved_cash.size())
                    reserved = std::max<int64_t>(
                        0, _economy_asset_reserved_cash[static_cast<size_t>(payer)]);
                int64_t &from = batch.countries.cash[static_cast<size_t>(payer)];
                int64_t &to = batch.countries.cash[static_cast<size_t>(receiver)];
                moved = command.domain == 1 && from - reserved < command.value ? 0
                    : std::min(command.value, std::max<int64_t>(0, from - reserved));
                if (moved > std::numeric_limits<int64_t>::max() - to) {
                    error = "country_treasury_overflow"; break;
                }
                from -= moved;
                to += moved;
            } else {
                if (command.domain < 0 ||
                    command.domain >= static_cast<int32_t>(_good_ids.size())) {
                    error = "country_transfer_between_command_invalid"; break;
                }
                const size_t good_count = _good_ids.size();
                const size_t from_index = static_cast<size_t>(payer) * good_count +
                    static_cast<size_t>(command.domain);
                const size_t to_index = static_cast<size_t>(receiver) * good_count +
                    static_cast<size_t>(command.domain);
                if (from_index >= batch.goods.size() || to_index >= batch.goods.size()) {
                    error = "country_transfer_between_command_invalid"; break;
                }
                int64_t reserved = 0;
                if (from_index < _economy_asset_reserved_goods.size())
                    reserved = std::max<int64_t>(0, _economy_asset_reserved_goods[from_index]);
                moved = std::min(command.value,
                                 std::max<int64_t>(0, batch.goods[from_index] - reserved));
                if (moved > std::numeric_limits<int64_t>::max() - batch.goods[to_index]) {
                    error = "country_treasury_overflow"; break;
                }
                batch.goods[from_index] -= moved;
                batch.goods[to_index] += moved;
            }
            ++batch.countries.state_version[static_cast<size_t>(payer)];
            ++batch.countries.state_version[static_cast<size_t>(receiver)];
            mark_country(payer);
            mark_country(receiver);
            if (batch.events.size() < 2048) {
                Event event;
                event.day = day;
                event.opcode = command.opcode;
                event.country_handle = command.target_handle;
                event.cell = -1;
                event.old_country_slot = payer;
                event.new_country_slot = receiver;
                event.technology_id =
                    command.opcode == COMMAND_TRANSFER_GOODS_BETWEEN_COUNTRIES
                        ? command.domain : -1;
                event.value = moved;
                batch.events.push_back(std::move(event));
            }
            continue;
        } else if (command.opcode == COMMAND_ANNEX_COUNTRY) {
            int32_t victim = -1;
            int32_t annexer = -1;
            const uint64_t annexer_handle =
                receiver_handle_from_payload(command.cell, command.aux);
            if (!staged_handle(command.target_handle, victim) ||
                !staged_handle(annexer_handle, annexer)) {
                error = "country_handle_invalid"; break;
            }
            if (victim == annexer) { error = "country_annex_command_invalid"; break; }
            if ((static_cast<size_t>(victim) < _economy_asset_reserved_cash.size() &&
                 _economy_asset_reserved_cash[static_cast<size_t>(victim)] > 0)) {
                error = "country_annex_assets_reserved"; break;
            }
            const size_t good_count = _good_ids.size();
            const size_t victim_goods = static_cast<size_t>(victim) * good_count;
            const size_t annexer_goods = static_cast<size_t>(annexer) * good_count;
            bool goods_ok = victim_goods + good_count <= batch.goods.size() &&
                annexer_goods + good_count <= batch.goods.size();
            for (size_t good = 0; goods_ok && good < good_count; ++good) {
                const size_t index = victim_goods + good;
                if (index < _economy_asset_reserved_goods.size() &&
                    _economy_asset_reserved_goods[index] > 0) goods_ok = false;
                else if (batch.goods[index] >
                         std::numeric_limits<int64_t>::max() -
                             batch.goods[annexer_goods + good]) goods_ok = false;
            }
            int64_t &victim_cash = batch.countries.cash[static_cast<size_t>(victim)];
            int64_t &annexer_cash = batch.countries.cash[static_cast<size_t>(annexer)];
            if (!goods_ok ||
                victim_cash > std::numeric_limits<int64_t>::max() - annexer_cash) {
                error = "country_annex_assets_invalid"; break;
            }
            // Collect the victim's staged territory: committed CSR cells still
            // owned by it plus cells staged to it earlier in this batch.
            std::vector<int32_t> victim_cells;
            if (static_cast<size_t>(victim) + 1u < _country_cell_offsets.size()) {
                for (int32_t cursor = _country_cell_offsets[static_cast<size_t>(victim)];
                     cursor < _country_cell_offsets[static_cast<size_t>(victim) + 1u];
                     ++cursor) {
                    const int32_t cell = _country_cells[static_cast<size_t>(cursor)];
                    if (owner_of(cell) == victim) victim_cells.push_back(cell);
                }
            }
            for (const int32_t cell : batch.cell_delta_order) {
                if (_cell_country_slot[static_cast<size_t>(cell)] != victim &&
                    owner_of(cell) == victim)
                    victim_cells.push_back(cell);
            }
            std::sort(victim_cells.begin(), victim_cells.end());
            for (const int32_t cell : victim_cells) {
                if (batch.cell_delta.set(cell, annexer))
                    batch.cell_delta_order.push_back(cell);
                staged_cell_policy(cell) = CellTaxPolicy{};
                batch.cell_admin_manual_release.erase(cell);
            }
            // The seat of a fallen state marks its heir: country_core_settling_slot.
            if (static_cast<size_t>(victim) < batch.countries.capital_cell.size()) {
                int32_t &seat = batch.countries.capital_cell[static_cast<size_t>(victim)];
                if (seat < 0 || seat >= _cell_count || owner_of(seat) != annexer) {
                    seat = 0;
                    while (seat < _cell_count && owner_of(seat) != annexer) ++seat;
                    if (seat == _cell_count) seat = -1;
                }
            }
            const int32_t moved_cells = static_cast<int32_t>(victim_cells.size());
            batch.countries.territory_count[static_cast<size_t>(annexer)] += moved_cells;
            batch.countries.territory_count[static_cast<size_t>(victim)] = 0;
            annexer_cash += victim_cash;
            victim_cash = 0;
            for (size_t good = 0; good < good_count; ++good) {
                batch.goods[annexer_goods + good] += batch.goods[victim_goods + good];
                batch.goods[victim_goods + good] = 0;
            }
            // Research queues and pending activations retire with the state.
            for (int32_t word = 0; word < _technology_words; ++word)
                batch.pending[static_cast<size_t>(victim) * _technology_words +
                              static_cast<size_t>(word)] = 0;
            for (size_t i = 0; i < 32U; ++i)
                batch.research_queues[static_cast<size_t>(victim) * 32U + i] = -1;
            for (size_t i = 0; i < 4U; ++i)
                batch.research_queue_lengths[static_cast<size_t>(victim) * 4U + i] = 0;
            batch.research_deferred_points[static_cast<size_t>(victim)] = 0;
            batch.countries.active[static_cast<size_t>(victim)] = 0;
            ++batch.countries.generation[static_cast<size_t>(victim)];
            ++batch.countries.state_version[static_cast<size_t>(victim)];
            ++batch.countries.state_version[static_cast<size_t>(annexer)];
            mark_country(victim);
            mark_country(annexer);
            // Territory evidence: one event per moved cell (deterministic
            // tail kept within the public ring), then a summary record.
            const size_t first_cell_event =
                victim_cells.size() > 2047 ? victim_cells.size() - 2047 : 0;
            for (size_t i = first_cell_event; i < victim_cells.size(); ++i) {
                Event event;
                event.day = day;
                event.opcode = COMMAND_ANNEX_COUNTRY;
                event.country_handle = annexer_handle;
                event.cell = victim_cells[i];
                event.old_country_slot = victim;
                event.new_country_slot = annexer;
                batch.events.push_back(std::move(event));
            }
            Event summary;
            summary.day = day;
            summary.opcode = COMMAND_ANNEX_COUNTRY;
            summary.country_handle = annexer_handle;
            summary.cell = -1;
            summary.old_country_slot = victim;
            summary.new_country_slot = annexer;
            summary.value = moved_cells;
            summary.stable_id = batch.countries.stable_id[static_cast<size_t>(victim)];
            summary.display_name =
                batch.countries.display_name[static_cast<size_t>(victim)];
            batch.events.push_back(std::move(summary));
            continue;
        } else if (command.opcode == COMMAND_SET_RESEARCH_WEIGHTS) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) { error = "country_handle_invalid"; break; }
            int32_t total = 0;
            for (int32_t domain = 0; domain < 4; ++domain) {
                if (command.weights_bp[domain] < 0 || command.weights_bp[domain] > 10000) {
                    error = "country_research_weight_invalid"; break;
                }
                total += command.weights_bp[domain];
            }
            if (!error.empty()) break;
            if (total != 10000) { error = "country_research_weight_total_invalid"; break; }
            for (int32_t domain = 0; domain < 4; ++domain)
                batch.research_weights_bp[static_cast<size_t>(slot) * 4U + domain] =
                    command.weights_bp[domain];
            batch.research_deferred_points[static_cast<size_t>(slot)] = 0;
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
        } else if (command.opcode == COMMAND_ENQUEUE_RESEARCH ||
                   command.opcode == COMMAND_MOVE_RESEARCH) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) { error = "country_handle_invalid"; break; }
            if (command.aux < 0 || command.aux >= static_cast<int32_t>(_technology_ids.size()) ||
                command.domain < 0 || command.domain >= 4 ||
                command.position < -1 || command.position >= 8) {
                error = "country_research_queue_argument_invalid"; break;
            }
            const size_t word_index = static_cast<size_t>(slot) * _technology_words + command.aux / 64;
            const uint64_t bit = 1ULL << (command.aux % 64);
            if ((batch.discovered[word_index] & bit) == 0 ||
                (batch.technologies[word_index] & bit) != 0 ||
                (batch.pending[word_index] & bit) != 0) {
                error = "country_research_technology_unavailable"; break;
            }
            if (!research_condition_met(batch.technologies, batch.signals,
                                        batch.signal_evidence,
                                        slot, command.aux)) {
                error = "country_research_requirements_incomplete"; break;
            }
            const bool milestone = (_technology_flags[static_cast<size_t>(command.aux)] & 2) != 0;
            if (!milestone && _technology_domains[static_cast<size_t>(command.aux)] != command.domain) {
                error = "country_research_domain_mismatch"; break;
            }
            int32_t found_domain = -1, found_position = -1;
            for (int32_t domain = 0; domain < 4; ++domain) {
                const size_t length_index = static_cast<size_t>(slot) * 4U + domain;
                const size_t queue_base = length_index * 8U;
                for (int32_t position = 0; position < batch.research_queue_lengths[length_index]; ++position) {
                    if (batch.research_queues[queue_base + position] == command.aux) {
                        found_domain = domain;
                        found_position = position;
                    }
                }
            }
            if (command.opcode == COMMAND_ENQUEUE_RESEARCH && found_domain >= 0) {
                error = "country_research_already_queued"; break;
            }
            if (command.opcode == COMMAND_MOVE_RESEARCH && found_domain < 0) {
                error = "country_research_not_queued"; break;
            }
            if (found_domain >= 0) {
                const size_t old_length_index = static_cast<size_t>(slot) * 4U + found_domain;
                const size_t old_base = old_length_index * 8U;
                uint8_t &old_length = batch.research_queue_lengths[old_length_index];
                for (int32_t i = found_position + 1; i < old_length; ++i)
                    batch.research_queues[old_base + i - 1] = batch.research_queues[old_base + i];
                batch.research_queues[old_base + --old_length] = -1;
            }
            const size_t length_index = static_cast<size_t>(slot) * 4U + command.domain;
            const size_t queue_base = length_index * 8U;
            uint8_t &length = batch.research_queue_lengths[length_index];
            if (length >= 8) { error = "country_research_queue_full"; break; }
            const int32_t insert_at = command.position < 0 ? length :
                std::min<int32_t>(command.position, length);
            for (int32_t i = length; i > insert_at; --i)
                batch.research_queues[queue_base + i] = batch.research_queues[queue_base + i - 1];
            batch.research_queues[queue_base + insert_at] = command.aux;
            ++length;
            batch.research_deferred_points[static_cast<size_t>(slot)] = 0;
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
        } else if (command.opcode == COMMAND_REMOVE_RESEARCH) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) { error = "country_handle_invalid"; break; }
            bool removed = false;
            for (int32_t domain = 0; domain < 4 && !removed; ++domain) {
                const size_t length_index = static_cast<size_t>(slot) * 4U + domain;
                const size_t queue_base = length_index * 8U;
                uint8_t &length = batch.research_queue_lengths[length_index];
                for (int32_t position = 0; position < length; ++position) {
                    if (batch.research_queues[queue_base + position] != command.aux) continue;
                    for (int32_t i = position + 1; i < length; ++i)
                        batch.research_queues[queue_base + i - 1] = batch.research_queues[queue_base + i];
                    batch.research_queues[queue_base + --length] = -1;
                    removed = true;
                    break;
                }
            }
            if (!removed) { error = "country_research_not_queued"; break; }
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
        } else if (command.opcode == COMMAND_SET_RESEARCH_AUTO_PURCHASE) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) { error = "country_handle_invalid"; break; }
            if (command.aux != 0 && command.aux != 1) {
                error = "country_research_auto_purchase_invalid"; break;
            }
            batch.research_auto_purchase[static_cast<size_t>(slot)] = static_cast<uint8_t>(command.aux);
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
        } else if (command.opcode == COMMAND_REVEAL_ALL_TECHNOLOGIES) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) { error = "country_handle_invalid"; break; }
            for (int32_t tech = 0; tech < static_cast<int32_t>(_technology_ids.size()); ++tech)
                batch.discovered[static_cast<size_t>(slot) * _technology_words + tech / 64] |=
                    1ULL << (tech % 64);
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
        } else if (command.opcode == COMMAND_DISCOVER_COUNTRY_SIGNAL) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) {
                error = "country_handle_invalid";
                break;
            }
            if (command.aux < 0 || command.aux >= static_cast<int32_t>(_research_signal_ids.size()) ||
                command.cell < 0 || command.cell >= _cell_count) {
                error = "country_research_signal_command_invalid";
                break;
            }
            const uint64_t observation_key =
                (static_cast<uint64_t>(static_cast<uint32_t>(command.aux)) << 32U) |
                static_cast<uint32_t>(command.cell);
            std::vector<uint64_t> &observed_cells = batch.signal_cells[static_cast<size_t>(slot)];
            const auto observed_it = std::lower_bound(
                observed_cells.begin(), observed_cells.end(), observation_key);
            if (observed_it == observed_cells.end() || *observed_it != observation_key) {
                observed_cells.insert(observed_it, observation_key);
                if (_research_signal_words > 0) {
                    batch.signals[static_cast<size_t>(slot) * _research_signal_words +
                                  command.aux / 64] |= uint64_t{1} << (command.aux % 64);
                }
                std::vector<SignalEvidence> &evidence =
                    batch.signal_evidence[static_cast<size_t>(slot)];
                auto evidence_it = std::lower_bound(
                    evidence.begin(), evidence.end(), command.aux,
                    [](const SignalEvidence &entry, int32_t signal) {
                        return entry.signal < signal;
                    });
                if (evidence_it == evidence.end() || evidence_it->signal != command.aux) {
                    SignalEvidence entry;
                    entry.signal = command.aux;
                    entry.count = 0;
                    entry.first_day = command.effective_day;
                    entry.last_day = command.effective_day;
                    entry.first_cell = command.cell;
                    evidence_it = evidence.insert(evidence_it, entry);
                }
                ++evidence_it->count;
                evidence_it->last_day = command.effective_day;
                ++batch.countries.state_version[static_cast<size_t>(slot)];
                mark_country(slot);
                event_country_handle = command.target_handle;
                event_new_country_slot = slot;
            }
        } else if (command.opcode >= COMMAND_SET_TAX_DEFAULT &&
                   command.opcode <= COMMAND_CLEAR_TAX_OVERRIDE) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) {
                error = "country_handle_invalid";
                break;
            }
            const bool needs_value =
                command.opcode != COMMAND_CLEAR_TAX_OVERRIDE;
            if (command.tax_kind < 0 || command.tax_kind >= TAX_KIND_COUNT ||
                (needs_value &&
                 (!tax_assessment_mode_valid(command.tax_assessment_mode) ||
                  !tax_value_valid(command.tax_assessment_mode,
                                  command.tax_rate_basis_points)))) {
                error = "country_tax_command_invalid";
                break;
            }
            if (command.opcode == COMMAND_SET_TAX_DEFAULT) {
                const size_t index =
                    static_cast<size_t>(slot) * TAX_KIND_COUNT +
                    command.tax_kind;
                batch.tax_defaults[index] = command.tax_rate_basis_points;
                batch.tax_default_modes[index] = command.tax_assessment_mode;
            } else {
                const int32_t item_count = tax_item_count(command.tax_kind);
                if (command.tax_item < 0 || command.tax_item >= item_count) {
                    error = "country_tax_item_invalid";
                    break;
                }
                std::vector<int32_t> *overrides = nullptr;
                std::vector<int32_t> *mode_overrides = nullptr;
                switch (command.tax_kind) {
                    case TAX_INCOME:
                        overrides = &batch.income_tax_overrides;
                        mode_overrides = &batch.income_tax_mode_overrides;
                        break;
                    case TAX_CONSUMPTION:
                        overrides = &batch.consumption_tax_overrides;
                        mode_overrides =
                            &batch.consumption_tax_mode_overrides;
                        break;
                    case TAX_BUSINESS:
                        overrides = &batch.business_tax_overrides;
                        mode_overrides = &batch.business_tax_mode_overrides;
                        break;
                    case TAX_IMPORT:
                        overrides = &batch.import_tax_overrides;
                        mode_overrides = &batch.import_tax_mode_overrides;
                        break;
                    case TAX_EXPORT:
                        overrides = &batch.export_tax_overrides;
                        mode_overrides = &batch.export_tax_mode_overrides;
                        break;
                    default: break;
                }
                if (overrides == nullptr || mode_overrides == nullptr) {
                    error = "country_tax_kind_invalid";
                    break;
                }
                const size_t index =
                    static_cast<size_t>(slot) * item_count + command.tax_item;
                if (command.opcode == COMMAND_CLEAR_TAX_OVERRIDE) {
                    (*overrides)[index] = TAX_RATE_INHERIT;
                    (*mode_overrides)[index] = TAX_MODE_INHERIT;
                } else {
                    (*overrides)[index] = command.tax_rate_basis_points;
                    (*mode_overrides)[index] = command.tax_assessment_mode;
                }
            }
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
        } else if (command.opcode >= COMMAND_SET_CELL_TAX_DEFAULT &&
                   command.opcode <= COMMAND_CLEAR_CELL_TAX_POLICY) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) {
                error = "country_handle_invalid";
                break;
            }
            if (command.cell < 0 || command.cell >= _cell_count ||
                cell_water_or_unknown(command.cell) ||
                owner_of(command.cell) != slot) {
                error = "country_cell_tax_territory_invalid";
                break;
            }
            CellTaxPolicy &policy = staged_cell_policy(command.cell);
            if (command.opcode == COMMAND_CLEAR_CELL_TAX_POLICY) {
                policy = CellTaxPolicy{};
            } else if (command.tax_kind < 0 ||
                       command.tax_kind >= TAX_KIND_COUNT) {
                error = "country_cell_tax_kind_invalid";
                break;
            } else if (command.opcode == COMMAND_SET_CELL_TAX_DEFAULT) {
                if (!tax_assessment_mode_valid(command.tax_assessment_mode) ||
                    !tax_value_valid(command.tax_assessment_mode,
                                    command.tax_rate_basis_points)) {
                    error = "country_cell_tax_rate_invalid";
                    break;
                }
                policy.defaults[static_cast<size_t>(command.tax_kind)] =
                    command.tax_rate_basis_points;
                policy.default_modes[static_cast<size_t>(command.tax_kind)] =
                    command.tax_assessment_mode;
            } else if (command.opcode == COMMAND_CLEAR_CELL_TAX_DEFAULT) {
                policy.defaults[static_cast<size_t>(command.tax_kind)] =
                    TAX_RATE_INHERIT;
                policy.default_modes[static_cast<size_t>(command.tax_kind)] =
                    TAX_MODE_INHERIT;
            } else {
                if (command.tax_item < 0 ||
                    command.tax_item >= tax_item_count(command.tax_kind)) {
                    error = "country_cell_tax_item_invalid";
                    break;
                }
                const auto key_less = [](const CellTaxOverride &entry,
                                         const std::pair<int32_t, int32_t> &key) {
                    return entry.kind < key.first ||
                        (entry.kind == key.first && entry.item < key.second);
                };
                const std::pair<int32_t, int32_t> key{
                    command.tax_kind, command.tax_item};
                auto entry = std::lower_bound(policy.overrides.begin(),
                                              policy.overrides.end(), key,
                                              key_less);
                const bool exists = entry != policy.overrides.end() &&
                    entry->kind == command.tax_kind &&
                    entry->item == command.tax_item;
                if (command.opcode == COMMAND_CLEAR_CELL_TAX_OVERRIDE) {
                    if (exists) policy.overrides.erase(entry);
                } else {
                    if (!tax_assessment_mode_valid(
                            command.tax_assessment_mode) ||
                        !tax_value_valid(command.tax_assessment_mode,
                                        command.tax_rate_basis_points)) {
                        error = "country_cell_tax_rate_invalid";
                        break;
                    }
                    const CellTaxOverride replacement{
                        command.tax_kind, command.tax_item,
                        command.tax_rate_basis_points,
                        command.tax_assessment_mode};
                    if (exists) *entry = replacement;
                    else policy.overrides.insert(entry, replacement);
                }
            }
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
#include "country_runtime_slice_commands_preflight_districts.inc"
        }
        // The public event ring retains at most 2048 records. Avoid staging
        // tens of thousands of events that would be discarded immediately by
        // keeping the deterministic tail of very large atomic batches.
        if (command.opcode != COMMAND_TRANSFER_TERRITORY ||
            batch.commands.size() <= 2048 || batch.cursor + 2048 >= batch.commands.size()) {
            Event event;
            event.day = day;
            event.opcode = command.opcode;
            event.country_handle = event_country_handle;
            event.cell = command.cell;
            event.old_country_slot = event_old_country_slot;
            event.new_country_slot = event_new_country_slot;
            event.technology_id = command.aux;
            event.signal_id = command.opcode == COMMAND_DISCOVER_COUNTRY_SIGNAL
                ? command.aux : -1;
            event.signal_source_kind = command.opcode == COMMAND_DISCOVER_COUNTRY_SIGNAL
                ? static_cast<int32_t>(command.value) : 0;
            event.evidence_delta = command.opcode == COMMAND_DISCOVER_COUNTRY_SIGNAL &&
                event_country_handle != 0 ? 1 : 0;
            event.stable_id = command.stable_id;
            event.display_name = command.display_name;
            batch.events.push_back(std::move(event));
        }
    }
#include "country_runtime_slice_commands_preflight_apply_rejected_admin.inc"
