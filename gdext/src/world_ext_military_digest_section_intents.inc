void NativeMilitaryRuntime::translate_military_intent(const MilitaryIntent &intent,
                                           int64_t effective_day,
                                           const MilitaryWorldDigest &digest,
                                           std::vector<MilitaryCountryCommand> &country,
                                           std::vector<MilitaryEconomyCommand> &economy,
                                           std::vector<MilitaryPendingIntent> &pending,
                                           int32_t &unsequenced) {
    (void)digest;
    (void)unsequenced;
    MilitaryPendingIntent row;
    row.kind = intent.kind;
    row.cell = intent.cell;
    row.good = intent.good;
    row.source_id = intent.source_id;
    row.country_handle = intent.country_a;
    row.count = intent.count;
    row.amount = intent.amount;
    row.effective_day = effective_day;
    const auto next_sequence = [this]() { return ++_military_sequence; };
    NativeEconomyRuntime *economy_runtime = _economy_runtime == nullptr ? nullptr
        : static_cast<NativeEconomyRuntime *>(_economy_runtime);
    const int32_t soldier_profession = economy_runtime == nullptr ? -1
        : economy_api::military_soldier_profession(*economy_runtime);
    const int32_t unemployed_profession = economy_runtime == nullptr ? -1
        : economy_api::military_unemployed_profession(*economy_runtime);
    // LEVY draws from the cell's non-merchant employee cohorts once the
    // unemployed pool is exhausted (design 5.4), so it must not reuse the
    // ENLIST source. The candidate list is built from the province catalog
    // (dense profession ids), never from a cohort scan.
    std::vector<int32_t> levy_professions;
    const bool induction = intent.kind == MILITARY_INTENT_ARMY_EMBARK && intent.reserved != 0;
    if ((intent.kind == MILITARY_INTENT_LEVY || (induction && intent.reserved == 2)) && economy_runtime != nullptr) {
        const int32_t count = economy_api::profession_count(*economy_runtime);
        levy_professions.reserve(static_cast<size_t>(std::max(0, count)));
        for (int32_t profession = 0; profession < count; ++profession) {
            if (profession == soldier_profession || profession == unemployed_profession ||
                profession == economy_api::military_merchant_profession(*economy_runtime))
                continue;
            levy_professions.push_back(profession);
        }
    }

    switch (intent.kind) {
    case MILITARY_INTENT_ENLIST:
    case MILITARY_INTENT_LEVY:
    case MILITARY_INTENT_DISCHARGE: {
        row.authority = 2;
        if (economy_runtime == nullptr || intent.cell < 0) return;
        const int64_t heads = std::max<int64_t>(0, intent.count);
        if (heads == 0) return;
        uint64_t handle = 0;
        int32_t target_signature = -1;
        switch (intent.kind) {
        case MILITARY_INTENT_ENLIST: {
            // unemployed -> soldier: the source is the cell's unemployed cohort
            // (lowest ethnicity that still has people).
            handle = economy_api::military_cohort_handle_any_ethnicity(*economy_runtime,
                intent.cell, unemployed_profession);
            target_signature = soldier_profession;
            if (handle == 0) {
                // No unemployed pool in the cell: the enlist cannot be
                // conserved, so it is reported back as a failed receipt instead
                // of being silently dropped.
                row.receipt_pending = 0;
                pending.push_back(row);
                return;
            }
            break;
        }
        case MILITARY_INTENT_LEVY: {
            // plan_recruits already allocated the unemployed pool to volunteers.
            handle = economy_api::military_cohort_handle_from_professions(*economy_runtime,
                intent.cell, levy_professions.data(), static_cast<int32_t>(levy_professions.size()));
            target_signature = soldier_profession;
            if (handle == 0) {
                // Nothing left that may be drafted.
                row.receipt_pending = 0;
                pending.push_back(row);
                return;
            }
            break;
        }
        case MILITARY_INTENT_DISCHARGE:
            handle = economy_api::military_cohort_handle_any_ethnicity(*economy_runtime,
                intent.cell, soldier_profession);
            target_signature = unemployed_profession;
            break;
        default: return;
        }
        if (handle == 0 || target_signature < 0) {
            row.receipt_pending = 0;
            pending.push_back(row);
            return;
        }
        // CHANGE_SIGNATURE names a SIGNATURE id, not a profession id, and the
        // cohort keeps its ethnicity through the transition: resolve
        // (target_profession, source ethnicity) explicitly instead of relying on
        // the dense profession row and the signature row sharing an index.
        if (target_signature >= 0) {
            const int32_t ethnicity = economy_api::military_cohort_ethnicity(*economy_runtime,
                static_cast<uint64_t>(handle));
            const int32_t resolved = ethnicity < 0 ? -1 : economy_api::military_signature_for(
                *economy_runtime, target_signature, ethnicity);
            if (resolved < 0) {
                row.receipt_pending = 0;
                pending.push_back(row);
                return;
            }
            target_signature = resolved;
        }
        MilitaryEconomyCommand command;
        command.effective_day = effective_day;
        command.sequence = next_sequence();
        command.target_handle = static_cast<int64_t>(handle);
        {
            // B: name the cohorts by signature, never by slot id. Economy
            // resolves both inside whichever store owns the day and moves the
            // people there, so this works under whole-graph ACTIVE without
            // reopening the legacy ingress.
            const int32_t source_signature =
                economy_api::military_cohort_signature(*economy_runtime, static_cast<uint64_t>(handle));
            command.opcode = MECONOMY_CONVERT_COHORT;
            row.count = heads;
            command.i32_0 = intent.cell;
            command.i32_1 = source_signature;
            command.i64_0 = heads;
            command.i64_1 = target_signature;
        }
        row.authority = 2;
        row.sequence = command.sequence;
        row.receipt_pending = 1;
        row.opcode = command.opcode;
        row.target_handle = command.target_handle;
        row.target_signature = command.opcode == MECONOMY_CHANGE_SIGNATURE ? command.i32_0 : -1;
        pending.push_back(row);
        economy.push_back(command);
        return;
    }
    case MILITARY_INTENT_GARRISON_CASUALTY: {
        // Deaths leave the cell's soldier cohort. Economy clamps to the people
        // actually there and the receipt returns any shortfall to the roster.
        row.authority = 2;
        if (economy_runtime == nullptr || intent.cell < 0 || intent.count <= 0) return;
        const uint64_t handle = economy_api::military_cohort_handle_any_ethnicity(*economy_runtime,
            intent.cell, soldier_profession);
        if (handle == 0) {
            row.receipt_pending = 0;
            pending.push_back(row);
            return;
        }
        MilitaryEconomyCommand command;
        command.opcode = MECONOMY_ADD_POPULATION;
        command.effective_day = effective_day;
        command.sequence = next_sequence();
        command.target_handle = static_cast<int64_t>(handle);
        command.i32_0 = intent.cell;
        command.i64_0 = -intent.count;
        row.sequence = command.sequence;
        row.receipt_pending = 1;
        row.opcode = command.opcode;
        row.target_handle = command.target_handle;
        pending.push_back(row);
        economy.push_back(command);
        return;
    }
    case MILITARY_INTENT_PAY_WAGES: {
        if (economy_runtime == nullptr || intent.cell < 0 || intent.amount <= 0) return;
        const uint64_t handle = economy_api::military_cohort_handle_any_ethnicity(*economy_runtime,
            intent.cell, soldier_profession);
        if (handle == 0) return;
        MilitaryEconomyCommand command;
        command.opcode = MECONOMY_TRANSFER_TO_COHORT;
        command.effective_day = effective_day;
        command.sequence = next_sequence();
        command.target_handle = static_cast<int64_t>(handle);
        command.i64_0 = intent.amount;
        command.i64_1 = static_cast<int64_t>(intent.country_a);
        command.i32_0 = intent.cell;
        row.authority = 2;
        row.sequence = command.sequence;
        row.receipt_pending = 1;
        row.opcode = command.opcode;
        row.target_handle = command.target_handle;
        pending.push_back(row);
        economy.push_back(command);
        return;
    }
    case MILITARY_INTENT_PROCUREMENT_DEMAND:
    case MILITARY_INTENT_PROCURE_GOOD: {
        const bool forecast = intent.kind == MILITARY_INTENT_PROCUREMENT_DEMAND;
        if (economy_runtime == nullptr || (!forecast && (intent.cell < 0 ||
            intent.good < 0 || intent.count <= 0 || intent.country_a == 0))) return;
        MilitaryEconomyCommand command;
        command.opcode = forecast ? EconomyApi::COMMAND_MILITARY_PROCUREMENT_DEMAND : EconomyApi::COMMAND_MILITARY_PURCHASE;
        command.effective_day = effective_day;
        // A paid purchase carries the core's STABLE request id in `source_id`
        // (physical-maintenance design D6). Reusing it as the economy sequence
        // makes the identity survive a save/restore and lets Economy answer a
        // repeated submission with the same receipt instead of buying twice;
        // the forecast row has no such identity and keeps the bridge counter.
        // The offset keeps purchase identities in their own numeric range: the
        // bridge counter also starts at 1 and Economy keys POD admission and
        // receipt rows on `sequence` alone, so the two must never collide.
        command.sequence = (!forecast && intent.source_id > 0)
                               ? (kMilitaryPurchaseSequenceBase + static_cast<int64_t>(intent.source_id))
                               : next_sequence();
        command.target_handle = static_cast<int64_t>(intent.country_a);
        command.i32_0 = intent.cell;
        command.i32_1 = intent.good;
        command.i64_0 = intent.count;
        command.i64_1 = intent.amount;
        if (!forecast) { // Paid purchases require a real terminal; never optimistic.
            row.authority = 4;
            row.sequence = command.sequence;
            row.receipt_pending = 1;
            row.opcode = command.opcode;
            row.target_handle = command.target_handle;
            pending.push_back(row);
        }
        economy.push_back(command);
        return;
    }
    case MILITARY_INTENT_STOCK_CONSUMED:
        // Observation for the ration projection only. COMMAND_MILITARY_PURCHASE
        // already withdrew the goods from the market into military custody.
        // A second debit here would spend unrelated Country inventory and
        // reject the entire D+1 Country batch when that inventory is empty.
        return;
    case MILITARY_INTENT_REQUISITION: {
        // Explicit market stock delta, no payment (COMMAND_REMOVE_STOCK).
        if (economy_runtime == nullptr || intent.cell < 0 || intent.good < 0 ||
            intent.count <= 0)
            return;
        const int32_t market =
            economy_api::military_market_for_cell(*economy_runtime, intent.cell);
        if (market < 0)
            return;
        MilitaryEconomyCommand command;
        command.opcode = MECONOMY_REMOVE_STOCK;
        command.effective_day = effective_day;
        command.sequence = next_sequence();
        command.target_handle = 0;
        command.i32_0 = market;
        command.i32_1 = intent.good;
        command.i64_0 = std::max<int64_t>(0, intent.count);
        row.authority = 2;
        row.sequence = command.sequence;
        row.receipt_pending = 1;
        row.opcode = command.opcode;
        row.target_handle = 0;
        pending.push_back(row);
        economy.push_back(command);
        return;
    }
    case MILITARY_INTENT_SPEND_CASH: {
        // Military upkeep / building cash. Country has no "debit cash" opcode,
        // so this retains the cash-neutral fiscal reserve/collect adapter. It is
        // deferred to D+1 (apply_military_deferred_cash at the start of the
        // next military day) so it reads the same committed treasury the rest
        // of the D+1 batch does; the receipt carries the collected amount, and
        // a shortfall reports the smaller committed_amount.
        if (economy_runtime == nullptr || intent.country_a == 0 || intent.amount <= 0) return;
        row.authority = 3;
        row.receipt_pending = 1;
        row.sequence = next_sequence();
        pending.push_back(row);
        return;
    }
    case MILITARY_INTENT_STATE_BUILD:
    case MILITARY_INTENT_STATE_DEMOLISH: {
        // count is a zero-based index, not a quantity. Reject out-of-range
        // int64 values before narrowing so they cannot alias another profile.
        const auto &buildings = core().catalog().state_buildings;
        if (!economy_runtime || !intent.country_a || intent.cell < 0 || intent.count < 0 ||
            static_cast<uint64_t>(intent.count) >= buildings.size()) return;
        const int32_t type = buildings[static_cast<size_t>(intent.count)].economy_building_id;
        if (type < 0) return;
        // As for player commands, Economy validates and commits the schedule
        // on settlement. Queue admission must not create a phantom local echo.
        const auto owner = static_cast<int64_t>(intent.country_a);
        if (intent.kind == MILITARY_INTENT_STATE_BUILD)
            economy_api::queue_treasury_sponsored_build(*economy_runtime, owner, intent.cell,
                type, effective_day, next_sequence(), false, true);
        else
            economy_api::queue_treasury_sponsored_demolish(*economy_runtime, owner, intent.cell,
                type, 1, effective_day, next_sequence(), false, true);
        return;
    }
    case MILITARY_INTENT_CASUALTY:
    case MILITARY_INTENT_ARMY_EMBARK:
    case MILITARY_INTENT_ARMY_DISEMBARK: {
        // Army personnel lane (army-personnel contract §1.2, opcode 30/31).
        // The lane row is named by ARMY HANDLE (target_cohort) and the cohort by
        // (cell, signature) — never by slot id, same rule as opcode 24. Economy
        // resolves the soldier|ethnicity signature itself; the bridge only offers
        // the signature it can see for the cell, and -1 means "you decide".
        if (economy_runtime == nullptr || intent.cell < 0 || intent.source_id == 0) return;
        const int64_t heads = std::max<int64_t>(0, intent.count);
        if (heads == 0) return;
        int32_t signature = -1;
        if (induction) {
            const auto source = intent.reserved == 1 ? unemployed_profession :
                (levy_professions.empty() ? -1 : levy_professions.front());
            if (source >= 0) signature = economy_api::military_signature_for(*economy_runtime, source, 0);
            if (intent.reserved == 2) {
                signature = -1;
                for (int profession : levy_professions) {
                    const auto cohort = economy_api::military_cohort_handle_any_ethnicity(*economy_runtime, intent.cell, profession);
                    if (!cohort) continue;
                    const auto ethnicity = economy_api::military_cohort_ethnicity(*economy_runtime, cohort);
                    signature = economy_api::military_signature_for(*economy_runtime, profession, ethnicity);
                    if (signature >= 0) break;
                }
            }
            if (signature < 0) { row.authority = 2; row.receipt_pending = 0; pending.push_back(row); return; }
        } else if (intent.kind == MILITARY_INTENT_ARMY_DISEMBARK && intent.reserved) {
            signature = -2; // demobilize with the lane's ethnicity
        } else if (intent.kind != MILITARY_INTENT_CASUALTY && soldier_profession >= 0) {
            signature = economy_api::military_signature_for_cell_ethnicity(*economy_runtime,
                intent.cell, soldier_profession);
        }
        MilitaryEconomyCommand command;
        command.opcode = intent.kind == MILITARY_INTENT_ARMY_EMBARK
            ? MECONOMY_ARMY_EMBARK : MECONOMY_ARMY_DISEMBARK;
        command.effective_day = effective_day;
        command.sequence = next_sequence();
        command.target_handle = static_cast<int64_t>(intent.source_id);  // army handle
        command.i32_0 = intent.cell;
        command.i32_1 = signature;
        command.i64_0 = heads;
        command.i64_1 = induction ? int64_t(intent.country_a) : (intent.kind == MILITARY_INTENT_CASUALTY ? 1 : 0);
        row.authority = 2;
        row.sequence = command.sequence;
        row.receipt_pending = 1;
        row.opcode = command.opcode;
        row.target_handle = command.target_handle;
        pending.push_back(row);
        economy.push_back(command);
        return;
    }
    case MILITARY_INTENT_ARMY_MERGE_LANES: {
        // Opcode 32: fold the source lane into the destination lane. payload1
        // carries the destination army handle; the source is target_cohort.
        if (economy_runtime == nullptr || intent.country_a == 0 || intent.country_b == 0) return;
        MilitaryEconomyCommand command;
        command.opcode = MECONOMY_ARMY_MERGE_LANES;
        command.effective_day = effective_day;
        command.sequence = next_sequence();
        command.target_handle = static_cast<int64_t>(intent.country_a);   // source lane
        command.i64_0 = std::max<int64_t>(0, intent.count);
        command.i64_1 = static_cast<int64_t>(intent.country_b);           // destination
        command.i32_0 = intent.cell;
        command.i32_1 = -1;
        row.authority = 2;
        row.sequence = command.sequence;
        row.receipt_pending = 1;
        row.opcode = command.opcode;
        row.target_handle = command.target_handle;
        pending.push_back(row);
        economy.push_back(command);
        return;
    }
    case MILITARY_INTENT_ARMY_SPLIT_LANES: {
        // Opcode 33 (contract-2 §1.1/§1.2): move the heads a split / partial
        // transfer actually moved from the source formation's lane into the
        // destination formation's lane. payload0 = heads, payload1 = destination
        // army handle, target_cohort = source army handle — the same key layout
        // as 32, and lane -> lane names no cohort, so no signature is needed.
        if (intent.country_a == 0 || intent.country_b == 0 ||
            intent.country_a == intent.country_b)
            return;
        const int64_t heads = std::max<int64_t>(0, intent.count);
        if (heads == 0) return;
        if (economy_runtime == nullptr) return;
        if (!army_lane_split_supported(economy_runtime)) {
            // Feature detection (contract-2 §1.1): this Economy build does not
            // implement opcode 33. Emitting the row anyway would be rejected as an
            // unknown opcode and could take the whole batch down. Report it as a
            // failed receipt instead — a no-op command plus one pending row
            // failure, never a crash — and Military stays on the pre-split-lane
            // model (the lots have already moved, so only the lane bookkeeping is
            // skipped).
            row.authority = 2;
            row.receipt_pending = 0;
            row.opcode = MECONOMY_ARMY_SPLIT_LANES;
            row.target_handle = static_cast<int64_t>(intent.country_a);
            pending.push_back(row);
            return;
        }
        MilitaryEconomyCommand command;
        command.opcode = MECONOMY_ARMY_SPLIT_LANES;
        command.effective_day = effective_day;
        command.sequence = next_sequence();
        command.target_handle = static_cast<int64_t>(intent.country_a);   // source lane
        command.i64_0 = heads;                                            // heads moved
        command.i64_1 = static_cast<int64_t>(intent.country_b);           // destination
        command.i32_0 = intent.cell;
        // Unused by opcode 33 (lane -> lane), but 0 rather than -1 so the legacy
        // settlement fold (`expected_i1 == 0` for this opcode) can match the row
        // and settle it instead of letting it time out.
        command.i32_1 = 0;
        row.authority = 2;
        row.sequence = command.sequence;
        row.receipt_pending = 1;
        row.opcode = command.opcode;
        row.target_handle = command.target_handle;
        pending.push_back(row);
        economy.push_back(command);
        return;
    }
    case MILITARY_INTENT_ARMY_PAY: {
        // Opcode 34 (army-pay contract §3): the wages of the heads that march
        // with the formation, paid into its lane from the treasury.
        //   payload0 = amount (MONEY_SCALE), payload1 = country handle,
        //   target_cohort = army handle (the lane key 30-33 already use).
        // No cohort is named and no structural command is involved, so the row
        // rides the same POD lane as 24/30-33 and is deduplicated there by
        // `sequence`.
        //
        if (intent.source_id == 0 || intent.country_a == 0 || intent.amount <= 0)
            return;
        if (economy_runtime == nullptr) return;
        if (!army_lane_pay_supported(economy_runtime)) {
            // Feature detection (contract §3.3): this Economy build has no
            // opcode 34. Emitting the row anyway would be an unknown opcode at
            // admission; report a failed receipt instead — a no-op command plus
            // one failed pending row, never a crash — and Military keeps the
            // pre-army-pay model (the formation's people are simply not paid
            // through the lane this day).
            row.authority = 2;
            row.receipt_pending = 0;
            row.opcode = MECONOMY_ARMY_LANE_PAY;
            row.target_handle = static_cast<int64_t>(intent.source_id);
            pending.push_back(row);
            return;
        }
        MilitaryEconomyCommand command;
        command.opcode = MECONOMY_ARMY_LANE_PAY;
        command.effective_day = effective_day;
        command.sequence = next_sequence();
        command.target_handle = static_cast<int64_t>(intent.source_id);  // army handle
        command.i64_0 = intent.amount;                                   // MONEY_SCALE
        command.i64_1 = static_cast<int64_t>(intent.country_a);           // payer
        // Unused by opcode 34 (the lane knows its own cell), but 0 rather than
        // -1 so the settlement fold can match the row and settle it.
        command.i32_0 = intent.cell;
        command.i32_1 = 0;
        row.authority = 2;
        row.sequence = command.sequence;
        row.receipt_pending = 1;
        row.opcode = command.opcode;
        row.target_handle = command.target_handle;
        row.count = 0; // The terminal carries cash, not a headcount.
        row.amount = intent.amount;
        pending.push_back(row);
        economy.push_back(command);
        return;
    }
    case MILITARY_INTENT_CONTROL_OBSERVED:
        return; // Already committed by Military. No Country receipt can follow.
    case MILITARY_INTENT_TRANSFER_TERRITORY: {
        if (intent.count != 1 || intent.cell < 0 || intent.country_b == 0) return;
        MilitaryCountryCommand command;
        command.opcode = MCOUNTRY_TRANSFER_TERRITORY;
        command.effective_day = effective_day;
        command.sequence = next_sequence();
        command.target_handle = static_cast<int64_t>(intent.country_b);
        command.cell = intent.cell;
        row.authority = 1;
        row.sequence = command.sequence;
        row.receipt_pending = 1;
        pending.push_back(row);
        country.push_back(command);
        return;
    }
    case MILITARY_INTENT_TRANSFER_CASH: {
        // Opcode 23: target_handle = payer, cell/aux = receiver slot/generation
        // (contract §0.4), value = MONEY_SCALE.
        if (intent.country_a == 0 || intent.country_b == 0 || intent.amount <= 0) return;
        MilitaryCountryCommand command;
        command.opcode = MCOUNTRY_TRANSFER_CASH;
        command.effective_day = effective_day;
        command.sequence = next_sequence();
        command.target_handle = static_cast<int64_t>(intent.country_a);
        command.cell = static_cast<int32_t>(intent.country_b & 0xFFFFFFFFull);
        command.aux = static_cast<int32_t>(intent.country_b >> 32u);
        command.value = intent.amount;
        if (intent.count == 1) command.domain = 1; // the whole sum or nothing
        row.authority = 1;
        row.sequence = command.sequence;
        row.receipt_pending = 1;
        pending.push_back(row);
        country.push_back(command);
        return;
    }
    case MILITARY_INTENT_TRANSFER_GOODS: {
        // Opcode 24: same receiver encoding, domain = dense good.
        if (intent.country_a == 0 || intent.country_b == 0 || intent.good < 0 ||
            intent.count <= 0)
            return;
        MilitaryCountryCommand command;
        command.opcode = MCOUNTRY_TRANSFER_GOODS;
        command.effective_day = effective_day;
        command.sequence = next_sequence();
        command.target_handle = static_cast<int64_t>(intent.country_a);
        command.cell = static_cast<int32_t>(intent.country_b & 0xFFFFFFFFull);
        command.aux = static_cast<int32_t>(intent.country_b >> 32u);
        command.domain = intent.good;
        command.value = intent.count;
        row.authority = 1;
        row.sequence = command.sequence;
        row.receipt_pending = 1;
        pending.push_back(row);
        country.push_back(command);
        return;
    }
    case MILITARY_INTENT_ANNEX_COUNTRY: {
        // Opcode 27: target_handle = victim, cell/aux = annexer slot/generation.
        if (intent.country_a == 0 || intent.country_b == 0) return;
        MilitaryCountryCommand command;
        command.opcode = MCOUNTRY_ANNEX;
        command.effective_day = effective_day;
        command.sequence = next_sequence();
        command.target_handle = static_cast<int64_t>(intent.country_a);
        command.cell = static_cast<int32_t>(intent.country_b & 0xFFFFFFFFull);
        command.aux = static_cast<int32_t>(intent.country_b >> 32u);
        row.authority = 1;
        row.sequence = command.sequence;
        row.receipt_pending = 1;
        pending.push_back(row);
        country.push_back(command);
        return;
    }
    case MILITARY_INTENT_WAR_DEVASTATION: {
        if (economy_runtime == nullptr || intent.cell < 0 || intent.reserved < 1 ||
            intent.reserved > 3 || intent.amount <= 0)
            return;
        int32_t civil_bp = 0, state_bp = 0, pop_bp = 0;
        if (!EconomyApi::unpack_war_devastation_bp(intent.count, civil_bp, state_bp, pop_bp))
            return;
        const uint32_t war_id = static_cast<uint32_t>(intent.source_id & 0x0FFFFFFFull);
        MilitaryEconomyCommand command;
        command.opcode = MECONOMY_WAR_DEVASTATION;
        command.effective_day = effective_day;
        command.sequence = next_sequence();
        command.target_handle = static_cast<int64_t>(intent.country_a); // full 64-bit attacker handle
        command.i32_0 = intent.cell;
        command.i32_1 = static_cast<int32_t>((static_cast<uint32_t>(intent.reserved) << 28) | war_id);
        command.i64_0 = intent.count;   // packed basis points
        command.i64_1 = intent.amount;  // deterministic RNG seed
        row.authority = 2;
        row.sequence = command.sequence;
        row.receipt_pending = 1;
        row.opcode = command.opcode;
        row.target_handle = command.target_handle;
        pending.push_back(row);
        economy.push_back(command);
        return;
    }
    default:
        return;
    }
}
