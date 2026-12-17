    // D7T1 must retain all three durable shapes: terminal rows, a Country
    // request that has not yet been polled, and an Economy-origin request
    // waiting for Country prepare. The Country apply marker is included to
    // prove a restored duplicate cannot apply the same asset mutation twice.
    probe._country_economy_asset_committed.insert(request.request_id);
    RuntimeEconomyAssetRequest pending = request;
    pending.operation = RuntimeEconomyAssetOperation::FISCAL_RESERVE;
    pending.state = RuntimeEconomyAssetState::COUNTRY_PREPARED;
    pending.transaction_id = 7002;
    pending.request_id = 7102;
    pending.day = 13;
    pending.operation_sequence = 100;
    pending.continuation_index = 0;
    pending.peer_generation = 9;
    pending.good_count = 0;
    pending.good_id = -1;
    pending.good_ids = {};
    pending.good_quantities = {};
    pending.requested_quantity = 5;
    pending.prepared_quantity = 5;
    pending.requested_cash = 5;
    pending.reserved_cash = 5;
    pending.requested_goods_total = 0;
    pending.reserved_goods_total = 0;
    if (!probe.publish_country_economy_asset_requests({pending}, publish_error)) {
        error = publish_error.empty()
            ? "country_economy_asset_self_test_pending_seed_failed"
            : publish_error;
        return false;
    }
    RuntimeEconomyAssetRequest dispatched_pending;
    if (!probe.poll_country_economy_asset_request(dispatched_pending) ||
        dispatched_pending.request_id != pending.request_id) {
        error = "country_economy_asset_self_test_pending_dispatch_failed";
        return false;
    }
    RuntimeEconomyAssetRequest origin = pending;
    origin.operation = RuntimeEconomyAssetOperation::FISCAL_RETURN;
    origin.state = RuntimeEconomyAssetState::CREATED;
    origin.transaction_id = 7003;
    origin.request_id = 7103;
    origin.operation_sequence = 101;
    origin.prepared_quantity = 0;
    origin.reserved_cash = 0;
    if (!probe.enqueue_economy_origin_country_asset(origin, publish_error)) {
        error = publish_error.empty()
            ? "country_economy_asset_self_test_origin_seed_failed"
            : publish_error;
        return false;
    }
    std::vector<uint8_t> journal;
    std::string journal_error;
    // Terminal history may predate the current transport session. Its matched
    // request/result identity remains durable; unresolved requests may not.
    probe._country_economy_asset_requests.at(request.request_id).session_epoch = 40;
    probe._country_economy_asset_results.at(request.request_id).session_epoch = 40;
    probe._country_economy_asset_terminal_results.at(request.request_id).session_epoch = 40;
    if (!probe.serialize_country_economy_asset_journal(journal, journal_error) ||
        journal.size() < 16u) {
        error = journal_error.empty()
            ? "country_economy_asset_self_test_journal_encode_failed"
            : journal_error;
        return false;
    }
    auto restored = std::make_unique<NativeSimulationHost>();
    restored->_country_worker_session_epoch = 52;
    if (!restored->restore_country_economy_asset_journal(
            journal.data(), journal.size(), journal_error)) {
        error = journal_error.empty()
            ? "country_economy_asset_self_test_journal_restore_failed"
            : journal_error;
        return false;
    }
    probe._country_economy_asset_requests.at(pending.request_id).session_epoch = 40;
    std::vector<uint8_t> stale_pending_journal;
    if (!probe.serialize_country_economy_asset_journal(stale_pending_journal, journal_error)) {
        error = "country_economy_asset_self_test_stale_pending_encode_failed";
        return false;
    }
    auto stale_pending_restore = std::make_unique<NativeSimulationHost>();
    stale_pending_restore->_country_worker_session_epoch = 52;
    if (stale_pending_restore->restore_country_economy_asset_journal(
            stale_pending_journal.data(), stale_pending_journal.size(), journal_error) ||
        journal_error != "d7_transaction_journal_request_invalid") {
        error = "country_economy_asset_self_test_stale_pending_accepted";
        return false;
    }
    probe._country_economy_asset_requests.at(pending.request_id).session_epoch = 41;
    RuntimeEconomyAssetRequest bootstrap_history = request;
    bootstrap_history.operation = RuntimeEconomyAssetOperation::FISCAL_COLLECT;
    bootstrap_history.origin_domain = static_cast<uint32_t>(RuntimeDomainId::ECONOMY);
    bootstrap_history.day = -1;
    if (!economy_asset_journal_request_valid(bootstrap_history, journal_error, true) ||
        economy_asset_journal_request_valid(bootstrap_history, journal_error, false)) {
        error = "country_economy_asset_self_test_bootstrap_history_invalid";
        return false;
    }
    const auto restored_terminal =
        restored->_country_economy_asset_terminal_results.find(request.request_id);
    const auto restored_pending =
        restored->_country_economy_asset_requests.find(pending.request_id);
    const auto restored_origin =
        restored->_country_economy_asset_requests.find(origin.request_id);
    if (restored_terminal ==
            restored->_country_economy_asset_terminal_results.end() ||
        restored_pending == restored->_country_economy_asset_requests.end() ||
        restored_origin == restored->_country_economy_asset_requests.end() ||
        restored_pending->second.transaction_id != pending.transaction_id ||
        restored_origin->second.transaction_id != origin.transaction_id ||
        restored_pending->second.session_epoch != 52 ||
        restored_origin->second.session_epoch != 52 ||
        restored->_country_economy_asset_committed.find(request.request_id) ==
            restored->_country_economy_asset_committed.end()) {
        error = "country_economy_asset_self_test_journal_identity_failed";
        return false;
    }
    const RuntimeEconomyAssetProtocolStatus restored_status =
        restored->country_economy_asset_protocol_status();
    if (restored_status.queued_requests != 1 ||
        restored_status.pending_requests != 2 ||
        restored_status.terminal_requests != 1 ||
        restored_status.recovered_transactions != 3) {
        error = "country_economy_asset_self_test_journal_status_failed";
        return false;
    }
    RuntimeEconomyAssetRequest rebound_pending;
    if (!restored->poll_country_economy_asset_request(rebound_pending) ||
        rebound_pending.request_id != pending.request_id ||
        rebound_pending.session_epoch != 52) {
        error = "country_economy_asset_self_test_pending_requeue_failed";
        return false;
    }
    if (restored->_economy_origin_asset_queue.empty() ||
        restored->_economy_origin_asset_queue.front() != origin.request_id) {
        error = "country_economy_asset_self_test_origin_requeue_failed";
        return false;
    }
    RuntimeEconomyAssetResult old_session = completed;
    if (restored->submit_country_economy_asset_result(
            old_session, result_error) ||
        result_error != "country_economy_asset_result_session_mismatch") {
        error = "country_economy_asset_self_test_old_session_guard_failed";
        return false;
    }
    RuntimeEconomyAssetResult rebound = completed;
    rebound.session_epoch = 52;
    if (!restored->submit_country_economy_asset_result(rebound, result_error) ||
        restored->country_economy_asset_protocol_status().duplicate_messages == 0) {
        error = result_error.empty()
            ? "country_economy_asset_self_test_restored_duplicate_failed"
            : result_error;
        return false;
    }
    restored->acknowledge_country_economy_asset_consumed(request.request_id);
    if (restored->_country_economy_asset_requests.find(request.request_id) !=
            restored->_country_economy_asset_requests.end() ||
        restored->_country_economy_asset_terminal_results.find(request.request_id) !=
            restored->_country_economy_asset_terminal_results.end() ||
        restored->_country_economy_asset_requests.find(pending.request_id) ==
            restored->_country_economy_asset_requests.end()) {
        error = "country_economy_asset_self_test_consumed_retirement_failed";
        return false;
    }
    std::vector<uint8_t> retired_journal;
    if (!restored->serialize_country_economy_asset_journal(
            retired_journal, journal_error)) {
        error = journal_error.empty()
            ? "country_economy_asset_self_test_retired_journal_encode_failed"
            : journal_error;
        return false;
    }
    auto retired_restore = std::make_unique<NativeSimulationHost>();
    retired_restore->_country_worker_session_epoch = 54;
    if (!retired_restore->restore_country_economy_asset_journal(
            retired_journal.data(), retired_journal.size(), journal_error) ||
        retired_restore->_country_economy_asset_requests.find(request.request_id) !=
            retired_restore->_country_economy_asset_requests.end() ||
        retired_restore->_country_economy_asset_requests.find(pending.request_id) ==
            retired_restore->_country_economy_asset_requests.end()) {
        error = journal_error.empty()
            ? "country_economy_asset_self_test_retired_journal_restore_failed"
            : journal_error;
        return false;
    }
    std::vector<uint8_t> corrupted = journal;
    corrupted[4] ^= 0xffu;
    auto corrupt_probe = std::make_unique<NativeSimulationHost>();
    corrupt_probe->_country_worker_session_epoch = 53;
    if (corrupt_probe->restore_country_economy_asset_journal(
            corrupted.data(), corrupted.size(), journal_error)) {
        error = "country_economy_asset_self_test_corrupt_journal_accepted";
        return false;
    }
