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
                        intent_source_key, supply.remaining).first;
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
                int32_t intent_price = 0;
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
                    const int64_t total_work = mul_div_sat(mid, unit_work, GOODS_SCALE, sat);
                    if (total_work <= 0 || total_work > intent_combined_cap) {
                        intent_high = mid - 1;
                        continue;
                    }
                    const auto quote = invoice_for_quantity(mid);
                    const bool cash_ok = quote.importer_outlay >= 0 &&
                        quote.importer_outlay <= intent_cash_it->second;
                    if (cash_ok) {
                        intent_quantity = mid;
                        intent_price = quote.source_price;
                        split_market_work(total_work, intent_src_cap,
                            intent_dst_cap, intent_source_work,
                            intent_destination_work);
                        intent_low = mid + 1;
                    } else {
                        intent_high = mid - 1;
                    }
                }
                const TradeQuote intent_quote = intent_quantity > 0
                    ? final_quote(intent_quantity, intent_price) : TradeQuote{};
                if (intent_quantity > 0 && !quote_is_viable(intent_quote))
                    intent_quantity = 0;
                const int64_t import_request = intent_quantity > 0
                    ? -std::min<int64_t>(0, intent_quote.import_transfer) : 0;
                const int64_t export_request = intent_quantity > 0
                    ? -std::min<int64_t>(0, intent_quote.export_transfer) : 0;
