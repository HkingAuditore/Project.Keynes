bool NativeSimulationHost::prepare_worker_cohort_cash(
        RuntimeEconomyAssetRequest &request, std::string &error) {
    error.clear();
    // Contract violations. Wrong thread, Country not worker-authoritative, or
    // an operation outside the M2 cohort-cash pair are caller bugs: no retry
    // can make them valid.
    const bool gm_treasury_good =
        (request.operation == RuntimeEconomyAssetOperation::GOOD_FROM_MARKET ||
         request.operation == RuntimeEconomyAssetOperation::GOOD_TO_MARKET) &&
        request.target_slot == -1 && request.target_handle == 0 &&
        request.requested_cash == 0 && request.good_count == 1;
    if (!on_worker_thread() ||
        !domain_is_worker_authoritative(RuntimeDomainId::COUNTRY) ||
        (!gm_treasury_good &&
         request.operation != RuntimeEconomyAssetOperation::CASH_TO_COHORT &&
         request.operation != RuntimeEconomyAssetOperation::CASH_FROM_COHORT &&
         // Army pay (opcode 34) uses the same synchronous peer cycle for its
         // treasury debit: prepare -> Economy side effect -> finish, all inside
         // one epoch so the debit and the lane credit share an audit window.
         request.operation != RuntimeEconomyAssetOperation::TREASURY_SPEND)) {
        error = "country_worker_cohort_cash_boundary_invalid";
        return false;
    }
    // Timing window, not a contract violation. Country's plan for this day is
    // still open (its stage parked on a peer/asset terminal), so the POD
    // snapshot this prepare would read is mid-plan. Nothing has been allocated
    // or published yet, so the caller can safely retry on a later pulse once
    // commit_day closes the window.
    if (_country_pod_plan_active.load(std::memory_order_acquire)) {
        error = "country_economy_asset_country_plan_pending";
        return false;
    }
    request.session_epoch = _country_worker_session_epoch;
    request.request_id = allocate_command_request_id();
    request.transaction_id = request.request_id;
    request.operation_sequence = request.request_id;
    request.origin_domain = static_cast<uint32_t>(RuntimeDomainId::ECONOMY);
    const RuntimeCountryPodSnapshot *borrowed =
        _country_pod_authority.borrow_state();
    if (borrowed == nullptr) {
        error = "country_pod_not_bootstrapped";
        return false;
    }
    if (economy_asset_operation_debits_country(request.operation) &&
        request.requested_cash > 0) {
        const int32_t slot = find_country_slot_for_asset(
            *borrowed, request.country_slot, request.country_handle);
        if (slot >= 0) {
            int64_t in_flight = 0;
            {
                std::lock_guard<std::mutex> lock(_country_transport_mutex);
                in_flight = reserved_uncommitted_country_cash_locked(
                    _country_economy_asset_requests,
                    _country_economy_asset_terminal_results,
                    _country_economy_asset_committed,
                    slot, 0);
            }
            const int64_t available = std::max<int64_t>(
                0, borrowed->country_cash[static_cast<size_t>(slot)] - in_flight);
            const bool partial_fill =
                request.operation == RuntimeEconomyAssetOperation::CASH_TO_COHORT ||
                (request.operation == RuntimeEconomyAssetOperation::TREASURY_SPEND &&
                 request.target_handle != 0);
            if (partial_fill) {
                if (available <= 0) {
                    error = "country_economy_asset_cash_insufficient";
                    return false;
                }
                if (request.requested_cash > available) {
                    request.requested_cash = available;
                    request.requested_quantity = available;
                }
            } else if (available < request.requested_cash) {
                error = "country_economy_asset_cash_insufficient";
                return false;
            }
        }
    }
    if (gm_treasury_good) {
        const int32_t slot = find_country_slot_for_asset(
            *borrowed, request.country_slot, request.country_handle);
        const int32_t good = request.good_ids[0];
        if (slot < 0 || good < 0 ||
            good >= static_cast<int32_t>(borrowed->good_count) ||
            request.good_quantities[0] <= 0) {
            error = "country_economy_asset_good_invalid";
            return false;
        }
        const size_t good_idx = static_cast<size_t>(slot) * borrowed->good_count +
            static_cast<size_t>(good);
        if (good_idx >= borrowed->country_goods.size()) {
            error = "country_economy_asset_good_invalid";
            return false;
        }
        const int64_t stock = std::max<int64_t>(0, borrowed->country_goods[good_idx]);
        if (request.operation == RuntimeEconomyAssetOperation::GOOD_TO_MARKET) {
            int64_t in_flight = 0;
            {
                std::lock_guard<std::mutex> lock(_country_transport_mutex);
                in_flight = reserved_uncommitted_country_good_locked(
                    _country_economy_asset_requests,
                    _country_economy_asset_terminal_results,
                    _country_economy_asset_committed,
                    slot, request.country_handle, good, 0, true);
            }
            const int64_t available = std::max<int64_t>(0, stock - in_flight);
            if (available <= 0) {
                error = "country_economy_asset_goods_insufficient";
                return false;
            }
            if (request.good_quantities[0] > available) {
                request.good_quantities[0] = available;
                request.requested_quantity = available;
                request.requested_goods_total = available;
            }
        } else if (stock > INT64_MAX - request.good_quantities[0]) {
            error = "country_economy_asset_goods_overflow";
            return false;
        }
    } else if (economy_asset_operation_debits_country_goods(request.operation) &&
               request.good_count > 0) {
        const int32_t slot = find_country_slot_for_asset(
            *borrowed, request.country_slot, request.country_handle);
        if (slot >= 0) {
            const size_t country = static_cast<size_t>(slot);
            for (uint32_t i = 0; i < request.good_count &&
                 i < RUNTIME_ECONOMY_ASSET_GOOD_CAPACITY; ++i) {
                const int32_t good = request.good_ids[i];
                const int64_t qty = request.good_quantities[i];
                if (qty <= 0) continue;
                if (good < 0 || good >= static_cast<int32_t>(borrowed->good_count)) {
                    error = "country_economy_asset_good_invalid";
                    return false;
                }
                int64_t req_for_good = qty;
                for (uint32_t j = i + 1; j < request.good_count &&
                     j < RUNTIME_ECONOMY_ASSET_GOOD_CAPACITY; ++j) {
                    if (request.good_ids[j] == good && request.good_quantities[j] > 0) {
                        req_for_good = req_for_good >
                            std::numeric_limits<int64_t>::max() - request.good_quantities[j]
                            ? std::numeric_limits<int64_t>::max()
                            : req_for_good + request.good_quantities[j];
                    }
                }
                const size_t good_idx = country * borrowed->good_count +
                    static_cast<size_t>(good);
                if (good_idx >= borrowed->country_goods.size()) {
                    error = "country_economy_asset_good_invalid";
                    return false;
                }
                int64_t in_flight = 0;
                {
                    std::lock_guard<std::mutex> lock(_country_transport_mutex);
                    in_flight = reserved_uncommitted_country_good_locked(
                        _country_economy_asset_requests,
                        _country_economy_asset_terminal_results,
                        _country_economy_asset_committed,
                        slot, request.country_handle, good, 0, true);
                }
                const int64_t available = std::max<int64_t>(
                    0, borrowed->country_goods[good_idx] - in_flight);
                if (available < req_for_good) {
                    error = "country_economy_asset_goods_insufficient";
                    return false;
                }
            }
        }
    }
    if (!country_core_apply_economy_asset_prepare(
            *borrowed, _country_pod_catalog, request, error)) return false;
    if (request.operation == RuntimeEconomyAssetOperation::CASH_FROM_COHORT &&
        borrowed->country_cash[static_cast<size_t>(request.country_slot)] >
            INT64_MAX - request.requested_cash) {
        error = "country_worker_cohort_cash_treasury_overflow";
        return false;
    }
    // Both owners execute on this thread. Publish directly to the existing
    // peer queue; there is no later Country stage to prepare this same day.
    return publish_country_economy_asset_requests({request}, error);
}
