    // The actual payroll must survive polling, duplicate submissions and cold load.
    {
        class PayrollExecutor final : public EconomyPodCommandExecutor {
        public:
            int calls = 0;
            bool apply(const RuntimeEconomyPodCommand &c, std::string &, int64_t &paid) override {
                ++calls;
                paid = std::min<int64_t>(37, c.payload0);
                return true;
            }
        } executor;
        RuntimeEconomyPodAuthority payroll, cold;
        payroll.attach_command_executor(&executor);
        RuntimeEconomyPodCommand pay;
        pay.request_id = 301; pay.payload0 = 100;
        pay.target_cell = 0; pay.target_cohort = 1; pay.payload1 = 2;
        pay.opcode = NativeEconomyRuntime::COMMAND_MILITARY_GARRISON_PAY;
        if (!payroll.queue_command(pay, error) || payroll.commit_pending_commands() != 1) return false;
        RuntimeEconomyPodReceipt result;
        if (!payroll.poll_receipt(result) || result.payroll_paid != 37) return false;
        const auto bytes = payroll.encode_command_continuation();
        if (bytes.size() < 112 || !cold.restore_command_continuation(bytes, error)) return false;
        auto bad = bytes;
        bad[bad.size() - 4 - 65] = 0xff; // negative paid amount
        std::string refused;
        if (cold.restore_command_continuation(bad, refused) || cold.encode_command_continuation() != bytes ||
            !cold.queue_command(pay, error) || !cold.poll_receipt(result) || result.payroll_paid != 37 ||
            cold.pending_command_count() != 0 || executor.calls != 1) {
            error = "economy_payroll_continuation_invalid"; return false;
        }
        // A v4 checkpoint has the same rows but no finalized-range suffix.
        auto v4 = bytes;
        v4.resize(v4.size() - 4);
        v4[4] = 4;
        if (!cold.restore_command_continuation(v4, error)) return false;
        cold.finish_result_consumption({301});
        if (!cold.terminal_receipt(301) || cold.terminal_receipt(301)->payroll_paid != 37) {
            error = "economy_unbooked_payroll_lost"; return false;
        }
        cold.finish_result_consumption({});
        if (!cold.finalized(301) || cold.terminal_receipt(301) ||
                cold.queue_command(pay, refused) || refused != "economy_request_already_finalized") {
            error = "economy_final_payroll_replayed"; return false;
        }
        cold.attach_command_executor(&executor);
        for (uint64_t id : {303u, 300u, 302u}) {
            pay.request_id = id;
            if (cold.finalized(id) || !cold.queue_command(pay, error) ||
                    cold.commit_pending_commands() != 1) return false;
            cold.finish_result_consumption({});
            if (!cold.terminal_receipt(id) || !cold.poll_receipt(result)) return false;
            cold.finish_result_consumption({});
        }
        const auto compact = cold.encode_command_continuation();
        if (compact.size() != 40 || !payroll.restore_command_continuation(compact, error) ||
                payroll.encode_command_continuation() != compact || executor.calls != 4 ||
                payroll.finalized(299) || payroll.finalized(304)) return false;
        for (uint64_t id = 300; id <= 303; ++id) {
            pay.request_id = id;
            if (!payroll.finalized(id) || payroll.queue_command(pay, refused) ||
                    refused != "economy_request_already_finalized") return false;
        }
        // Canonical intervals cannot overlap, touch or go backwards.
        for (unsigned low : {40u, 47u, 48u}) {
            auto malformed = compact;
            malformed[20] = 2;
            malformed.insert(malformed.end(), compact.begin() + 24, compact.end());
            malformed[40] = static_cast<uint8_t>(low);
            malformed[48] = 55;
            if (payroll.restore_command_continuation(malformed, refused) ||
                    refused != "economy_finalized_range_invalid" ||
                    payroll.encode_command_continuation() != compact) {
                error = "economy_noncanonical_range_accepted"; return false;
            }
        }
        for (int offset : {20, 24, 32}) {
            auto malformed = compact;
            malformed[offset] = offset == 32 ? 0 : 255;
            if (payroll.restore_command_continuation(malformed, refused) ||
                    payroll.encode_command_continuation() != compact) {
                error = "economy_invalid_range_accepted"; return false;
            }
        }
        pay.request_id = 304;
        if (!payroll.queue_command(pay, error)) return false;
        const auto queued = payroll.encode_command_continuation();
        auto overlap = queued;
        overlap[overlap.size() - 8] = 48; // extend 300..303 through the pending 304
        if (payroll.restore_command_continuation(overlap, refused) ||
                refused != "economy_command_continuation_identity_invalid" ||
                payroll.encode_command_continuation() != queued) {
            error = "economy_retired_pending_overlap"; return false;
        }
    }
