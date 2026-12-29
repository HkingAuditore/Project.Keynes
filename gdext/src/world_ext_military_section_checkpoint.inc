std::vector<uint8_t> NativeMilitaryRuntime::encode() const {
    const std::vector<uint8_t> core_bytes = core().encode();
    std::vector<uint8_t> out;
    out.reserve(core_bytes.size() + 8 * (_military_pending_intents.size() * 9 + 4) + 64);
    const auto append_u32 = [](std::vector<uint8_t> &buffer, uint32_t value) {
        for (int i = 0; i < 4; ++i) buffer.push_back(static_cast<uint8_t>(value >> (i * 8)));
    };
    const auto append_u64 = [](std::vector<uint8_t> &buffer, uint64_t value) {
        for (int i = 0; i < 8; ++i) buffer.push_back(static_cast<uint8_t>(value >> (i * 8)));
    };
    append_u32(out, kMilitaryBridgeMagic);
    append_u32(out, kMilitaryBridgeWrapperVersion);
    append_u32(out, static_cast<uint32_t>(core_bytes.size()));
    out.insert(out.end(), core_bytes.begin(), core_bytes.end());
    append_u64(out, static_cast<uint64_t>(std::max<int64_t>(0, _military_sequence)));
    append_u64(out, static_cast<uint64_t>(std::max<int64_t>(-1, _military_last_step_day)));
    if (_military_receipts) {
        append_u64(out, static_cast<uint64_t>(
            std::max<int64_t>(0, _military_receipts->after_request_id)));
    } else {
        append_u64(out, 0);
    }
    append_u64(out, _military_pod_request);
    append_u32(out, static_cast<uint32_t>(_military_pending_intents.size()));
    for (const MilitaryPendingIntent &row : _military_pending_intents) {
        append_u32(out, row.kind);
        append_u32(out, static_cast<uint32_t>(row.authority));
        append_u32(out, static_cast<uint32_t>(row.cell));
        append_u32(out, static_cast<uint32_t>(row.good));
        append_u64(out, row.source_id);
        append_u64(out, row.country_handle);
        append_u64(out, static_cast<uint64_t>(row.count));
        append_u64(out, static_cast<uint64_t>(row.amount));
        append_u64(out, static_cast<uint64_t>(row.sequence));
        append_u64(out, static_cast<uint64_t>(row.request_id));
        append_u64(out, static_cast<uint64_t>(row.effective_day));
        append_u32(out, row.receipt_pending);
        append_u64(out, static_cast<uint64_t>(row.target_handle));
        append_u32(out, static_cast<uint32_t>(row.target_signature));
        append_u32(out, static_cast<uint32_t>(row.opcode));
    }
    return out;
}

Dictionary NativeMilitaryRuntime::restore(const PackedByteArray &bytes) {
    if (bytes.is_empty()) return military_fail("pkmi_empty");
    const uint8_t *data = bytes.ptr();
    const size_t size = static_cast<size_t>(bytes.size());
    size_t at = 0;
    const auto read_u32 = [&](uint32_t &value) {
        if (size - at < 4) return false;
        value = 0;
        for (int i = 0; i < 4; ++i) value |= static_cast<uint32_t>(data[at++]) << (i * 8);
        return true;
    };
    const auto read_u64 = [&](uint64_t &value) {
        if (size - at < 8) return false;
        value = 0;
        for (int i = 0; i < 8; ++i) value |= static_cast<uint64_t>(data[at++]) << (i * 8);
        return true;
    };
    uint32_t magic = 0, version = 0, core_size = 0;
    if (!read_u32(magic) || magic != kMilitaryBridgeMagic)
        return military_fail("pkmi_wrapper_magic_invalid");
    if (!read_u32(version) || version != kMilitaryBridgeWrapperVersion)
        return military_fail("pkmi_wrapper_version_mismatch_expected_6");
    if (!read_u32(core_size) || size - at < core_size) return military_fail("pkmi_wrapper_truncated");
    const auto *core_data = data + at;
    at += core_size;
    uint64_t sequence = 0, last_day = 0, receipt_cursor = 0;
    if (!read_u64(sequence) || !read_u64(last_day) || !read_u64(receipt_cursor))
        return military_fail("pkmi_wrapper_truncated");
    if (sequence > INT64_MAX || receipt_cursor > INT64_MAX || (last_day > INT64_MAX && last_day != UINT64_MAX))
        return military_fail("pkmi_wrapper_cursor_invalid");
    uint64_t request_cursor = 0;
    if (!read_u64(request_cursor) || request_cursor == 0)
        return military_fail("pkmi_request_cursor_invalid");
    uint32_t pending_count = 0;
    if (!read_u32(pending_count) || pending_count > (1u << 20))
        return military_fail("pkmi_pending_invalid");
    constexpr size_t pending_bytes = 7 * sizeof(uint32_t) + 8 * sizeof(uint64_t);
    if (size - at != pending_count * pending_bytes) return military_fail("pkmi_pending_size_invalid");
    std::vector<MilitaryPendingIntent> pending;
    pending.reserve(pending_count);
    std::vector<uint64_t> conversions;
    // A pre-step bootstrap may carry D1 work. Older unsettled rows are
    // valid, but a military D seal cannot contain work issued after D.
    const uint64_t latest_due = last_day == UINT64_MAX ? 1 : last_day + 1;
    bool invalid_day = false;
    for (uint32_t i = 0; i < pending_count; ++i) {
        uint32_t kind = 0, authority = 0, cell = 0, good = 0, receipt_pending = 0;
        uint64_t source_id = 0, country = 0, count = 0, amount = 0, seq = 0, request = 0, day = 0;
        if (!read_u32(kind) || !read_u32(authority) || !read_u32(cell) || !read_u32(good) ||
            !read_u64(source_id) || !read_u64(country) || !read_u64(count) ||
            !read_u64(amount) || !read_u64(seq) || !read_u64(request) || !read_u64(day) ||
            !read_u32(receipt_pending))
            return military_fail("pkmi_wrapper_truncated");
        uint64_t target_handle = 0;
        uint32_t target_signature = 0xffffffffu, opcode = 0;
        if (version >= 2u &&
            (!read_u64(target_handle) || !read_u32(target_signature) || !read_u32(opcode)))
            return military_fail("pkmi_wrapper_truncated");
        if (authority < 1 || authority > 4 || receipt_pending > 3 || kind > UINT16_MAX)
            return military_fail("pkmi_pending_invalid");
        if (kind == MILITARY_INTENT_CASUALTY &&
            (authority != 2 || opcode != EconomyApi::COMMAND_ARMY_DISEMBARK || !source_id ||
             source_id != target_handle || !country || cell >= uint32_t(core().terrain().cell_count) ||
             !count || count > INT64_MAX)) return military_fail("pkmi_casualty_source_invalid");
        if (kind == MILITARY_INTENT_GARRISON_CASUALTY &&
            (authority != 2 || !country || cell >= uint32_t(core().terrain().cell_count) ||
             !count || count > uint64_t(MILITARY_DISCHARGE_CHUNK) || count != ((source_id >> 48) & 0xFFFFull) ||
             (receipt_pending == 1 && (opcode != EconomyApi::COMMAND_ADD_POPULATION || !target_handle))))
            return military_fail("pkmi_garrison_casualty_invalid");
        if (kind == MILITARY_INTENT_WAR_DEVASTATION &&
            (authority != 2 || opcode != EconomyApi::COMMAND_MILITARY_WAR_DEVASTATION ||
             cell >= uint32_t(core().terrain().cell_count) || amount == 0 || amount > INT64_MAX))
            return military_fail("pkmi_war_devastation_invalid");
        const bool personnel = authority == 2 && receipt_pending == 1 &&
            (opcode == EconomyApi::COMMAND_MILITARY_CONVERT_COHORT || opcode == EconomyApi::COMMAND_ADD_POPULATION ||
             (opcode >= EconomyApi::COMMAND_ARMY_EMBARK && opcode <= EconomyApi::COMMAND_ARMY_SPLIT_LANES));
        if (personnel &&
            (!request || request >= request_cursor || request > INT64_MAX || !count || count > INT64_MAX))
            return military_fail("pkmi_conversion_request_invalid");
        if (personnel)
            conversions.push_back(request);
        MilitaryPendingIntent row;
        row.target_handle = static_cast<int64_t>(target_handle);
        row.target_signature = static_cast<int32_t>(target_signature);
        row.opcode = static_cast<int32_t>(opcode);
        row.kind = static_cast<uint16_t>(kind);
        row.authority = static_cast<uint8_t>(authority);
        row.cell = static_cast<int32_t>(cell);
        row.good = static_cast<int32_t>(good);
        row.source_id = source_id;
        row.country_handle = country;
        row.count = static_cast<int64_t>(count);
        row.amount = static_cast<int64_t>(amount);
        row.sequence = static_cast<int64_t>(seq);
        row.request_id = static_cast<int64_t>(request);
        invalid_day |= day == 0 || day > INT64_MAX || day > latest_due;
        row.effective_day = static_cast<int64_t>(day);
        row.receipt_pending = static_cast<uint8_t>(receipt_pending);
        pending.push_back(row);
    }
    std::sort(conversions.begin(), conversions.end());
    if (std::adjacent_find(conversions.begin(), conversions.end()) != conversions.end())
        return military_fail("pkmi_conversion_request_duplicate");
    if (invalid_day) return military_fail("pkmi_pending_day_invalid");
    // The core restore swaps only after successful validation. Nothing in the
    // wrapper may fail after that swap, including a truncated pending tail.
    auto cursor = std::make_unique<MilitaryReceiptCursor>();
    cursor->after_request_id = static_cast<int64_t>(receipt_cursor);
    std::string error;
    std::vector<MilitaryIntent> installments, purchases, goods;
    std::set<int64_t> goods_requests, goods_sequences, payroll_requests;
    for (const auto &row : pending) {
        if (row.kind == MILITARY_INTENT_TRANSFER_GOODS) {
            // Country opcode 24 lives in the command, not row.opcode. The
            // pending row retains the requested count until the terminal fold.
            // A rejected batch (3) has no request id; success never parks here.
            if (row.authority != 1 || (row.receipt_pending != 1 && row.receipt_pending != 3) ||
                row.request_id < 0 || (row.receipt_pending == 1 && !row.request_id) ||
                row.sequence <= 0 || uint64_t(row.sequence) > sequence || row.opcode ||
                row.target_handle || row.target_signature != -1 ||
                !goods_sequences.insert(row.sequence).second ||
                (row.request_id && !goods_requests.insert(row.request_id).second))
                return military_fail("pkmi_goods_request_invalid");
            MilitaryIntent item;
            item.kind = row.kind; item.source_id = row.source_id; item.country_a = row.country_handle;
            item.cell = row.cell; item.good = row.good; item.count = row.count; item.amount = row.amount;
            goods.push_back(item);
            continue;
        }
        if (row.kind == MILITARY_INTENT_PROCURE_GOOD || row.authority == 4) {
            // Successful fills are transient: Economy supplies them during
            // the receipt fold and the same fold removes them before saving.
            if (row.kind != MILITARY_INTENT_PROCURE_GOOD || row.authority != 4 ||
                row.opcode != EconomyApi::COMMAND_MILITARY_PURCHASE ||
                (row.receipt_pending != 1 && row.receipt_pending != 3) ||
                !row.source_id || row.source_id >= INT32_MAX || !row.country_handle ||
                row.country_handle != uint64_t(row.target_handle) ||
                row.sequence != kMilitaryPurchaseSequenceBase + int64_t(row.source_id))
                return military_fail("pkmi_purchase_request_invalid");
            MilitaryIntent item;
            item.kind = row.kind; item.source_id = row.source_id; item.country_a = row.country_handle;
            item.cell = row.cell; item.good = row.good; item.count = row.count; item.amount = row.amount;
            purchases.push_back(item);
            continue;
        }
        // Only awaiting (1) and refused (3) survive the day boundary. A
        // success (2) carries actual amounts only during the terminal fold.
        if (row.receipt_pending != 1 && row.receipt_pending != 3)
            return military_fail("pkmi_pending_state_invalid");
        const bool garrison = row.opcode == EconomyApi::COMMAND_MILITARY_GARRISON_PAY;
        const bool army = row.opcode == EconomyApi::COMMAND_ARMY_LANE_PAY;
        if (row.receipt_pending == 1 && (garrison || army ||
                row.kind == MILITARY_INTENT_PAY_WAGES || row.kind == MILITARY_INTENT_ARMY_PAY)) {
            // Legacy cohort transfers settle by sequence, not a POD terminal.
            if (row.authority == 2 && row.kind == MILITARY_INTENT_PAY_WAGES &&
                row.opcode == EconomyApi::COMMAND_TRANSFER_TO_COHORT && !row.request_id) continue;
            if (row.authority != 2 || (!army && !garrison) ||
                row.kind != (army ? MILITARY_INTENT_ARMY_PAY : MILITARY_INTENT_PAY_WAGES) ||
                row.amount <= 0 || row.request_id <= 0 || uint64_t(row.request_id) >= request_cursor)
                return military_fail("pkmi_payroll_request_invalid");
            // Personnel and both pay lanes allocate from the same counter.
            // Country request ids and stable purchase sequences do not.
            if (!payroll_requests.insert(row.request_id).second ||
                std::binary_search(conversions.begin(), conversions.end(), uint64_t(row.request_id)))
                return military_fail("pkmi_payroll_request_duplicate");
        }
        if (row.kind != MILITARY_INTENT_TRANSFER_CASH || !(row.source_id >> 32)) continue;
        if (row.authority != 1 || (row.receipt_pending == 1 && !row.request_id))
            return military_fail("pkmi_installment_request_invalid");
        MilitaryIntent item;
        item.country_a = row.country_handle;
        item.source_id = row.source_id;
        item.amount = row.amount;
        installments.push_back(item);
    }
    std::sort(purchases.begin(), purchases.end(), [](const auto &a, const auto &b) {
        return a.source_id < b.source_id;
    });
    if (!goods.empty()) for (const auto &row : pending) {
        if (row.authority == 1 && row.kind != MILITARY_INTENT_TRANSFER_GOODS &&
            (goods_requests.count(row.request_id) || goods_sequences.count(row.sequence)))
            return military_fail("pkmi_goods_request_invalid");
    }
    // Economy drains its queue before Military folds receipts. A pending row
    // wakes even an idle military core. At a sealed ACTIVE boundary an admitted
    // D+1 payment therefore names the queued order, never a historical terminal.
    // Compare before core().restore swaps any state. Refusals carry no claim.
    const auto *orders = _runtime_host ? _runtime_host->restore_economy_orders() : nullptr;
    if (orders) for (auto &row : pending) {
        if (row.receipt_pending != 1) continue;
        const bool purchase = row.authority == 4;
        const bool wage = row.authority == 2 && (row.opcode == EconomyApi::COMMAND_MILITARY_GARRISON_PAY ||
            row.opcode == EconomyApi::COMMAND_ARMY_LANE_PAY);
        if (!purchase && !wage) continue;
        const auto it = orders->find(uint64_t(purchase ? row.sequence : row.request_id));
        const char *reason = purchase ? "pkmi_purchase_order_mismatch" : "pkmi_payroll_order_mismatch";
        if (purchase && it == orders->end() && uint64_t(row.effective_day) < latest_due) {
            const auto &results = _runtime_host->restore_purchase_results();
            if (results.rejected.count(row.sequence)) {
                row.receipt_pending = 3;
                continue;
            }
            // 延迟领取仍走正常回执结算。禁止把已交付或已排队清理的成交再发一次。
            const auto found = results.claimable.find(row.sequence);
            if (found == results.claimable.end()) return military_fail(reason);
            const auto &fill = found->second;
            if (fill.day < row.effective_day || uint64_t(fill.day) > last_day ||
                fill.payer != row.country_handle || fill.cell != row.cell || fill.good != row.good ||
                fill.quantity > row.count || fill.paid > row.amount) return military_fail(reason);
            continue;
        }
        if (it == orders->end() || uint64_t(row.effective_day) != latest_due) return military_fail(reason);
        const auto &order = it->second;
        if (order.opcode != row.opcode || order.target_cell != row.cell || order.target_cohort != row.target_handle ||
            (purchase ? (order.target_country != row.good || order.payload0 != row.count || order.payload1 != row.amount)
                      : (order.payload0 != row.amount || uint64_t(order.payload1) != row.country_handle)))
            return military_fail(reason);
    }
    if (!core().restore(core_data, core_size, error, &installments, &purchases, &goods)) {
        Dictionary out;
        out["ok"] = false;
        out["reason"] = String(error.c_str());
        return out;
    }
    reset_military_publication(*this);
    _military_sequence = static_cast<int64_t>(sequence);
    _military_last_step_day = static_cast<int64_t>(last_day);
    _military_receipts = std::move(cursor);
    _military_pod_request = request_cursor;
    _military_pending_intents = std::move(pending);
    // Economy settlement fold restarts over the retained trace window; rows
    // are matched by their (saved, monotone) command sequence. v1 rows carry
    // no opcode and resolve through the receipt timeout.
    _military_economy_event_cursor = -1;
    _military_economy_seen_day = -1;
    _military_forced_run_day = -1;
    ++_military_render_revision;
    const MilitaryReport &report = core().report();
    Dictionary out;
    out["ok"] = true;
    out["reason"] = String();
    out["day"] = report.day;
    out["last_step_day"] = _military_last_step_day;
    out["pending_intents"] = static_cast<int64_t>(_military_pending_intents.size());
    out["sequence_cursor"] = _military_sequence;
    out["state_hash"] = static_cast<int64_t>(
        core().state_hash() & 0x7fffffffffffffffll);
    return out;
}

PackedByteArray DCWorldExt::encode_military_state() const {
    if (!_military) return {};
    const bool active = military_executor_active();
    const auto frame = active ? _military->read() : nullptr;
    if (active && !frame) return {};
    const std::vector<uint8_t> wire = frame ? frame->archive : _military->encode();
    PackedByteArray out;
    out.resize(static_cast<int64_t>(wire.size()));
    if (!wire.empty()) std::memcpy(out.ptrw(), wire.data(), wire.size());
    return out;
}

Dictionary DCWorldExt::restore_military_state(const PackedByteArray &bytes) {
    if (!_military) return military_unavailable();
    if (military_executor_active()) return military_fail("military_executor_owns_state");
    auto result = _military->restore_checkpoint(bytes);
    if (bool(result.get("ok", false))) _military_render_selected_army = 0;
    return result;
}
