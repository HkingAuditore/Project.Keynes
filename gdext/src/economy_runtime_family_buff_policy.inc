void NativeEconomyRuntime::rebuild_family_policy_scalars() {
    ensure_family_policy_factors();
    const size_t cells = static_cast<size_t>(std::max(0, _cell_count.get()));
    const size_t sector_span = cells * 5U;
    auto reset_stamped = [&](std::vector<int32_t> &lane, int32_t fill,
                             size_t expected) {
        if (lane.size() != expected) {
            lane.assign(expected, fill);
            return;
        }
        for (int32_t cell : _family_policy_stamped_cells) {
            if (cell < 0 || static_cast<size_t>(cell) >= cells) continue;
            if (expected == cells) {
                lane[static_cast<size_t>(cell)] = fill;
            } else {
                for (int32_t sector = 0; sector < 5; ++sector)
                    lane[static_cast<size_t>(cell) * 5U + sector] = fill;
            }
        }
    };
    reset_stamped(_epoch_cell_rain_event_threshold_q16, kDefaultRainThresholdQ16, cells);
    reset_stamped(_epoch_cell_cold_capacity_factor_q16, Q16_ONE, cells);
    reset_stamped(_epoch_cell_sector_output_factor_q16, Q16_ONE, sector_span);
    _family_policy_stamped_cells.clear();
    for (size_t family = 0; family < families_store().active.size(); ++family) {
        if (families_store().active[family] == 0) continue;
        _family_investment_factor_q16[family] = Q16_ONE;
        _family_birth_factor_q16[family] = Q16_ONE;
        _family_purchase_factor_q16[family] = Q16_ONE;
        if (family < _family_colonization_population_reward.size())
            _family_colonization_population_reward[family] = 0;
    }
    if (_family_knowledge_class_index < 0) {
        for (size_t i = 0; i < _carrying_class_ids.size(); ++i) {
            if (_carrying_class_ids[i] == "technology") {
                _family_knowledge_class_index = static_cast<int32_t>(i);
                break;
            }
        }
    }
    auto stamp_cell = [&](int32_t cell) {
        if (cell < 0 || cell >= _cell_count.get()) return;
        _family_policy_stamped_cells.push_back(cell);
    };
    auto mix_family_factor = [](int32_t &slot, int32_t magnitude) {
        const int64_t mixed = static_cast<int64_t>(slot) *
            std::max(1, magnitude) / NativeEconomyRuntime::Q16_ONE;
        slot = clamp_factor_q16(mixed);
    };
    std::array<int64_t, FAMILY_METRIC_COUNT> metrics{};
    std::set<std::pair<uint64_t, std::string>> seen_branch_effects;
    std::set<std::pair<int32_t, int32_t>> seen_family_district_kin;
    std::set<std::pair<int32_t, int32_t>> seen_family_district_rivalry;
    std::set<std::pair<int32_t, int32_t>> seen_family_district_heating;
    std::set<std::pair<int32_t, int32_t>> seen_family_district_monoculture;
    for (const FamilyEffectBinding &binding : _family_effect_bindings) {
        if (!seen_branch_effects.insert(
                {binding.branch_handle, binding.definition_key}).second)
            continue;
        int32_t branch = -1;
        int32_t family = -1;
        if (!family_influences().valid_handle(binding.branch_handle, branch) ||
            !families_store().valid_handle(family_influences().family_handle[branch], family))
            continue;
        const int32_t cell = family_influences().cell[branch];
        const int32_t prestige = std::clamp<int32_t>(
            family_influences().prestige_level[branch], 0, 5);
        const int32_t magnitude = clamp_factor_q16(binding.strength_q16);
        // Direct policies consume only the masked signals they gate on.
        MetricMask mask;
        if (binding.definition_key == kEffectWorkRelief)
            mask.set(FAMILY_METRIC_CELL_UNEMPLOYMENT_Q16);
        else if (binding.definition_key == kEffectRemoteKin)
            mask.set(FAMILY_METRIC_FAMILY_REMOTE_BRANCH_COUNT);
        else if (binding.definition_key == kEffectWealthyFew)
            mask.set(FAMILY_METRIC_FAMILY_CASH_PER_CAPITA_VS_CELL_Q16);
        else if (binding.definition_key == kEffectOneIndustry) {
            mask.set(FAMILY_METRIC_CELL_DOMINANT_SECTOR_ID);
            mask.set(FAMILY_METRIC_CELL_DOMINANT_SECTOR_SHARE_Q16);
        } else if (binding.definition_key == "family.effect.siphon_metropolis") {
            mask.set(FAMILY_METRIC_CELL_POP_VS_NEIGHBOR_AVG_Q16);
        } else if (binding.definition_key == "family.effect.furnace_devours_woods") {
            mask.set(FAMILY_METRIC_CELL_HAS_EXTRACTIVE_OR_MANUFACTURING_BUILDING);
        } else if (binding.definition_key == "family.effect.famine_broker") {
            mask.set(FAMILY_METRIC_CELL_ESSENTIALS_SHORTAGE_Q16);
            mask.set(FAMILY_METRIC_CELL_NEIGHBOR_SHORTAGE_CELL_COUNT);
        } else if (binding.definition_key == "family.effect.district_kin_network") {
            mask.set(FAMILY_METRIC_FAMILY_SAME_DISTRICT_BRANCH_COUNT);
        } else if (binding.definition_key == "family.effect.tribute_metropolis") {
            mask.set(FAMILY_METRIC_BRANCH_IS_DISTRICT_ANCHOR);
            mask.set(FAMILY_METRIC_DISTRICT_CELL_COUNT);
        } else if (binding.definition_key == "family.effect.oligarch_rivalry") {
            mask.set(FAMILY_METRIC_DISTRICT_FAMILY_BRANCH_COUNT);
        } else if (binding.definition_key == "family.effect.tax_farmer_magnate") {
            mask.set(FAMILY_METRIC_CELL_NET_TAX_BURDEN_Q16);
        } else if (binding.definition_key == "family.effect.district_heating") {
            mask.set(FAMILY_METRIC_CELL_TEMPERATURE_Q16);
        } else if (binding.definition_key == "family.effect.district_monoculture") {
            mask.set(FAMILY_METRIC_DISTRICT_DOMINANT_SECTOR_ID);
            mask.set(FAMILY_METRIC_DISTRICT_DOMINANT_SECTOR_SHARE_Q16);
        }
        fill_family_behavior_metrics(family, branch, cell, metrics.data(),
            FAMILY_METRIC_COUNT, mask);
        if (binding.definition_key == kEffectWorkRelief) {
            if (metrics[FAMILY_METRIC_CELL_UNEMPLOYMENT_Q16] >= Q16_ONE * 15 / 100) {
                const int32_t factor = magnitude <= Q16_ONE
                    ? clamp_factor_q16(static_cast<int64_t>(Q16_ONE) + magnitude)
                    : magnitude;
                mix_family_factor(_family_investment_factor_q16[
                    static_cast<size_t>(family)], factor);
            }
        } else if (binding.definition_key == kEffectRemoteKin) {
            static constexpr int64_t kRemoteMinBranches[6] = {
                5, 5, 4, 4, 3, 2
            };
            const int64_t remote_branches =
                (metrics[FAMILY_METRIC_FAMILY_REMOTE_BRANCH_COUNT] + Q16_ONE / 2) /
                Q16_ONE;
            if (remote_branches >= kRemoteMinBranches[prestige] ||
                (magnitude > Q16_ONE && remote_branches > 0)) {
                const int32_t factor = magnitude <= Q16_ONE
                    ? clamp_factor_q16(static_cast<int64_t>(Q16_ONE) + magnitude)
                    : magnitude;
                mix_family_factor(_family_investment_factor_q16[
                    static_cast<size_t>(family)], factor);
            }
        } else if (binding.definition_key == kEffectWealthyFew) {
            if (metrics[FAMILY_METRIC_FAMILY_CASH_PER_CAPITA_VS_CELL_Q16] > 2 * Q16_ONE ||
                (magnitude > Q16_ONE &&
                 metrics[FAMILY_METRIC_FAMILY_CASH_PER_CAPITA_VS_CELL_Q16] > Q16_ONE)) {
                static constexpr int32_t kWealthyInvestFactorQ16[6] = {
                    75366, 75366, 83886, 93061, 103547, 114688
                };
                static constexpr int32_t kWealthyBirthFactorQ16[6] = {
                    63570, 63570, 62259, 60948, 59638, 57672
                };
                const int32_t invest_factor = magnitude <= Q16_ONE
                    ? clamp_factor_q16(static_cast<int64_t>(Q16_ONE) + magnitude)
                    : kWealthyInvestFactorQ16[prestige];
                mix_family_factor(_family_investment_factor_q16[
                    static_cast<size_t>(family)], invest_factor);
                mix_family_factor(_family_birth_factor_q16[
                    static_cast<size_t>(family)], kWealthyBirthFactorQ16[prestige]);
            }
        } else if (binding.definition_key == kEffectBranching) {
            const int32_t factor = magnitude <= Q16_ONE
                ? clamp_factor_q16(static_cast<int64_t>(Q16_ONE) + magnitude)
                : magnitude;
            mix_family_factor(_family_birth_factor_q16[
                static_cast<size_t>(family)], factor);
        } else if (binding.definition_key == kEffectMarketBully) {
            static constexpr int32_t kBullyPayFactorQ16[6] = {
                58982, 58982, 52429, 45875, 39322, 32768
            };
            static constexpr int32_t kBullyInvestFactorQ16[6] = {
                91750, 91750, 101581, 111411, 121242, 131072
            };
            mix_family_factor(_family_purchase_factor_q16[
                static_cast<size_t>(family)], kBullyPayFactorQ16[prestige]);
            const int32_t invest_factor = magnitude <= Q16_ONE
                ? clamp_factor_q16(static_cast<int64_t>(Q16_ONE) + magnitude)
                : kBullyInvestFactorQ16[prestige];
            mix_family_factor(_family_investment_factor_q16[
                static_cast<size_t>(family)], invest_factor);
        } else if (binding.definition_key == kEffectExpansionism) {
            static constexpr int32_t kExpansionReward[6] = {
                5, 5, 10, 15, 20, 25
            };
            const int32_t amount = magnitude <= 256
                ? std::max(1, magnitude)
                : kExpansionReward[prestige];
            if (family < static_cast<int32_t>(
                    _family_colonization_population_reward.size()))
                _family_colonization_population_reward[
                    static_cast<size_t>(family)] = std::max(
                    _family_colonization_population_reward[
                        static_cast<size_t>(family)], amount);
        } else if (binding.definition_key == kEffectRainPrayer && cell >= 0 &&
                   static_cast<size_t>(cell) <
                       _epoch_cell_rain_event_threshold_q16.size()) {
            const int32_t lowered = magnitude <= Q16_ONE
                ? std::max<int32_t>(1, static_cast<int32_t>(
                    static_cast<int64_t>(kDefaultRainThresholdQ16) *
                    std::max<int64_t>(0, Q16_ONE - magnitude) / Q16_ONE))
                : std::max<int32_t>(1, static_cast<int32_t>(
                    static_cast<int64_t>(kDefaultRainThresholdQ16) *
                    Q16_ONE / std::max<int32_t>(1, magnitude)));
            _epoch_cell_rain_event_threshold_q16[static_cast<size_t>(cell)] =
                std::min(_epoch_cell_rain_event_threshold_q16[
                    static_cast<size_t>(cell)], lowered);
            stamp_cell(cell);
        } else if (binding.definition_key == kEffectColdResist && cell >= 0 &&
                   static_cast<size_t>(cell) <
                       _epoch_cell_cold_capacity_factor_q16.size()) {
            const int32_t factor = magnitude <= Q16_ONE
                ? clamp_factor_q16(static_cast<int64_t>(Q16_ONE) + magnitude)
                : magnitude;
            mix_family_factor(_epoch_cell_cold_capacity_factor_q16[
                static_cast<size_t>(cell)], factor);
            stamp_cell(cell);
        } else if (binding.definition_key == kEffectOneIndustry && cell >= 0) {
            const int32_t share = static_cast<int32_t>(
                metrics[FAMILY_METRIC_CELL_DOMINANT_SECTOR_SHARE_Q16]);
            const int64_t sector_metric = metrics[FAMILY_METRIC_CELL_DOMINANT_SECTOR_ID];
            const int32_t sector = sector_metric < 0 ? -1 :
                static_cast<int32_t>(sector_metric / Q16_ONE);
            if (share >= kOneIndustryShareFloorQ16 && sector >= 0 && sector < 5 &&
                _epoch_cell_sector_output_factor_q16.size() == sector_span) {
                static constexpr int32_t kOneIndustryOtherPenaltyQ16[6] = {
                    3277, 3277, 5243, 7209, 9830, 12452
                };
                const int32_t dom_factor = magnitude <= Q16_ONE
                    ? clamp_factor_q16(static_cast<int64_t>(Q16_ONE) + magnitude)
                    : magnitude;
                const int32_t other_factor = clamp_factor_q16(
                    static_cast<int64_t>(Q16_ONE) -
                    kOneIndustryOtherPenaltyQ16[prestige]);
                for (int32_t s = 0; s < 5; ++s) {
                    const size_t idx = static_cast<size_t>(cell) * 5U +
                        static_cast<size_t>(s);
                    mix_family_factor(_epoch_cell_sector_output_factor_q16[idx],
                        s == sector ? dom_factor : other_factor);
                }
                stamp_cell(cell);
            }
        } else if (binding.definition_key == kEffectRetain) {
            const uint16_t keep_gifts = families_store().flags[static_cast<size_t>(family)] &
                (FAMILY_FLAG_SPLIT_GIFT_BUILDING | FAMILY_FLAG_SPLIT_GIFT_POPULATION);
            apply_family_split_policy_flags(family,
                static_cast<uint16_t>(keep_gifts | FAMILY_FLAG_SPLIT_RETAIN_ONLY), 0);
        } else if (binding.definition_key == kEffectAbsorb) {
            const int32_t q7 = static_cast<int32_t>(std::clamp<int64_t>(
                static_cast<int64_t>(magnitude) * 128 / Q16_ONE, 128, 255));
            const uint16_t keep_gifts = families_store().flags[static_cast<size_t>(family)] &
                (FAMILY_FLAG_SPLIT_GIFT_BUILDING | FAMILY_FLAG_SPLIT_GIFT_POPULATION);
            apply_family_split_policy_flags(family,
                static_cast<uint16_t>(keep_gifts | FAMILY_FLAG_SPLIT_BONUS_WEIGHT),
                static_cast<uint8_t>(q7));
        } else if (binding.definition_key == kEffectBreakPast) {
            const uint16_t keep_gifts = families_store().flags[static_cast<size_t>(family)] &
                (FAMILY_FLAG_SPLIT_GIFT_BUILDING | FAMILY_FLAG_SPLIT_GIFT_POPULATION);
            apply_family_split_policy_flags(family,
                static_cast<uint16_t>(keep_gifts | FAMILY_FLAG_SPLIT_REPLACE), 0);
        } else if (binding.definition_key == kEffectSplitDowry) {
            const uint16_t existing_flags = families_store().flags[static_cast<size_t>(family)];
            const uint8_t existing_weight = static_cast<uint8_t>(
                (existing_flags >> FAMILY_FLAG_SPLIT_WEIGHT_SHIFT) & 0xFFu);
            apply_family_split_policy_flags(family,
                static_cast<uint16_t>((existing_flags & FAMILY_FLAG_SPLIT_MODE_MASK) |
                    FAMILY_FLAG_SPLIT_GIFT_BUILDING | FAMILY_FLAG_SPLIT_GIFT_POPULATION),
                existing_weight);
        } else if (binding.definition_key == "family.effect.siphon_metropolis" &&
                   cell >= 0 && static_cast<size_t>(cell) < cells &&
                   _epoch_cell_sector_output_factor_q16.size() == sector_span) {
            if (metrics[FAMILY_METRIC_CELL_POP_VS_NEIGHBOR_AVG_Q16] > Q16_ONE) {
                const int32_t district = district_index(cell);
                if (district >= 0 && district_id_at(cell) > 0 &&
                    static_cast<size_t>(district + 1) < _district_offsets.size()) {
                    static constexpr int32_t kSiphonPenaltyQ16[6] = {
                        6554, 6554, 9175, 11796, 14418, 18350
                    };
                    const int32_t pen_factor = clamp_factor_q16(
                        static_cast<int64_t>(Q16_ONE) - kSiphonPenaltyQ16[prestige]);
                    for (int32_t k = _district_offsets[static_cast<size_t>(district)];
                         k < _district_offsets[static_cast<size_t>(district) + 1U];
                         ++k) {
                        if (k < 0 || static_cast<size_t>(k) >= _district_cells.size())
                            continue;
                        const int32_t nb = _district_cells[static_cast<size_t>(k)];
                        if (nb < 0 || static_cast<size_t>(nb) >= cells || nb == cell)
                            continue;
                        mix_family_factor(_epoch_cell_sector_output_factor_q16[
                            static_cast<size_t>(nb) * 5U + 2U], pen_factor);
                        mix_family_factor(_epoch_cell_sector_output_factor_q16[
                            static_cast<size_t>(nb) * 5U + 4U], pen_factor);
                        stamp_cell(nb);
                    }
                }
            }
        } else if (binding.definition_key == "family.effect.furnace_devours_woods" &&
                   cell >= 0 && static_cast<size_t>(cell) < cells &&
                   _epoch_cell_sector_output_factor_q16.size() == sector_span) {
            if (metrics[FAMILY_METRIC_CELL_HAS_EXTRACTIVE_OR_MANUFACTURING_BUILDING] >=
                Q16_ONE) {
                static constexpr int32_t kFurnaceBonusQ16[6] = {
                    10486, 10486, 17039, 24904, 34079, 45875
                };
                const int32_t boost_factor = clamp_factor_q16(
                    static_cast<int64_t>(Q16_ONE) + kFurnaceBonusQ16[prestige]);
                mix_family_factor(_epoch_cell_sector_output_factor_q16[
                    static_cast<size_t>(cell) * 5U + 1U], boost_factor);
                mix_family_factor(_epoch_cell_sector_output_factor_q16[
                    static_cast<size_t>(cell) * 5U + 2U], boost_factor);
                stamp_cell(cell);
            }
        } else if (binding.definition_key == "family.effect.famine_broker") {
            if (metrics[FAMILY_METRIC_CELL_ESSENTIALS_SHORTAGE_Q16] <
                    Q16_ONE * 5 / 100 &&
                metrics[FAMILY_METRIC_CELL_NEIGHBOR_SHORTAGE_CELL_COUNT] >= Q16_ONE) {
                static constexpr int32_t kFamineInvestPerCellQ16[6] = {
                    13107, 13107, 22938, 32768, 45875, 62259
                };
                const int64_t cnt = std::clamp<int64_t>(
                    metrics[FAMILY_METRIC_CELL_NEIGHBOR_SHORTAGE_CELL_COUNT] /
                        Q16_ONE,
                    1, 6);
                const int32_t factor = clamp_factor_q16(
                    static_cast<int64_t>(Q16_ONE) +
                    cnt * kFamineInvestPerCellQ16[prestige]);
                mix_family_factor(_family_investment_factor_q16[
                    static_cast<size_t>(family)], factor);
            }
        } else if (binding.definition_key == "family.effect.district_kin_network" &&
                   cell >= 0) {
            if (metrics[FAMILY_METRIC_FAMILY_SAME_DISTRICT_BRANCH_COUNT] >=
                2 * Q16_ONE) {
                const int32_t district = district_index(cell);
                if (seen_family_district_kin.insert({family, district >= 0 ? district : -1 - cell}).second) {
                    static constexpr int32_t kKinInvestPerBranchQ16[6] = {
                        6554, 6554, 10486, 15729, 20972, 27525
                    };
                    const int64_t cnt = std::clamp<int64_t>(
                        metrics[FAMILY_METRIC_FAMILY_SAME_DISTRICT_BRANCH_COUNT] /
                            Q16_ONE,
                        2, 5);
                    const int32_t factor = clamp_factor_q16(
                        static_cast<int64_t>(Q16_ONE) +
                        cnt * kKinInvestPerBranchQ16[prestige]);
                    mix_family_factor(_family_investment_factor_q16[
                        static_cast<size_t>(family)], factor);
                }
            }
        } else if (binding.definition_key == "family.effect.tribute_metropolis" &&
                   cell >= 0 && static_cast<size_t>(cell) < cells &&
                   _epoch_cell_sector_output_factor_q16.size() == sector_span) {
            if (metrics[FAMILY_METRIC_BRANCH_IS_DISTRICT_ANCHOR] >= Q16_ONE &&
                metrics[FAMILY_METRIC_DISTRICT_CELL_COUNT] >= 3 * Q16_ONE) {
                const int32_t district = district_index(cell);
                if (district >= 0 && district_id_at(cell) > 0 &&
                    static_cast<size_t>(district + 1) < _district_offsets.size()) {
                    static constexpr int32_t kTributePenaltyQ16[6] = {
                        3932, 3932, 5898, 7864, 10486, 13107
                    };
                    const int32_t pen_factor = clamp_factor_q16(
                        static_cast<int64_t>(Q16_ONE) - kTributePenaltyQ16[prestige]);
                    const int32_t anchor = _district_centers[district];
                    for (int32_t k = _district_offsets[static_cast<size_t>(district)];
                         k < _district_offsets[static_cast<size_t>(district) + 1U];
                         ++k) {
                        if (k < 0 || static_cast<size_t>(k) >= _district_cells.size())
                            continue;
                        const int32_t mc = _district_cells[static_cast<size_t>(k)];
                        if (mc < 0 || static_cast<size_t>(mc) >= cells ||
                            mc == anchor)
                            continue;
                        for (uint32_t s = 0; s < 5U; ++s) {
                            mix_family_factor(_epoch_cell_sector_output_factor_q16[
                                static_cast<size_t>(mc) * 5U + s], pen_factor);
                        }
                        stamp_cell(mc);
                    }
                }
            }
        } else if (binding.definition_key == "family.effect.oligarch_rivalry" &&
                   cell >= 0) {
            if (metrics[FAMILY_METRIC_DISTRICT_FAMILY_BRANCH_COUNT] >=
                3 * Q16_ONE) {
                const int32_t district = district_index(cell);
                if (seen_family_district_rivalry.insert({family, district >= 0 ? district : -1 - cell}).second) {
                    static constexpr int32_t kRivalryInvestPerOtherQ16[6] = {
                        7864, 7864, 13107, 19661, 27525, 36045
                    };
                    const int64_t other_cnt = std::clamp<int64_t>(
                        metrics[FAMILY_METRIC_DISTRICT_FAMILY_BRANCH_COUNT] /
                            Q16_ONE - 1,
                        1, 6);
                    const int32_t factor = clamp_factor_q16(
                        static_cast<int64_t>(Q16_ONE) +
                        other_cnt * kRivalryInvestPerOtherQ16[prestige]);
                    mix_family_factor(_family_investment_factor_q16[
                        static_cast<size_t>(family)], factor);
                }
            }
        } else if (binding.definition_key == "family.effect.baby_boom_expansion") {
            const int32_t stacks = family_flywheel_active_stacks(
                family_influences().stable_id[branch],
                FAMILY_FLYWHEEL_BABY_BOOM_EXPANSION);
            if (stacks > 0) {
                static constexpr int32_t kBabyBoomInvestPerStackQ16[6] = {
                    13107, 13107, 20972, 30147, 40632, 52429
                };
                const int32_t factor = clamp_factor_q16(
                    static_cast<int64_t>(Q16_ONE) +
                    static_cast<int64_t>(stacks) *
                        kBabyBoomInvestPerStackQ16[prestige]);
                mix_family_factor(_family_investment_factor_q16[
                    static_cast<size_t>(family)], factor);
            }
        } else if (binding.definition_key == "family.effect.tax_farmer_magnate") {
            if (metrics[FAMILY_METRIC_CELL_NET_TAX_BURDEN_Q16] >=
                Q16_ONE * 15 / 100) {
                static constexpr int32_t kTaxFarmerPayFactorQ16[6] = {
                    60293, 60293, 56361, 52429, 47841, 42598
                };
                mix_family_factor(_family_purchase_factor_q16[
                    static_cast<size_t>(family)], kTaxFarmerPayFactorQ16[prestige]);
            }
        } else if (binding.definition_key == "family.effect.district_heating" &&
                   cell >= 0 && static_cast<size_t>(cell) < cells &&
                   _epoch_cell_cold_capacity_factor_q16.size() == cells) {
            if (metrics[FAMILY_METRIC_CELL_TEMPERATURE_Q16] <= 22938) {
                const int32_t district = district_index(cell);
                const int32_t d_key = district >= 0 && district_id_at(cell) > 0
                    ? district : -1 - cell;
                if (seen_family_district_heating.insert({family, d_key}).second) {
                    static constexpr int32_t kDistrictHeatBonusQ16[6] = {
                        9830, 9830, 15729, 22282, 29491, 38011
                    };
                    const int32_t factor = clamp_factor_q16(
                        static_cast<int64_t>(Q16_ONE) + kDistrictHeatBonusQ16[prestige]);
                    if (district >= 0 && district_id_at(cell) > 0 &&
                        static_cast<size_t>(district + 1) < _district_offsets.size()) {
                        for (int32_t k = _district_offsets[static_cast<size_t>(district)];
                             k < _district_offsets[static_cast<size_t>(district) + 1U]; ++k) {
                            if (k < 0 || static_cast<size_t>(k) >= _district_cells.size())
                                continue;
                            const int32_t mc = _district_cells[static_cast<size_t>(k)];
                            if (mc < 0 || static_cast<size_t>(mc) >= cells) continue;
                            mix_family_factor(_epoch_cell_cold_capacity_factor_q16[
                                static_cast<size_t>(mc)], factor);
                            stamp_cell(mc);
                        }
                    } else {
                        mix_family_factor(_epoch_cell_cold_capacity_factor_q16[
                            static_cast<size_t>(cell)], factor);
                        stamp_cell(cell);
                    }
                }
            }
        } else if (binding.definition_key == "family.effect.district_monoculture" &&
                   cell >= 0 && static_cast<size_t>(cell) < cells &&
                   _epoch_cell_sector_output_factor_q16.size() == sector_span) {
            const int32_t share = static_cast<int32_t>(
                metrics[FAMILY_METRIC_DISTRICT_DOMINANT_SECTOR_SHARE_Q16]);
            const int64_t sector_metric = metrics[FAMILY_METRIC_DISTRICT_DOMINANT_SECTOR_ID];
            const int32_t sector = sector_metric < 0 ? -1 :
                static_cast<int32_t>(sector_metric / Q16_ONE);
            const int32_t district = district_index(cell);
            if (share >= Q16_ONE * 60 / 100 && sector >= 0 && sector < 5 &&
                district >= 0 && district_id_at(cell) > 0 &&
                static_cast<size_t>(district + 1) < _district_offsets.size() &&
                seen_family_district_monoculture.insert({family, district}).second) {
                static constexpr int32_t kMonoBonusQ16[6] = {
                    6554, 6554, 9830, 13763, 18350, 23593
                };
                static constexpr int32_t kMonoPenaltyQ16[6] = {
                    3932, 3932, 5898, 7864, 9830, 11796
                };
                const int32_t dom_factor = clamp_factor_q16(
                    static_cast<int64_t>(Q16_ONE) + kMonoBonusQ16[prestige]);
                const int32_t other_factor = clamp_factor_q16(
                    static_cast<int64_t>(Q16_ONE) - kMonoPenaltyQ16[prestige]);
                for (int32_t k = _district_offsets[static_cast<size_t>(district)];
                     k < _district_offsets[static_cast<size_t>(district) + 1U]; ++k) {
                    if (k < 0 || static_cast<size_t>(k) >= _district_cells.size())
                        continue;
                    const int32_t mc = _district_cells[static_cast<size_t>(k)];
                    if (mc < 0 || static_cast<size_t>(mc) >= cells) continue;
                    for (int32_t s = 0; s < 5; ++s) {
                        const size_t idx = static_cast<size_t>(mc) * 5U +
                            static_cast<size_t>(s);
                        mix_family_factor(_epoch_cell_sector_output_factor_q16[idx],
                            s == sector ? dom_factor : other_factor);
                    }
                    stamp_cell(mc);
                }
            }
        }
    }
    // Apply each additive contribution at most once, after ordinary multiplicative policies.
    std::set<int32_t> linked, skilled;
    for (const auto &binding : _family_effect_bindings) {
        if (binding.definition_key != "family.effect.valley_farm") continue;
        int32_t branch = -1;
        if (!family_influences().valid_handle(binding.branch_handle, branch) ||
                family_influences().prestige_level[branch] < 1) continue;
        const int32_t cell = family_influences().cell[branch];
        if (cell < 0 || size_t(cell) >= cells || size_t(cell) >= _building_terrain.size() ||
                _building_terrain[cell] != 29) continue;
        const uint64_t family = family_influences().family_handle[branch];
        int32_t bp = 0;
        if (build_water_partner(cell, family) && linked.insert(cell).second) bp += _build_policy.water_bp;
        if (build_trait(family, "i030_floodplain") && skilled.insert(cell).second) bp += _build_policy.valley_bp;
        if (bp == 0) continue;
        auto &factor = _epoch_cell_sector_output_factor_q16[size_t(cell) * 5U];
        factor = clamp_factor_q16(int64_t(factor) + (int64_t(bp) * Q16_ONE + 5000) / 10000);
        stamp_cell(cell);
    }
    std::sort(_family_policy_stamped_cells.begin(), _family_policy_stamped_cells.end());
    _family_policy_stamped_cells.erase(std::unique(_family_policy_stamped_cells.begin(),
        _family_policy_stamped_cells.end()), _family_policy_stamped_cells.end());
}
