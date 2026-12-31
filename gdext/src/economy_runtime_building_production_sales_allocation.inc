        for (Offer &offer : offers) {
            if (offer.group < 0 ||
                offer.group >= static_cast<int32_t>(building_count()) ||
                offer.qty <= 0 || offer.output_index < 0) continue;
            const auto group = building_view(static_cast<size_t>(offer.group));
            if (offer.type_id < 0 ||
                offer.type_id >= static_cast<int32_t>(_building_types.size()))
                continue;
            const BuildingType &type = _building_types[offer.type_id];
            const int64_t owner_daily_cost = (group.filled_owner > 0 &&
                    group.owner_signature_id >= 0)
                ? living_cost_for_signature(
                    cell, group.owner_signature_id, _living_cost_base_plan_id,
                    _saturation_count)
                : 0;
            const int64_t owner_period_opportunity = saturating_mul(
                saturating_mul(owner_daily_cost,
                    std::max<int64_t>(0, group.filled_owner), _saturation_count),
                cell_days, _saturation_count);
            const int64_t economic_cost = saturating_add(
                std::max<int64_t>(0, group.last_operating_cost),
                owner_period_opportunity, _saturation_count);
            const int64_t allocated = allocated_output_operating_cost(
                type, offer.output_index,
                economic_cost,
                _saturation_count);
            offer.unit_cost = mul_div_sat(
                allocated, GOODS_SCALE, offer.qty, _saturation_count);
        }
        std::stable_sort(offers.begin(), offers.end(), [](const Offer &a, const Offer &b) {
            if (a.good != b.good) return a.good < b.good;
            if (a.unit_cost != b.unit_cost) return a.unit_cost < b.unit_cost;
            return a.group < b.group;
        });
        thread_local std::vector<int64_t> sellable_by_good;
        thread_local std::vector<int64_t> quota_by_good;
        thread_local std::vector<int64_t> purchase_value_by_good;
        thread_local std::vector<int64_t> budget_by_good;
        thread_local std::vector<int64_t> spent_by_good;
        thread_local std::vector<int64_t> weight_by_good;
        thread_local std::vector<int64_t> procurement_outlay_price_by_good;
        thread_local std::vector<int32_t> buy_factor_by_good;
        thread_local std::vector<int32_t> touched_goods;
        const size_t good_count = static_cast<size_t>(market_store().good_count.get());
        sellable_by_good.resize(good_count);
        quota_by_good.resize(good_count);
        purchase_value_by_good.resize(good_count);
        budget_by_good.resize(good_count);
        spent_by_good.resize(good_count);
        weight_by_good.resize(good_count);
        procurement_outlay_price_by_good.resize(good_count);
        buy_factor_by_good.resize(good_count);
        // Find the cheapest available survival food and clothing on this local
        // market so owners of high-value substitutes (e.g. expensive game_meat
        // or fur when cheap gathered_plants or cloth is stocked) gradually sell
        // their output and buy the cheaper substitute instead of hoarding their
        // entire calorie/clothing pool in-kind. Blend instantaneous stock with
        // offered_supply_ema and ramp substitution over a 25% price premium so
        // transient stockouts or small price crossings do not flip sales 0<->100%.
        int64_t cheapest_food_price = 0;
        int64_t cheapest_food_stock = 0;
        int64_t cheapest_clothing_price = 0;
        int64_t cheapest_clothing_stock = 0;
        for (int32_t g = 0; g < static_cast<int32_t>(good_count); ++g) {
            const int64_t idx = market_store().index(market, g);
            const int64_t stk = std::max<int64_t>(0, market_store().stock[idx]);
            const int32_t sig = market_signal_index(cell, g);
            const int64_t ema_supply = sig >= 0
                ? saturating_mul(
                    std::max<int64_t>(0, _market_signals.offered_supply_ema[sig]),
                    cell_days, _saturation_count)
                : 0;
            const int64_t avail_cover = saturating_add(
                stk, ema_supply / 2, _saturation_count);
            if (avail_cover <= 0) continue;
            const int64_t p = std::max<int64_t>(1, market_store().price[idx]);
            if (g < static_cast<int32_t>(_survival_food_good_mask.size()) &&
                _survival_food_good_mask[g] != 0) {
                if (cheapest_food_price == 0 || p < cheapest_food_price) {
                    cheapest_food_price = p;
                    cheapest_food_stock = avail_cover;
                } else if (p == cheapest_food_price) {
                    cheapest_food_stock = saturating_add(
                        cheapest_food_stock, avail_cover, _saturation_count);
                }
            }
            if (g < static_cast<int32_t>(_survival_clothing_good_mask.size()) &&
                _survival_clothing_good_mask[g] != 0) {
                if (cheapest_clothing_price == 0 || p < cheapest_clothing_price) {
                    cheapest_clothing_price = p;
                    cheapest_clothing_stock = avail_cover;
                } else if (p == cheapest_clothing_price) {
                    cheapest_clothing_stock = saturating_add(
                        cheapest_clothing_stock, avail_cover, _saturation_count);
                }
            }
        }
        int64_t remaining_cheap_food_cover = cheapest_food_stock;
        int64_t remaining_cheap_clothing_cover = cheapest_clothing_stock;
        auto smooth_market_cover = [&](int64_t emergency_need, int64_t offer_price,
                int64_t cheap_price, int64_t &remaining_cover) -> int64_t {
            if (emergency_need <= 0 || cheap_price <= 0 ||
                remaining_cover <= 0 || offer_price <= cheap_price) {
                return 0;
            }
            const int64_t premium_q16 = mul_div_sat(
                offer_price - cheap_price, Q16_ONE, cheap_price,
                _saturation_count);
            const int64_t substitute_share_q16 = std::clamp<int64_t>(
                mul_div_sat(premium_q16, Q16_ONE, Q16_ONE / 4,
                    _saturation_count),
                0, Q16_ONE);
            const int64_t max_cover = mul_div_sat(
                emergency_need, substitute_share_q16, Q16_ONE,
                _saturation_count);
            const int64_t cover = std::min<int64_t>(max_cover, remaining_cover);
            remaining_cover -= cover;
            return cover;
        };
        touched_goods.clear();
        int32_t last_touched = -1;
        for (Offer &offer : offers) {
            if (offer.owner_slot >= 0 &&
                offer.owner_slot < static_cast<int32_t>(retention_slot_stamp.size()) &&
                retention_slot_stamp[offer.owner_slot] == retention_generation) {
                const size_t owner = static_cast<size_t>(
                    retention_owner_by_slot[offer.owner_slot]);
                const int64_t cohort_pop = std::max<int64_t>(
                    0, population_store().population[offer.owner_slot]);
                const int64_t group_owners = (offer.group >= 0 &&
                    offer.group < static_cast<int32_t>(building_count()))
                    ? std::min<int64_t>(
                        cohort_pop,
                        std::max<int64_t>(
                            0, building_view(static_cast<size_t>(offer.group)).filled_owner))
                    : 0;
                const auto group_share_cap = [&](int64_t cohort_target) -> int64_t {
                    if (cohort_target <= 0 || cohort_pop <= 0 || group_owners <= 0) {
                        return 0;
                    }
                    return mul_div_sat(
                        cohort_target, group_owners, cohort_pop, _saturation_count);
                };
                const int64_t offer_sale_price = mul_div_sat(
                    std::max<int64_t>(0, market_store().price[
                        market_store().index(market, offer.good)]),
                    std::max<int32_t>(1, _good_merchant_buy_factor_q16[offer.good]),
                    Q16_ONE, _saturation_count);
                const int32_t lane = retention_lane(owner, offer.good);
                const int64_t plan_remaining = lane >= 0
                    ? std::max<int64_t>(0, retention_targets[lane] - retention_used[lane])
                    : 0;
                if (_survival_food_good_mask[offer.good] != 0) {
                    const int64_t cohort_remaining = std::max<int64_t>(
                        0, retention_food_targets[owner] - retention_food_used[owner]);
                    const int64_t group_cap = group_share_cap(retention_food_targets[owner]);
                    int64_t emergency_need = std::min<int64_t>(cohort_remaining, group_cap);
                    emergency_need -= smooth_market_cover(
                        emergency_need, offer_sale_price, cheapest_food_price,
                        remaining_cheap_food_cover);
                    const int64_t target_retain = std::min<int64_t>(
                        group_cap,
                        std::max<int64_t>(
                            emergency_need, std::min<int64_t>(plan_remaining, cohort_remaining)));
                    offer.retained = std::min<int64_t>(offer.qty, target_retain);
                    retention_food_used[owner] = saturating_add(
                        retention_food_used[owner], offer.retained, _saturation_count);
                    if (lane >= 0) {
                        retention_used[lane] = saturating_add(
                            retention_used[lane], offer.retained, _saturation_count);
                    }
                } else if (_survival_clothing_good_mask[offer.good] != 0) {
                    const int64_t cohort_remaining = std::max<int64_t>(
                        0, retention_clothing_targets[owner] -
                            retention_clothing_used[owner]);
                    const int64_t group_cap = group_share_cap(retention_clothing_targets[owner]);
                    int64_t emergency_need = std::min<int64_t>(cohort_remaining, group_cap);
                    emergency_need -= smooth_market_cover(
                        emergency_need, offer_sale_price, cheapest_clothing_price,
                        remaining_cheap_clothing_cover);
                    const int64_t target_retain = std::min<int64_t>(
                        group_cap,
                        std::max<int64_t>(
                            emergency_need, std::min<int64_t>(plan_remaining, cohort_remaining)));
                    offer.retained = std::min<int64_t>(offer.qty, target_retain);
                    retention_clothing_used[owner] = saturating_add(
                        retention_clothing_used[owner], offer.retained,
                        _saturation_count);
                    if (lane >= 0) {
                        retention_used[lane] = saturating_add(
                            retention_used[lane], offer.retained, _saturation_count);
                    }
                } else {
                    // All other goods use the same owner consumption plan that
                    // was compiled above.  Do not silently bypass it merely
                    // because the output is not classified as food or clothing.
                    if (lane >= 0) {
                        const int64_t group_cap = group_share_cap(retention_targets[lane]);
                        offer.retained = std::min<int64_t>(
                            offer.qty, std::min<int64_t>(plan_remaining, group_cap));
                        retention_used[lane] = saturating_add(
                            retention_used[lane], offer.retained, _saturation_count);
                    }
                }
            }
            offer.sellable = offer.qty - offer.retained;
            const int32_t producer_signal = market_signal_index(cell, offer.good);
            if (producer_signal >= 0 && producer_signal < static_cast<int32_t>(
                    _epoch_producer_sellable_current.size())) {
                _epoch_producer_sellable_current[producer_signal] = saturating_add(
                    _epoch_producer_sellable_current[producer_signal],
                    offer.sellable, _saturation_count);
            }
            if (offer.retained > 0) {
                _owner_retained_outputs.push_back(
                    {offer.owner_slot, offer.good, offer.group, offer.retained});
            }
            if (offer.sellable > 0) {
                sellable_by_good[offer.good] = saturating_add(
                    sellable_by_good[offer.good], offer.sellable, _saturation_count);
                if (offer.good != last_touched) {
                    // Offers are sorted by good. Reset only the sparse goods
                    // touched by this cell instead of clearing every catalog good.
                    sellable_by_good[offer.good] = offer.sellable;
                    quota_by_good[offer.good] = 0;
                    purchase_value_by_good[offer.good] = 0;
                    budget_by_good[offer.good] = 0;
                    spent_by_good[offer.good] = 0;
                    weight_by_good[offer.good] = 0;
                    procurement_outlay_price_by_good[offer.good] = 0;
                    buy_factor_by_good[offer.good] = 0;
                    touched_goods.push_back(offer.good);
                    last_touched = offer.good;
                }
            }
        }
        int64_t total_purchase_value = 0;
        for (int32_t good : touched_goods) {
            const int64_t monetary_issue_value = _good_monetary_issue_values[good];
            const int32_t signal = market_signal_index(cell, good);
            const int64_t realized = signal >= 0
                ? _market_signals.realized_withdrawal_ema[signal] : 0;
            const int32_t flow = trade_flow_index(cell, good, false);
            const int64_t exports = flow >= 0 ? _trade_flows.export_ema[flow] : 0;
            const int64_t cold_start_supply = sellable_by_good[good] /
                cell_days;
            int64_t target = merchant_inventory_target(
                market, good, signal, realized, exports, cold_start_supply,
                _saturation_count);
            if (monetary_issue_value > 0 && market < static_cast<int32_t>(
                    _epoch_bullion_export_target.size())) {
                target = std::max(target, _epoch_bullion_export_target[market]);
            }
            if (_good_storage_modes[good] == 1) {
                // Cycle-flow goods cannot persist as inventory. Let the producer
                // attempt a low-price same-cycle clearing/support pass before the
                // remaining transient stock is discarded at the cell boundary.
                quota_by_good[good] = std::max<int64_t>(0, sellable_by_good[good]);
            } else {
                quota_by_good[good] = merchant_procurement_quota(
                    market, good, signal, sellable_by_good[good], target,
                    market_store().stock[market_store().index(market, good)], realized,
                    exports, _saturation_count);
            }
            buy_factor_by_good[good] = effective_merchant_buy_factor_q16(
                market, good, target,
                market_store().stock[market_store().index(market, good)], _saturation_count);
            const int64_t buy_price = std::max<int64_t>(1, mul_div_sat(
                market_store().price[market_store().index(market, good)],
                buy_factor_by_good[good], Q16_ONE, _saturation_count));
            // The discounted producer bid must match the mint option.
            if (monetary_issue_value > 0 && (buy_factor_by_good[good] <= 0 ||
                    buy_price < monetary_issue_value)) {
                quota_by_good[good] = 0;
            }
            const TransactionQuote procurement_quote = quote_transaction(
                cell, good, buy_price, false, false, _saturation_count, -1);
            const int64_t outlay_price = std::max<int64_t>(
                1, procurement_quote.buyer_outlay);
            procurement_outlay_price_by_good[good] = outlay_price;
            const int64_t base_weight = goods_cost(quota_by_good[good], outlay_price, _saturation_count);
            purchase_value_by_good[good] = base_weight;
            total_purchase_value = saturating_add(
                total_purchase_value, base_weight, _saturation_count);
            const bool survival_good = _survival_food_good_mask[good] != 0 ||
                _survival_clothing_good_mask[good] != 0;
            const int64_t protected_reserve = merchant_protected_reserve(signal);
            const bool input_gap = signal >= 0 &&
                protected_reserve >
                    market_store().stock[market_store().index(market, good)];
            if (survival_good) {
                _merchant_survival_procurement_required = saturating_add(
                    _merchant_survival_procurement_required, base_weight,
                    _saturation_count);
            } else if (input_gap) {
                _merchant_input_procurement_required = saturating_add(
                    _merchant_input_procurement_required, base_weight,
                    _saturation_count);
            }
            int64_t priority_q16 = Q16_ONE;
            if (_survival_food_good_mask[good] != 0 ||
                _survival_clothing_good_mask[good] != 0) {
                priority_q16 = saturating_add(
                    priority_q16, 2 * Q16_ONE, _saturation_count);
            }
            const int64_t market_index = market_store().index(market, good);
            priority_q16 = saturating_add(priority_q16, mul_div_sat(
                std::clamp<int64_t>(market_store().last_shortage_q16[market_index],
                                    0, Q16_ONE),
                2 * Q16_ONE, Q16_ONE, _saturation_count),
                _saturation_count);
            if (signal >= 0) {
                const int64_t reserve = merchant_protected_reserve(signal);
                const int64_t stock = std::max<int64_t>(
                    0, market_store().stock[market_index]);
                if (reserve > stock) {
                    priority_q16 = saturating_add(priority_q16, mul_div_sat(
                        reserve - stock, 2 * Q16_ONE,
                        std::max<int64_t>(1, reserve), _saturation_count),
                        _saturation_count);
                }
            }
            weight_by_good[good] = mul_div_sat(
                base_weight, priority_q16, Q16_ONE, _saturation_count);
        }
        const int64_t allocated_budget = std::min(
            merchant_procurement_remaining, total_purchase_value);
        _merchant_procurement_opportunity = saturating_add(
            _merchant_procurement_opportunity, total_purchase_value, _saturation_count);
        _merchant_procurement_allocated = saturating_add(
            _merchant_procurement_allocated, allocated_budget, _saturation_count);
        int64_t remaining_budget = allocated_budget;
        auto procurement_tier = [&](int32_t good) {
            if (_survival_food_good_mask[good] != 0 ||
                _survival_clothing_good_mask[good] != 0) return 0;
            const int32_t signal = market_signal_index(cell, good);
            if (signal >= 0 &&
                merchant_protected_reserve(signal) >
                    market_store().stock[market_store().index(market, good)]) return 1;
            return 2;
        };
        auto allocate_tier = [&](int tier) {
            if (remaining_budget <= 0) return;
            int64_t tier_cap = 0;
            int64_t tier_weight = 0;
            for (int32_t good : touched_goods) {
                if (procurement_tier(good) != tier) continue;
                tier_cap = saturating_add(
                    tier_cap, purchase_value_by_good[good], _saturation_count);
                tier_weight = saturating_add(
                    tier_weight, weight_by_good[good], _saturation_count);
            }
            int64_t tier_budget = std::min(remaining_budget, tier_cap);
            const int64_t committed = tier_budget;
            while (tier_budget > 0 && tier_weight > 0) {
                bool capped_any = false;
                for (int32_t good : touched_goods) {
                    if (procurement_tier(good) != tier) continue;
                    const int64_t weight = weight_by_good[good];
                    const int64_t cap = purchase_value_by_good[good];
                    if (weight <= 0 || cap <= 0) continue;
                    const int64_t share = mul_div_sat(
                        tier_budget, weight, tier_weight, _saturation_count);
                    if (share < cap) continue;
                    budget_by_good[good] = cap;
                    tier_budget = std::max<int64_t>(0, tier_budget - cap);
                    tier_weight = std::max<int64_t>(0, tier_weight - weight);
                    weight_by_good[good] = 0;
                    capped_any = true;
                }
                if (!capped_any) break;
            }
            int64_t weight_prefix = 0;
            int64_t distributed = 0;
            for (int32_t good : touched_goods) {
                if (procurement_tier(good) != tier) continue;
                const int64_t weight = weight_by_good[good];
                if (weight <= 0 || tier_weight <= 0) continue;
                weight_prefix = saturating_add(
                    weight_prefix, weight, _saturation_count);
                const int64_t next = mul_div_sat(
                    tier_budget, weight_prefix, tier_weight, _saturation_count);
                budget_by_good[good] = std::min<int64_t>(
                    purchase_value_by_good[good], std::max<int64_t>(
                        0, next - distributed));
                distributed = next;
            }
            int64_t assigned = 0;
            for (int32_t good : touched_goods) {
                if (procurement_tier(good) == tier) assigned = saturating_add(
                    assigned, budget_by_good[good], _saturation_count);
            }
            int64_t rounding = std::max<int64_t>(0, committed - assigned);
            for (int32_t good : touched_goods) {
                if (rounding <= 0) break;
                if (procurement_tier(good) != tier) continue;
                const int64_t headroom = std::max<int64_t>(
                    0, purchase_value_by_good[good] - budget_by_good[good]);
                const int64_t extra = std::min(headroom, rounding);
                budget_by_good[good] += extra;
                rounding -= extra;
            }
            remaining_budget = std::max<int64_t>(
                0, remaining_budget - committed);
            if (tier == 0) {
                _merchant_survival_procurement_allocated = saturating_add(
                    _merchant_survival_procurement_allocated, committed,
                    _saturation_count);
            } else if (tier == 1) {
                _merchant_input_procurement_allocated = saturating_add(
                    _merchant_input_procurement_allocated, committed,
                    _saturation_count);
            }
        };
        allocate_tier(0);
        allocate_tier(1);
        allocate_tier(2);
