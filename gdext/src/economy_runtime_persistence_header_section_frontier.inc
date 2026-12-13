    if (!read_id_table(bytes, cursor, professions) || !read_id_table(bytes, cursor, ethnicities) ||
        !read_id_table(bytes, cursor, good_ids) || !read_id_table(bytes, cursor, plan_ids)) {
        error = "save_header_payload_truncated";
        return false;
    }
    int32_t sparse_disabled = 0;
    if (schema >= 71) {
        int32_t mode = 0, interval = 0;
        if (!read_le(bytes, cursor, mode) || mode != _investment_sparse_mode ||
                !read_le(bytes, cursor, interval) || interval != _full_audit_verify_interval_days ||
                !read_le(bytes, cursor, sparse_disabled) || sparse_disabled < 0 ||
                sparse_disabled > 1 || (mode == 0 && sparse_disabled != 0)) {
            error = "save_investment_sparse_invalid";
            return false;
        }
    }
    int32_t cooldown = 0, low_prune = 0;
    if (schema >= 69) {
        for (const int32_t expected : {_accuracy_preset, _approximation_runtime_mode,
                _accuracy_max_regret_q16, _accuracy_household_tail_share_q16,
                _accuracy_candidate_top_k, _accuracy_choice_temperature_q16,
                _accuracy_exact_probe_rate_q16, _accuracy_fallback_cooldown_epochs}) {
            int32_t saved = 0;
            if (!read_le(bytes, cursor, saved) || saved != expected) {
                error = "save_frontier_profile_mismatch";
                return false;
            }
        }
        if (!read_le(bytes, cursor, cooldown) || !read_le(bytes, cursor, low_prune) ||
                cooldown < 0 || cooldown > _accuracy_fallback_cooldown_epochs ||
                low_prune < 0 || low_prune > 1 || (cooldown && low_prune) ||
                (!_approximation_runtime_mode && (cooldown || low_prune))) {
            error = "save_frontier_continuation_invalid";
            return false;
        }
    }
    if (cursor != bytes.size()) {
        error = "save_header_payload_truncated";
        return false;
    }
