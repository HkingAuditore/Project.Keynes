    // A cancelled transfer may coexist with the next live market request.
    // Restoring a truncated row must leave both previous owners untouched.
    {
        using Line = EconomyExpeditionPurchase;
        Line buy;
        buy.active = buy.host_peer = true;
        buy.phase = 1;
        buy.expedition = 2;
        buy.source_cell = 3;
        buy.market = 2;
        buy.good = 39;
        buy.quantity = 4;
        buy.cash = 47;
        buy.pending_request_id = 17;
        buy.started_day = 3058;
        buy.merchant_population = 9;
        buy.living_merchants = {3, 8};
        buy.merchant_weights = {7, 2};
        Line transfer = buy;
        transfer.expedition = -1;
        transfer.phase = 5;
        transfer.market_applied = transfer.cash_booked = true;
        transfer.transaction_id = 13;
        transfer.session_epoch = 2;
        transfer.pending_request_id = 15;
        transfer.merchant_cursor = 2;
        transfer.merchant_population_prefix = 9;
        transfer.merchant_distributed = 47;
        auto wire = [](const Line &live, const Line &cancelled) {
            std::vector<uint8_t> data;
            expedition_codec::emit_all(live, std::vector<Line>{cancelled},
                [&](auto value) { binary_codec::append_le(data, value); });
            return data;
        };
        Line restored;
        std::vector<Line> cancelled;
        auto decode = [&](const std::vector<uint8_t> &data) {
            size_t cursor = 0;
            return expedition_codec::read_all(data, cursor, restored, cancelled) && cursor == data.size();
        };
        const auto bytes = wire(buy, transfer);
        auto intact = [&] {
            return cancelled.size() == 1 && wire(restored, cancelled.front()) == bytes;
        };
        if (!decode(bytes) || !intact()) {
            error = "expedition_purchase_roundtrip_failed";
            return false;
        }
        auto owner = std::make_unique<NativeEconomyRuntime>();
        owner->_family_expedition_procurement_orphans = cancelled;
        RuntimeEconomyAssetRequest leg;
        leg.request_id = transfer.pending_request_id;
        leg.origin_domain = static_cast<uint32_t>(RuntimeDomainId::ECONOMY);
        leg.operation = RuntimeEconomyAssetOperation::TREASURY_SPEND;
        leg.target_slot = -1;
        leg.good_count = 1;
        leg.good_id = leg.good_ids[0] = transfer.good;
        leg.good_quantities[0] = leg.requested_quantity = leg.requested_goods_total = transfer.quantity;
        if (!EconomyAuthorityTransfer::expedition_requests_match(*owner, {&leg}) ||
            EconomyAuthorityTransfer::expedition_requests_match(*owner, {})) {
            error = "expedition_purchase_owner_missing";
            return false;
        }
        leg.requested_cash = 47;
        if (EconomyAuthorityTransfer::expedition_requests_match(*owner, {&leg})) {
            error = "expedition_purchase_owner_cash_mismatch_accepted";
            return false;
        }
        for (size_t n = 0; n < bytes.size(); ++n) {
            if (decode(std::vector<uint8_t>(bytes.begin(), bytes.begin() + n)) || !intact()) {
                error = "expedition_purchase_truncation_accepted";
                return false;
            }
        }
        for (int fault = 0; fault < 8; ++fault) {
            auto invalid = transfer;
            switch (fault) {
                case 0: invalid.phase = 4; break;
                case 1: invalid.merchant_cursor = 1; break;
                case 2: invalid.merchant_population_prefix = 8; break;
                case 3: invalid.living_merchants[1] = 3; break;
                case 4: invalid.merchant_weights[1] = INT64_MAX; break;
                case 5: invalid.cash_booked = false; break;
                case 6: invalid.pending_request_id = buy.pending_request_id; break;
                case 7: invalid.merchant_distributed = 46; break;
            }
            if (decode(wire(buy, invalid)) || !intact()) {
                error = "expedition_purchase_invalid_state_accepted";
                return false;
            }
        }
    }