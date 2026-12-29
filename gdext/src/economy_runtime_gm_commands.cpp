#include "economy_runtime_includes.inc"

namespace pk {

using namespace godot;
using namespace variant_helpers;

namespace {

bool is_allowed_gm_ingress_opcode(int32_t opcode) noexcept {
    switch (opcode) {
        case EconomyApi::COMMAND_MINT_TO_COHORT:
        case EconomyApi::COMMAND_BURN_FROM_COHORT:
        case EconomyApi::COMMAND_ADD_STOCK:
        case EconomyApi::COMMAND_REMOVE_STOCK:
        case EconomyApi::COMMAND_ADD_POPULATION:
        case EconomyApi::COMMAND_BUILD:
        case EconomyApi::COMMAND_DEMOLISH:
        case EconomyApi::COMMAND_GM_TREASURY_CASH:
        case EconomyApi::COMMAND_GM_TREASURY_GOOD:
        case EconomyApi::COMMAND_GM_MARKET_STOCK:
        case EconomyApi::COMMAND_GM_SET_CELL_POPULATION:
        case EconomyApi::COMMAND_GM_ADJUST_BUILDING:
            return true;
        default:
            return false;
    }
}

bool gm_command_shape_valid_on_ingress(int32_t opcode, int64_t effective_day,
                                       int64_t sequence, uint64_t target_handle,
                                       int32_t i32_0, int32_t i32_1,
                                       int64_t i64_0, int64_t i64_1,
                                       std::string &reason) {
    if (effective_day < 0 || sequence < 0) {
        reason = "gm_command_day_or_sequence_invalid";
        return false;
    }
    switch (opcode) {
        case EconomyApi::COMMAND_MINT_TO_COHORT:
        case EconomyApi::COMMAND_BURN_FROM_COHORT:
            if (target_handle == 0 || i64_0 < 0) {
                reason = "gm_command_cohort_cash_invalid";
                return false;
            }
            return true;
        case EconomyApi::COMMAND_ADD_STOCK:
        case EconomyApi::COMMAND_REMOVE_STOCK:
            if (i32_0 < 0 || i32_1 < 0 || i64_0 < 0) {
                reason = "gm_command_stock_target_invalid";
                return false;
            }
            return true;
        case EconomyApi::COMMAND_ADD_POPULATION:
            if (target_handle == 0) {
                reason = "gm_command_cohort_target_invalid";
                return false;
            }
            return true;
        case EconomyApi::COMMAND_BUILD:
        case EconomyApi::COMMAND_DEMOLISH:
            if (target_handle == 0 || i32_0 < 0 || i32_1 < 0 ||
                i64_0 <= 0) {
                reason = "gm_command_building_target_invalid";
                return false;
            }
            return true;
        case EconomyApi::COMMAND_GM_TREASURY_CASH:
            if (target_handle == 0 ||
                (i32_0 != 0 && i32_0 != 1) ||
                (i32_0 == 1 && i64_0 < 0)) {
                reason = "gm_treasury_cash_args_invalid";
                return false;
            }
            return true;
        case EconomyApi::COMMAND_GM_TREASURY_GOOD:
            if (target_handle == 0 ||
                (i32_0 != 0 && i32_0 != 1) ||
                i32_1 < 0 ||
                (i32_0 == 1 && i64_0 < 0)) {
                reason = "gm_treasury_good_args_invalid";
                return false;
            }
            return true;
        case EconomyApi::COMMAND_GM_MARKET_STOCK:
            if (i32_0 < 0 || i32_1 < 0 ||
                (i64_1 != 0 && i64_1 != 1) ||
                (i64_1 == 1 && i64_0 < 0)) {
                reason = "gm_market_stock_args_invalid";
                return false;
            }
            return true;
        case EconomyApi::COMMAND_GM_SET_CELL_POPULATION:
            if (i32_0 < 0 || i32_1 < 0 || i32_1 > 2 ||
                ((i32_1 == 0 || i32_1 == 1) && i64_0 < 0)) {
                reason = "gm_cell_population_args_invalid";
                return false;
            }
            return true;
        case EconomyApi::COMMAND_GM_ADJUST_BUILDING:
            if (i32_0 < 0 || i32_1 < 0 ||
                (i64_1 != 0 && i64_1 != 1) ||
                (i64_1 == 1 && i64_0 < 0)) {
                reason = "gm_building_args_invalid";
                return false;
            }
            return true;
        default:
            reason = "gm_command_opcode_not_allowed";
            return false;
    }
}

} // namespace

bool NativeEconomyRuntime::gm_command_preflight_valid(const Command &cmd) const {
    switch (cmd.opcode) {
        case COMMAND_GM_TREASURY_CASH:
            return (cmd.i32_0 == 0 || cmd.i32_0 == 1) &&
                   (cmd.i32_0 == 0 || cmd.i64_0 >= 0) &&
                   _country_runtime != nullptr &&
                   country_reads().valid_handle(static_cast<int64_t>(cmd.target_handle));
        case COMMAND_GM_TREASURY_GOOD:
            return (cmd.i32_0 == 0 || cmd.i32_0 == 1) &&
                   (cmd.i32_0 == 0 || cmd.i64_0 >= 0) &&
                   cmd.i32_1 >= 0 && cmd.i32_1 < market_store().good_count.get() &&
                   _country_runtime != nullptr &&
                   country_reads().valid_handle(static_cast<int64_t>(cmd.target_handle));
        case COMMAND_GM_MARKET_STOCK:
            return (cmd.i64_1 == 0 || cmd.i64_1 == 1) &&
                   (cmd.i64_1 == 0 || cmd.i64_0 >= 0) &&
                   cmd.i32_0 >= 0 && cmd.i32_0 < _cell_count.get() &&
                   cmd.i32_1 >= 0 && cmd.i32_1 < market_store().good_count.get();
        case COMMAND_GM_SET_CELL_POPULATION:
            if (cmd.i32_0 < 0 || cmd.i32_0 >= _cell_count.get() ||
                cmd.i32_1 < 0 || cmd.i32_1 > 2) {
                return false;
            }
            if (cmd.i32_1 == 0) {
                return cmd.i64_0 >= 0 &&
                       cmd.i64_0 < static_cast<int64_t>(_prosperity_thresholds.size());
            }
            if (cmd.i32_1 == 1) return cmd.i64_0 >= 0;
            return true;
        case COMMAND_GM_ADJUST_BUILDING:
            return cmd.i32_0 >= 0 && cmd.i32_0 < _cell_count.get() &&
                   cmd.i32_1 >= 0 &&
                   cmd.i32_1 < static_cast<int32_t>(_building_types.size()) &&
                   (cmd.i64_1 == 0 || cmd.i64_1 == 1) &&
                   (cmd.i64_1 == 0 || cmd.i64_0 >= 0);
        default:
            return false;
    }
}

Dictionary NativeEconomyRuntime::queue_gm_commands(
        const Dictionary &batch, bool queue_for_worker,
        int64_t admitted_day_floor) {
    Dictionary out;
    auto reject = [&](const char *reason, int64_t index = -1) {
        out["ok"] = false;
        out["admitted"] = false;
        out["reason"] = String(reason);
        out["code"] = String(reason);
        if (index >= 0) out["index"] = index;
        return out;
    };
    if (!queue_for_worker) {
        if (!_bootstrapped) return reject("economy_not_bootstrapped");
        if (_fatal) return reject("economy_fatal");
        if (_save.active || _restore.active) return reject("save_restore_active");
    }
    const std::vector<int32_t> opcodes = packed_i32(batch, "opcodes");
    const std::vector<int64_t> days = packed_i64(batch, "effective_days");
    const std::vector<int64_t> sequences = packed_i64(batch, "sequences");
    const std::vector<int64_t> handles = packed_i64(batch, "target_handles");
    const std::vector<int32_t> i32_0 = packed_i32(batch, "i32_0");
    const std::vector<int32_t> i32_1 = packed_i32(batch, "i32_1");
    const std::vector<int64_t> i64_0 = packed_i64(batch, "i64_0");
    const std::vector<int64_t> i64_1 = packed_i64(batch, "i64_1");
    const size_t n = opcodes.size();
    if (n == 0) return reject("gm_command_batch_empty");
    if (n > 4096ULL) return reject("gm_command_batch_too_large");
    if (days.size() != n || sequences.size() != n || handles.size() != n ||
        i32_0.size() != n || i32_1.size() != n || i64_0.size() != n ||
        i64_1.size() != n) {
        return reject("command_batch_size_mismatch");
    }
    if (!queue_for_worker && _pending_commands.size() + n > 1000000ULL) {
        return reject("command_queue_capacity_exceeded");
    }

    std::vector<Command> validated;
    validated.reserve(n);
    int64_t max_effective_day = 0;
    for (size_t i = 0; i < n; ++i) {
        if (!is_allowed_gm_ingress_opcode(opcodes[i])) {
            return reject("gm_command_opcode_not_allowed", static_cast<int64_t>(i));
        }
        Command cmd;
        cmd.opcode = opcodes[i];
        cmd.effective_day = days[i];
        cmd.sequence = sequences[i];
        cmd.target_handle = static_cast<uint64_t>(handles[i]);
        cmd.i32_0 = i32_0[i];
        cmd.i32_1 = i32_1[i];
        cmd.i64_0 = i64_0[i];
        cmd.i64_1 = i64_1[i];
        std::string reason;
        if (!gm_command_shape_valid_on_ingress(
                cmd.opcode, cmd.effective_day, cmd.sequence, cmd.target_handle,
                cmd.i32_0, cmd.i32_1, cmd.i64_0, cmd.i64_1, reason)) {
            return reject(reason.c_str(), static_cast<int64_t>(i));
        }
        if (!queue_for_worker) {
            if (is_gm_command_opcode(cmd.opcode)) {
                if (!gm_command_preflight_valid(cmd)) {
                    return reject("gm_command_target_invalid", static_cast<int64_t>(i));
                }
            } else if (cmd.opcode == COMMAND_ADD_STOCK ||
                       cmd.opcode == COMMAND_REMOVE_STOCK) {
                if (cmd.i32_0 >= market_store().market_count.get() ||
                    cmd.i32_1 >= market_store().good_count.get()) {
                    return reject("command_market_target_invalid", static_cast<int64_t>(i));
                }
                if (cmd.opcode == COMMAND_ADD_STOCK &&
                    !market_has_living_merchant(cmd.i32_0)) {
                    return reject("cannot_add_stock_without_local_merchant",
                                  static_cast<int64_t>(i));
                }
            } else {
                int32_t slot = -1;
                if (!population_store().valid_handle(cmd.target_handle, slot)) {
                    return reject("stale_or_invalid_cohort_handle",
                                  static_cast<int64_t>(i));
                }
                if ((cmd.opcode == COMMAND_BUILD || cmd.opcode == COMMAND_DEMOLISH) &&
                    (cmd.i32_0 >= _cell_count.get() ||
                     cmd.i32_1 >= static_cast<int32_t>(_building_types.size()))) {
                    return reject("command_building_target_invalid",
                                  static_cast<int64_t>(i));
                }
            }
        }
        if (queue_for_worker && admitted_day_floor >= 0 &&
            cmd.effective_day < admitted_day_floor) {
            cmd.effective_day = admitted_day_floor;
        }
        if (cmd.effective_day > max_effective_day) {
            max_effective_day = cmd.effective_day;
        }
        validated.push_back(cmd);
    }

    for (Command &cmd : validated) {
        if (queue_for_worker) {
            enqueue_worker_command(cmd);
        } else {
            cmd.submit_order = _next_submit_order++;
            _pending_commands.push_back(cmd);
        }
    }
    out["ok"] = true;
    out["admitted"] = true;
    out["accepted"] = static_cast<int64_t>(validated.size());
    out["queued_for_worker"] = queue_for_worker;
    out["effective_day"] = max_effective_day;
    return out;
}

bool NativeEconomyRuntime::coordinate_gm_treasury_asset(
        int64_t country_handle, int32_t operation, int32_t good_id,
        int64_t amount, int64_t &committed, std::string &error) {
    committed = 0;
    error.clear();
    if (_country_runtime == nullptr || !country_reads().economy_available() ||
        country_handle == 0 ||
        !country_reads().valid_handle(country_handle) || amount <= 0) {
        ++_rejected_commands;
        return true;
    }
    const bool is_cash = operation == CountryApi::ECONOMY_ASSET_CASH_FROM_COHORT ||
                         operation == CountryApi::ECONOMY_ASSET_CASH_TO_COHORT;
    const bool is_good = operation == CountryApi::ECONOMY_ASSET_GOOD_FROM_MARKET ||
                         operation == CountryApi::ECONOMY_ASSET_GOOD_TO_MARKET;
    if (!is_cash && !is_good) {
        error = "gm_treasury_asset_operation_invalid";
        return false;
    }
    if (is_good && (good_id < 0 || good_id >= market_store().good_count.get())) {
        ++_rejected_commands;
        return true;
    }

    const bool country_worker_auth = _simulation_host != nullptr &&
        _simulation_host->domain_is_worker_authoritative(RuntimeDomainId::COUNTRY);
    if (country_worker_auth) {
        if (!_simulation_host->on_worker_thread() ||
            (_d7_operation_gate_mask & (1u << static_cast<uint32_t>(operation))) == 0u) {
            ++_rejected_commands;
            return true;
        }
        RuntimeEconomyAssetRequest request;
        request.operation = static_cast<RuntimeEconomyAssetOperation>(operation);
        request.origin_epoch = _epoch_id.get();
        request.origin_stage = static_cast<int32_t>(_stage);
        request.day = _current_day.get();
        request.country_handle = static_cast<uint64_t>(country_handle);
        request.target_slot = -1;
        request.target_handle = 0;
        request.peer_generation = _committed_generation;
        if (is_cash) {
            request.requested_cash = amount;
            request.requested_quantity = amount;
        } else {
            request.good_id = good_id;
            request.good_count = 1;
            request.good_ids[0] = good_id;
            request.good_quantities[0] = amount;
            request.requested_cash = 0;
            request.requested_quantity = amount;
            request.requested_goods_total = amount;
        }
        if (!_simulation_host->prepare_worker_cohort_cash(request, error)) {
            if (error == "country_economy_asset_cash_insufficient" ||
                error == "country_economy_asset_goods_insufficient" ||
                error == "country_worker_cohort_cash_treasury_overflow" ||
                error == "country_economy_asset_goods_overflow") {
                error.clear();
                committed = 0;
                return true;
            }
            return false;
        }
        if (!service_country_economy_asset_peer(
                RUNTIME_ECONOMY_ASSET_QUEUE_CAPACITY, error)) {
            return false;
        }
        RuntimeEconomyAssetResult terminal;
        if (!_simulation_host->finish_worker_country_asset(
                request.request_id, terminal, error)) {
            return false;
        }
        committed = is_cash ? terminal.committed_cash : terminal.committed_quantity;
        return true;
    }

    if (country_reads().sync_store_writes_forbidden()) {
        ++_rejected_commands;
        return true;
    }

    const auto port = country_api::fiscal_return_port(*_country_runtime);
    godot::Dictionary begun;
    if (operation == CountryApi::ECONOMY_ASSET_CASH_FROM_COHORT) {
        begun = port.submit_transfer(port.cash_from_cohort(
            country_handle, amount, _epoch_id.get(), static_cast<int32_t>(_stage)));
    } else if (operation == CountryApi::ECONOMY_ASSET_CASH_TO_COHORT) {
        begun = port.submit_transfer(port.cash_to_cohort(
            country_handle, amount, _epoch_id.get(), static_cast<int32_t>(_stage)));
    } else if (operation == CountryApi::ECONOMY_ASSET_GOOD_FROM_MARKET) {
        begun = port.submit_transfer(port.good_from_market(
            country_handle, good_id, amount, _epoch_id.get(),
            static_cast<int32_t>(_stage)));
    } else {
        begun = port.submit_transfer(port.good_to_market(
            country_handle, good_id, amount, _epoch_id.get(),
            static_cast<int32_t>(_stage)));
    }
    if (!static_cast<bool>(begun.get("ok", false))) {
        const String code = String(begun.get("code", ""));
        if (code == "country_cash_to_cohort_async_cash_insufficient" ||
            code == "country_good_to_market_async_goods_insufficient" ||
            code == "country_good_from_market_async_capacity_exhausted" ||
            code == "country_fiscal_async_credit_capacity_exhausted") {
            committed = 0;
            return true;
        }
        error = code.is_empty() ? "gm_treasury_sync_begin_failed"
                                : std::string(code.utf8().get_data());
        return false;
    }
    const uint64_t tx_id = static_cast<uint64_t>(
        static_cast<int64_t>(begun.get("transaction_id", 0)));
    const uint64_t session_epoch = static_cast<uint64_t>(
        static_cast<int64_t>(begun.get("session_epoch", 0)));
    const uint64_t country_gen = static_cast<uint64_t>(
        static_cast<int64_t>(begun.get("country_generation", 0)));
    const int64_t prepared_qty = static_cast<int64_t>(
        begun.get("prepared_quantity", 0));
    const uint64_t peer_gen = _committed_generation;
    if (tx_id == 0 || session_epoch == 0 || country_gen == 0 ||
        prepared_qty <= 0 || peer_gen == 0) {
        error = "gm_treasury_sync_identity_invalid";
        return false;
    }
    const godot::Dictionary prepared = port.prepared(
        {tx_id, session_epoch, country_gen, peer_gen}, true, "");
    if (!static_cast<bool>(prepared.get("ok", false))) {
        error = "gm_treasury_sync_prepare_failed";
        return false;
    }
    const godot::Dictionary commit = port.apply(tx_id);
    if (!static_cast<bool>(commit.get("ok", false))) {
        error = String(commit.get("code", "gm_treasury_sync_commit_failed"))
                    .utf8().get_data();
        return false;
    }
    const int64_t actual = static_cast<int64_t>(
        commit.get("committed_quantity", prepared_qty));
    if (actual <= 0 || actual > prepared_qty) {
        error = "gm_treasury_sync_commit_quantity_invalid";
        return false;
    }
    if (operation == CountryApi::ECONOMY_ASSET_CASH_FROM_COHORT) {
        _explicit_money_mint = saturating_add(
            _explicit_money_mint, actual, _saturation_count);
    } else if (operation == CountryApi::ECONOMY_ASSET_CASH_TO_COHORT) {
        _explicit_money_burn = saturating_add(
            _explicit_money_burn, actual, _saturation_count);
    } else if (operation == CountryApi::ECONOMY_ASSET_GOOD_FROM_MARKET) {
        _explicit_stock_delta = saturating_add(
            _explicit_stock_delta, actual, _saturation_count);
    } else {
        _explicit_stock_delta = saturating_sub(
            _explicit_stock_delta, actual, _saturation_count);
    }
    const godot::Dictionary applied = port.applied(
        {tx_id, session_epoch, country_gen, peer_gen}, true, "");
    if (!static_cast<bool>(applied.get("ok", false)) ||
        String(applied.get("status_name", "")) != "completed") {
        error = "gm_treasury_sync_apply_ack_failed";
        return false;
    }
    committed = actual;
    return true;
}

bool NativeEconomyRuntime::apply_gm_treasury_cash(
        const Command &cmd, std::string &error, int64_t &settled_value) {
    settled_value = 0;
    const int64_t country_handle = static_cast<int64_t>(cmd.target_handle);
    if (_country_runtime == nullptr ||
        !country_reads().valid_handle(country_handle)) {
        ++_rejected_commands;
        return true;
    }
    const int64_t wallet = std::max<int64_t>(
        0, country_reads().cash_for_handle(country_handle));
    // During LEDGER_APPLY, unused fiscal subsidy reservations and epoch tax
    // receipts for this country have not yet been returned by FISCAL_SETTLEMENT.
    // Include them in the effective treasury balance so SET and negative DELTA
    // land on the requested end-of-day balance while preserving exact money
    // conservation.
    const int32_t country = epoch_country_index(static_cast<uint64_t>(country_handle));
    const bool has_epoch_country = country >= 0 && country < _epoch_country_count;
    const bool domestic_fiscal_active =
        (_epoch_active_tax_mask & static_cast<uint8_t>(
            (1U << CountryApi::TAX_INCOME) |
            (1U << CountryApi::TAX_CONSUMPTION) |
            (1U << CountryApi::TAX_BUSINESS))) != 0;
    const int32_t fiscal_cell_count = std::min<int32_t>(
        _cell_count.get(), static_cast<int32_t>(_epoch_cell_country.size()));
    int64_t unused_escrow = 0;
    int64_t collected_escrow = 0;
    if (has_epoch_country) {
        if (domestic_fiscal_active) {
            for (int32_t cell = 0; cell < fiscal_cell_count; ++cell) {
                if (_epoch_cell_country[static_cast<size_t>(cell)] != country) continue;
                for (int32_t kind = 0; kind < ACTIVE_TAX_KIND_COUNT; ++kind) {
                    const size_t lane = static_cast<size_t>(cell) *
                        ACTIVE_TAX_KIND_COUNT + static_cast<size_t>(kind);
                    if (lane < _fiscal_remaining.size()) {
                        unused_escrow = saturating_add(
                            unused_escrow,
                            std::max<int64_t>(0, _fiscal_remaining[lane]),
                            _saturation_count);
                    }
                    if (lane < _fiscal_epoch_collected.size()) {
                        collected_escrow = saturating_add(
                            collected_escrow,
                            std::max<int64_t>(0, _fiscal_epoch_collected[lane]),
                            _saturation_count);
                    }
                }
            }
        }
        for (int32_t tk = 0; tk < 2; ++tk) {
            const size_t idx = static_cast<size_t>(country) * 2U + static_cast<size_t>(tk);
            if (idx < _tariff_country_remaining.size()) {
                unused_escrow = saturating_add(
                    unused_escrow,
                    std::max<int64_t>(0, _tariff_country_remaining[idx]),
                    _saturation_count);
            }
        }
        for (size_t lane = 0; lane < _tariff_epoch_cells.size() &&
                              lane < _tariff_epoch_collected.size(); ++lane) {
            const int32_t cell = _tariff_epoch_cells[lane];
            if (cell < 0 || cell >= fiscal_cell_count) continue;
            if (_epoch_cell_country[static_cast<size_t>(cell)] != country) continue;
            collected_escrow = saturating_add(
                collected_escrow,
                std::max<int64_t>(0, _tariff_epoch_collected[lane]),
                _saturation_count);
        }
    }
    const int64_t effective_current = saturating_add(
        wallet,
        saturating_add(unused_escrow, collected_escrow, _saturation_count),
        _saturation_count);

    int64_t delta = 0;
    if (cmd.i32_0 == 1) {
        const int64_t target = std::max<int64_t>(0, cmd.i64_0);
        delta = target - effective_current;
    } else if (cmd.i64_0 >= 0) {
        delta = std::min(
            cmd.i64_0, std::numeric_limits<int64_t>::max() - effective_current);
    } else {
        const int64_t burn = cmd.i64_0 == std::numeric_limits<int64_t>::min()
            ? effective_current : std::min(-cmd.i64_0, effective_current);
        delta = -burn;
    }
    if (delta == 0) return true;
    if (delta > 0) {
        int64_t moved = 0;
        if (!coordinate_gm_treasury_asset(
                country_handle, CountryApi::ECONOMY_ASSET_CASH_FROM_COHORT,
                -1, delta, moved, error)) {
            return false;
        }
        settled_value = moved;
        return true;
    }

    int64_t remaining_burn = -delta;
    int64_t total_burned = 0;
    if (wallet > 0) {
        const int64_t burn_wallet = std::min(remaining_burn, wallet);
        int64_t moved = 0;
        if (!coordinate_gm_treasury_asset(
                country_handle, CountryApi::ECONOMY_ASSET_CASH_TO_COHORT,
                -1, burn_wallet, moved, error)) {
            return false;
        }
        total_burned = saturating_add(total_burned, moved, _saturation_count);
        remaining_burn = std::max<int64_t>(0, remaining_burn - moved);
        if (moved < burn_wallet) {
            settled_value = -total_burned;
            return true;
        }
    }
    if (remaining_burn > 0 && has_epoch_country) {
        int64_t burned_unused = 0;
        if (domestic_fiscal_active) {
            for (int32_t cell = 0; cell < fiscal_cell_count && remaining_burn > 0; ++cell) {
                if (_epoch_cell_country[static_cast<size_t>(cell)] != country) continue;
                for (int32_t kind = 0; kind < ACTIVE_TAX_KIND_COUNT && remaining_burn > 0; ++kind) {
                    const size_t lane = static_cast<size_t>(cell) *
                        ACTIVE_TAX_KIND_COUNT + static_cast<size_t>(kind);
                    if (lane >= _fiscal_remaining.size()) continue;
                    const int64_t avail = std::max<int64_t>(0, _fiscal_remaining[lane]);
                    if (avail <= 0) continue;
                    const int64_t take = std::min(avail, remaining_burn);
                    _fiscal_remaining[lane] -= take;
                    burned_unused = saturating_add(burned_unused, take, _saturation_count);
                    remaining_burn -= take;
                }
            }
        }
        for (int32_t tk = 0; tk < 2 && remaining_burn > 0; ++tk) {
            const size_t idx = static_cast<size_t>(country) * 2U + static_cast<size_t>(tk);
            if (idx >= _tariff_country_remaining.size()) continue;
            const int64_t avail = std::max<int64_t>(0, _tariff_country_remaining[idx]);
            if (avail <= 0) continue;
            const int64_t take = std::min(avail, remaining_burn);
            _tariff_country_remaining[idx] -= take;
            burned_unused = saturating_add(burned_unused, take, _saturation_count);
            remaining_burn -= take;
        }
        if (burned_unused > 0) {
            if (static_cast<size_t>(country) < _fiscal_escrow_by_country.size()) {
                const int64_t escrow_now = std::max<int64_t>(
                    0, _fiscal_escrow_by_country[static_cast<size_t>(country)]);
                _fiscal_escrow_by_country.write_scalar(
                    static_cast<size_t>(country),
                    std::max<int64_t>(0, escrow_now - burned_unused),
                    market_mutation_sink());
            }
            _explicit_money_burn = saturating_add(
                _explicit_money_burn, burned_unused, _saturation_count);
            total_burned = saturating_add(total_burned, burned_unused, _saturation_count);
        }

        int64_t burned_collected = 0;
        if (remaining_burn > 0 && domestic_fiscal_active) {
            for (int32_t cell = 0; cell < fiscal_cell_count && remaining_burn > 0; ++cell) {
                if (_epoch_cell_country[static_cast<size_t>(cell)] != country) continue;
                for (int32_t kind = 0; kind < ACTIVE_TAX_KIND_COUNT && remaining_burn > 0; ++kind) {
                    const size_t lane = static_cast<size_t>(cell) *
                        ACTIVE_TAX_KIND_COUNT + static_cast<size_t>(kind);
                    if (lane >= _fiscal_epoch_collected.size()) continue;
                    const int64_t avail = std::max<int64_t>(0, _fiscal_epoch_collected[lane]);
                    if (avail <= 0) continue;
                    const int64_t take = std::min(avail, remaining_burn);
                    _fiscal_epoch_collected[lane] -= take;
                    burned_collected = saturating_add(burned_collected, take, _saturation_count);
                    remaining_burn -= take;
                }
            }
        }
        for (size_t lane = 0; lane < _tariff_epoch_cells.size() &&
                              lane < _tariff_epoch_collected.size() &&
                              remaining_burn > 0; ++lane) {
            const int32_t cell = _tariff_epoch_cells[lane];
            if (cell < 0 || cell >= fiscal_cell_count) continue;
            if (_epoch_cell_country[static_cast<size_t>(cell)] != country) continue;
            const int64_t avail = std::max<int64_t>(0, _tariff_epoch_collected[lane]);
            if (avail <= 0) continue;
            const int64_t take = std::min(avail, remaining_burn);
            _tariff_epoch_collected[lane] -= take;
            burned_collected = saturating_add(burned_collected, take, _saturation_count);
            remaining_burn -= take;
        }
        if (burned_collected > 0) {
            _explicit_money_burn = saturating_add(
                _explicit_money_burn, burned_collected, _saturation_count);
            total_burned = saturating_add(total_burned, burned_collected, _saturation_count);
        }
    }
    settled_value = -total_burned;
    return true;
}

bool NativeEconomyRuntime::apply_gm_treasury_good(
        const Command &cmd, std::string &error, int64_t &settled_value) {
    settled_value = 0;
    const int64_t country_handle = static_cast<int64_t>(cmd.target_handle);
    const int32_t good_id = cmd.i32_1;
    if (_country_runtime == nullptr ||
        !country_reads().valid_handle(country_handle) ||
        good_id < 0 || good_id >= market_store().good_count.get()) {
        ++_rejected_commands;
        return true;
    }
    const int64_t current = std::max<int64_t>(
        0, country_reads().good_for_handle(country_handle, good_id));
    int64_t delta = 0;
    if (cmd.i32_0 == 1) {
        const int64_t target = std::max<int64_t>(0, cmd.i64_0);
        delta = target - current;
    } else if (cmd.i64_0 >= 0) {
        delta = std::min(cmd.i64_0, std::numeric_limits<int64_t>::max() - current);
    } else {
        const int64_t take = cmd.i64_0 == std::numeric_limits<int64_t>::min()
            ? current : std::min(-cmd.i64_0, current);
        delta = -take;
    }
    if (delta == 0) return true;
    const int32_t op = delta > 0 ? CountryApi::ECONOMY_ASSET_GOOD_FROM_MARKET
                                 : CountryApi::ECONOMY_ASSET_GOOD_TO_MARKET;
    const int64_t magnitude = delta > 0 ? delta : -delta;
    int64_t moved = 0;
    if (!coordinate_gm_treasury_asset(
            country_handle, op, good_id, magnitude, moved, error)) {
        return false;
    }
    settled_value = delta > 0 ? moved : -moved;
    return true;
}

bool NativeEconomyRuntime::apply_gm_market_stock(
        const Command &cmd, std::string &error, int64_t &settled_value) {
    (void)error;
    settled_value = 0;
    const int32_t cell = cmd.i32_0;
    const int32_t good = cmd.i32_1;
    if (cell < 0 || cell >= _cell_count.get() ||
        cell >= static_cast<int32_t>(market_store().cell_to_market.size()) ||
        good < 0 || good >= market_store().good_count.get()) {
        ++_rejected_commands;
        return true;
    }
    const int32_t market = market_store().cell_to_market[cell];
    if (market < 0 || market >= market_store().market_count.get()) {
        ++_rejected_commands;
        return true;
    }
    const int64_t idx = market_store().index(market, good);
    if (idx < 0 || static_cast<size_t>(idx) >= market_store().stock.size()) {
        ++_rejected_commands;
        return true;
    }
    const int64_t before = std::max<int64_t>(0, market_store().stock[idx]);
    int64_t target = before;
    if (cmd.i64_1 == 1) {
        target = std::max<int64_t>(0, cmd.i64_0);
    } else if (cmd.i64_0 >= 0) {
        target = saturating_add(before, cmd.i64_0, _saturation_count);
    } else {
        const int64_t take = cmd.i64_0 == std::numeric_limits<int64_t>::min()
            ? before : std::min(-cmd.i64_0, before);
        target = before - take;
    }
    if (target > before && !market_has_living_merchant(market)) {
        ++_rejected_commands;
        return true;
    }
    if (target == before) return true;
    audit_touch_market_lane(static_cast<size_t>(idx));
    market_store().stock.write_scalar(idx, target, market_mutation_sink());
    const int64_t actual_delta = target - before;
    if (actual_delta > 0) {
        _explicit_stock_delta = saturating_add(
            _explicit_stock_delta, actual_delta, _saturation_count);
    } else {
        _explicit_stock_delta = saturating_sub(
            _explicit_stock_delta, -actual_delta, _saturation_count);
    }
    settled_value = actual_delta;
    return true;
}

bool NativeEconomyRuntime::credit_war_loot_asset(
        int64_t country_handle, bool is_cash, int32_t good_id, int64_t amount,
        int64_t &committed, std::string &error) {
    const int32_t op = is_cash ? CountryApi::ECONOMY_ASSET_CASH_FROM_COHORT
                               : CountryApi::ECONOMY_ASSET_GOOD_FROM_MARKET;
    return coordinate_gm_treasury_asset(
        country_handle, op, is_cash ? -1 : good_id, amount, committed, error);
}

} // namespace pk
