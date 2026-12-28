    if (error.empty() && !batch.rejected_admin_commands.empty() &&
        batch.cursor >= batch.commands.size()) {
        std::sort(
            batch.rejected_admin_commands.begin(),
            batch.rejected_admin_commands.end(),
            [](const RejectedAdminCommand &lhs,
               const RejectedAdminCommand &rhs) {
                return lhs.command_index < rhs.command_index;
            });
        std::vector<uint8_t> rejected(batch.commands.size(), 0u);
        for (const RejectedAdminCommand &entry :
             batch.rejected_admin_commands) {
            if (entry.command_index < rejected.size())
                rejected[entry.command_index] = 1u;
        }
        if (batch.rejected_admin_commands.size() >= batch.commands.size()) {
            error = batch.rejected_admin_commands.front().reason;
            batch.rejected_admin_commands.clear();
        } else {
            // Worker rejects these idempotent NOOP commands individually while
            // committing the rest of the batch. Publish their rejected terminals
            // in original command order, then compact the accepted commands while
            // preserving their relative order for the committed receipts.
            for (const RejectedAdminCommand &entry :
                 batch.rejected_admin_commands) {
                push_typed_receipt(
                    entry.command,
                    CountryCommandReceiptCode::REJECTED_AT_EXECUTION,
                    entry.reason);
                if (entry.command.effect_request_id == 0) continue;
                CountryEffectCommandResult &result =
                    _effect_command_results[entry.command.effect_request_id];
                result.complete = 1;
                result.ok = 0;
                result.reason = entry.reason;
            }
            size_t write = 0;
            for (size_t read = 0; read < batch.commands.size(); ++read) {
                if (rejected[read] != 0u) continue;
                if (write != read)
                    batch.commands[write] = std::move(batch.commands[read]);
                ++write;
            }
            batch.commands.resize(write);
            batch.cursor = write;
            cursor_limit = write;
            batch.rejected_admin_commands.clear();
        }
    }
