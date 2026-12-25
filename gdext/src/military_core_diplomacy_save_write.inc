    // Envoys, money and records of section 29; read by military_core_diplomacy_save.inc.
    w.u64(_next_proposal_id);
    w.u64(_next_payment_id);
    w.u64(_next_note_id);
    w.u32(uint32_t(_diplo_proposals.size()));
    for (const auto &row : _diplo_proposals) {
        w.u64(row.id);
        w.u8(row.kind);
        w.u8(row.join_reason);
        w.u64(row.from_handle);
        w.u64(row.to_handle);
        w.i64(row.created_day);
        w.i32(row.war_id);
        w.i64(row.amount);
        w.u32(uint32_t(row.ints.size()));
        for (const int32_t value : row.ints) w.i32(value);
        w.u32(uint32_t(row.longs.size()));
        for (const int64_t value : row.longs) w.i64(value);
    }
    w.u32(uint32_t(_diplo_payments.size()));
    for (const auto &row : _diplo_payments) {
        w.u64(row.id);
        w.u8(row.treaty);
        w.u64(row.from_handle);
        w.u64(row.to_handle);
        w.i64(row.amount);
        w.i32(row.gain);
        w.i64(row.caller);
        w.u64(row.proposer_handle);
        w.u64(row.target_handle);
        w.u32(uint32_t(row.trade_items.size()));
        for (const auto &it : row.trade_items) {
            w.u8(it.kind);
            w.u8(it.side);
            w.i32(it.subject);
            w.i64(it.amount);
        }
    }
    w.u32(uint32_t(_diplo_notes.size()));
    for (const auto &row : _diplo_notes) {
        w.u64(row.id);
        w.i64(row.day);
        w.u8(row.kind);
        w.u8(row.detail);
        w.u64(row.from_handle);
        w.u64(row.to_handle);
        w.i64(row.value);
    }
