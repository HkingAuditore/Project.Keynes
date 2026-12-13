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
        bad[bad.size() - 65] = 0xff; // negative paid amount
        std::string refused;
        if (cold.restore_command_continuation(bad, refused) || cold.encode_command_continuation() != bytes ||
            !cold.queue_command(pay, error) || !cold.poll_receipt(result) || result.payroll_paid != 37 ||
            cold.pending_command_count() != 0 || executor.calls != 1) {
            error = "economy_payroll_continuation_invalid"; return false;
        }
    }
