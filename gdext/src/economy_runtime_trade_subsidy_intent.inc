                // An intent is a bounded next-batch request only. It must not
                // change stock, merchant cash, actual tariff events, or the
                // current fiscal base. Its resource arbitration is shadow-only
                // and follows the same stable candidate order as real dispatch.
                const uint64_t intent_source_key = (static_cast<uint64_t>(
                    static_cast<uint32_t>(source_market)) << 32) |
                    static_cast<uint32_t>(candidate.good);
                const uint64_t intent_destination_key = (static_cast<uint64_t>(
                    static_cast<uint32_t>(destination_market)) << 32) |
                    static_cast<uint32_t>(candidate.good);
                auto intent_source_it = intent_source_remaining.find(intent_source_key);
                if (intent_source_it == intent_source_remaining.end())
                    intent_source_it = intent_source_remaining.emplace(
                        intent_source_key, source_it->second).first;
                auto intent_destination_it = intent_destination_remaining.find(
                    intent_destination_key);
                if (intent_destination_it == intent_destination_remaining.end())
                    intent_destination_it = intent_destination_remaining.emplace(
                        intent_destination_key, destination_it->second).first;
                auto intent_cash_it = intent_destination_cash_remaining.find(
                    destination_market);
                if (intent_cash_it == intent_destination_cash_remaining.end())
                    intent_cash_it = intent_destination_cash_remaining.emplace(
                        destination_market, available_cash).first;
                int64_t intent_quantity = 0;
                TradeQuote intent_quote;
                int64_t intent_source_work = 0;
                int64_t intent_destination_work = 0;
                int64_t intent_low = 1;
                int64_t intent_high = std::min(clipped.quantity,
                    std::min(intent_source_it->second,
                        intent_destination_it->second));
                const int64_t intent_src_cap =
                    intent_market_capacity[static_cast<size_t>(source_market)];
                const int64_t intent_dst_cap =
                    intent_market_capacity[static_cast<size_t>(destination_market)];
                const int64_t intent_combined_cap =
                    saturating_add(intent_src_cap, intent_dst_cap, sat);
                if (intent_combined_cap <= 0) intent_high = 0;
                while (intent_low <= intent_high) {
                    const int64_t mid = intent_low +
                        (intent_high - intent_low) / 2;
                    TradeQuote quote;
                    int64_t total_work = 0;
                    quote_for_quantity(mid, quote, total_work);
                    const bool capacity_ok =
                        total_work > 0 && total_work <= intent_combined_cap;
                    const bool cash_ok = quote.importer_outlay >= 0 &&
                        quote.importer_outlay <= intent_cash_it->second;
                    if (capacity_ok && cash_ok) {
                        intent_quantity = mid;
                        intent_quote = quote;
                        split_market_work(total_work, intent_src_cap,
                            intent_dst_cap, intent_source_work,
                            intent_destination_work);
                        intent_low = mid + 1;
                    } else {
                        intent_high = mid - 1;
                    }
                }
                if (intent_quantity > 0 && !quote_is_viable(intent_quote))
                    intent_quantity = 0;
                const int64_t import_request = intent_quantity > 0
                    ? -std::min<int64_t>(0, intent_quote.import_transfer) : 0;
                const int64_t export_request = intent_quantity > 0
                    ? -std::min<int64_t>(0, intent_quote.export_transfer) : 0;
