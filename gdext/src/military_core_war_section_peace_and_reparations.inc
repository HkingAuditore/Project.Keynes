void MilitaryCore::run_reparations(const MilitaryWorldDigest &digest,
                                   std::vector<MilitaryIntent> &out) {
    if (_reparations.empty()) return;
    for (MilitaryReparation &row : _reparations) {
        if (row.pending_amount > 0) continue;
        const int32_t payer_slot = country_slot_for_handle(row.payer);
        const int32_t receiver_slot = country_slot_for_handle(row.receiver);
        auto *war = find_war(row.war_id);
        if (!war || war->active || payer_slot < 0 || receiver_slot < 0) {
            row.remaining = 0;
            continue;
        }
        if (row.remaining > 0 && digest.day >= row.next_day &&
            row.arrears <= kReparationArrearsMultiple * row.installment) {
            const int64_t available = size_t(payer_slot) < digest.country_cash.size()
                ? digest.country_cash[payer_slot] : 0;
            row.next_day = digest.day + kReparationPeriodDays;
            row.pending_amount = std::clamp<int64_t>(available, 0, row.installment);
            if (row.pending_amount > 0) {
                MilitaryIntent intent;
                intent.kind = MILITARY_INTENT_TRANSFER_CASH;
                intent.country_a = row.payer;
                intent.country_b = row.receiver;
                intent.amount = row.pending_amount;
                intent.source_id = row.source();
                ++war->account[row.payer == war->attacker_handle ? 0 : 1].pending;
                out.push_back(intent);
                ++_report.intents_emitted;
                continue;
            }
            row.arrears += row.installment;
            --row.remaining;
        }
        // Include the final receipt, even if no further installment is due.
        if (row.arrears <= kReparationArrearsMultiple * row.installment) continue;
        war->active = 1;
        war->ended = -1;
        for (auto &a : war->account) a.home_secured = a.claim_received = 0;
        war->start_day = digest.day;
        war->fully_occupied_since_a = war->fully_occupied_since_b = -1;
        _front_recompute = 1;
        MilitaryEvent event;
        event.day = digest.day; event.type = MILITARY_EVENT_WAR_DECLARED;
        event.war_id = war->id; event.payload_schema = 20;
        event.i0 = uint32_t(war->attacker_slot); event.i1 = uint32_t(war->defender_slot);
        event.i2 = uint32_t(war->id);
        push_event(event);
        _truces.erase(std::remove_if(_truces.begin(), _truces.end(), [&](const MilitaryTruce &t) {
            return (t.slot_a == payer_slot && t.slot_b == receiver_slot) ||
                   (t.slot_a == receiver_slot && t.slot_b == payer_slot);
        }), _truces.end());
        row.remaining = 0;
    }
    _reparations.erase(
        std::remove_if(_reparations.begin(), _reparations.end(),
                       [](const MilitaryReparation &r) { return r.remaining <= 0; }),
        _reparations.end());
}

// ================================================================ treaties

// Price previews may quote annexation before the occupation is complete.
// Signing (including a response) always requires control of the land it takes.
const char *MilitaryCore::peace_command_error(const MilitaryCommand &cmd) const {
    if (cmd.other > INT32_MAX) return "war_not_found";
    const auto *war = find_war_const(int32_t(cmd.other));
    if (!war || !war->active) return "war_not_found";
    const int32_t us = country_slot_for_handle(cmd.country);
    if (us < 0 || (us != war->attacker_slot && us != war->defender_slot)) return "not_a_belligerent";
    if (cmd.op == MCMD_PEACE_RESPOND && cmd.count != 0 && cmd.count != 1) return "peace_bad_response";
    if (!evaluate_peace(war->id, cmd.country, cmd.ints, cmd.longs).valid) return "peace_bad_terms";
    for (size_t i = 0; i < cmd.ints.size(); i += 3) {
        if (cmd.ints[i] == MPEACE_CEDE_CELL && controller_of(cmd.ints[i + 1]) != us) return "peace_cell_not_occupied";
        if (cmd.ints[i] != MPEACE_ANNEX) continue;
        const auto enemy = us == war->attacker_slot ? war->defender_slot : war->attacker_slot;
        bool found = false;
        for (int32_t cell = 0; cell < _terrain.cell_count; ++cell) {
            if (owner_of_cell(_last_digest, cell) != enemy) continue;
            if (controller_of(cell) != us) return "peace_occupation_incomplete";
            found = true;
        }
        if (!found) return "peace_occupation_incomplete";
    }
    return nullptr;
}

MilitaryPeaceEvaluation MilitaryCore::evaluate_peace(int32_t war_id, uint64_t proposer,
                                                     const std::vector<int32_t> &ints,
                                                     const std::vector<int64_t> &longs) const {
    MilitaryPeaceEvaluation evaluation;
    const MilitaryWar *war = find_war_const(war_id);
    if (war == nullptr || !war->active) {
        evaluation.reason = "war_not_found";
        return evaluation;
    }
    const int32_t proposer_slot = country_slot_for_handle(proposer);
    if (proposer_slot < 0) {
        evaluation.reason = "country_not_found";
        return evaluation;
    }
    const bool proposer_is_attacker = proposer_slot == war->attacker_slot;
    if (!proposer_is_attacker && proposer_slot != war->defender_slot) {
        evaluation.reason = "not_a_belligerent";
        return evaluation;
    }
    const int32_t receiver = proposer_is_attacker ? war->defender_slot : war->attacker_slot;
    const int64_t gap = war_score(war_id, proposer_slot) - war_score(war_id, receiver);
    int64_t price_q16 = 0, ceded_q16 = 0, land = -1;
    const size_t terms = ints.size() / 3;
    const int64_t revenue = annual_revenue_q16(receiver);
    evaluation.reason = "peace_bad_terms";
    if (ints.size() % 3 || (!longs.empty() && longs.size() != terms)) return evaluation;
    std::set<int32_t> cells, goods, singletons;
    constexpr int64_t limit = 100000000LL * MILITARY_MONEY_SCALE;
    for (size_t t = 0; t < terms; ++t) {
        const int32_t kind = ints[t * 3 + 0];
        const int32_t a = ints[t * 3 + 1];
        const int64_t amount = t < longs.size() ? longs[t] : 0;
        if (ints[t * 3 + 2] != 0 || kind < MPEACE_WHITE || kind > MPEACE_RETURN_OCCUPATION) return evaluation;
        if (kind == MPEACE_CEDE_CELL || kind == MPEACE_RETURN_OCCUPATION) {
            if (a < 0 || a >= _terrain.cell_count || amount || !cells.insert(a).second) return evaluation;
            const auto owner = owner_of_cell(_last_digest, a);
            if (kind == MPEACE_CEDE_CELL && owner != receiver) return evaluation;
            if (kind == MPEACE_RETURN_OCCUPATION && !((owner == receiver && controller_of(a) == proposer_slot) ||
                (owner == proposer_slot && controller_of(a) == receiver))) return evaluation;
        } else if (kind == MPEACE_GOODS) {
            if (a < 0 || a >= _catalog.economy_good_count || !goods.insert(a).second || amount <= 0 ||
                amount > 100000000LL * MILITARY_GOODS_SCALE ||
                goods.size() > uint32_t(INT32_MAX) - war->next_goods) return evaluation;
        } else {
            if (!singletons.insert(kind).second || (kind == MPEACE_WHITE && terms != 1)) return evaluation;
            if (kind == MPEACE_INSTALLMENTS ? (a < 1 || a > 12) : a != 0) return evaluation;
            if ((kind == MPEACE_LUMP_SUM || kind == MPEACE_INSTALLMENTS) ? (amount <= 0 || amount > limit) : amount != 0)
                return evaluation;
        }
        switch (kind) {
            case MPEACE_WHITE:
                break;
            case MPEACE_CEDE_CELL:
                if (land < 0) land = land_value_q16(receiver);
                ceded_q16 += cession_price_q16(a, receiver, land);
                break;
            case MPEACE_ANNEX:
                ceded_q16 = kWholeCountryQ16;
                break;
            case MPEACE_LUMP_SUM:
                price_q16 += revenue > 0 ? mul_div(25 * MILITARY_Q16, amount, revenue) : 0;
                break;
            case MPEACE_INSTALLMENTS: {
                const int64_t n = std::max<int64_t>(1, a);
                const int64_t per = revenue > 0 ? mul_div(25 * MILITARY_Q16, amount, revenue) : 0;
                price_q16 += mul_q(mul_div(per, n, 1), 49152);   // x0.75 deferred discount (0.75 * 65536)
                break;
            }
            case MPEACE_GOODS:
                price_q16 += revenue > 0 ? mul_div(25 * MILITARY_Q16, amount, revenue) : 0;
                break;
            case MPEACE_RETURN_OCCUPATION:
                // Peace returns every occupation that is not ceded, so naming
                // one neither costs nor pays for anything else.
                break;
            default:
                break;
        }
    }
    price_q16 += std::min(ceded_q16, kWholeCountryQ16);
    // Willingness of the receiver (sec 12.3).
    // `gap` is already Q16 (points * 65536); do not multiply by MILITARY_Q16 again!
    int64_t willing = std::max<int64_t>(0, gap / 2);
    const int64_t war_days = std::max<int64_t>(0, _last_day - war->start_day);
    const int64_t fatigue_q16 = clamp64(mul_div(32768, war_days - kTruceDays, 730), 0, 32768);
    willing = mul_div(willing, MILITARY_Q16 + fatigue_q16 / 2, MILITARY_Q16);
    const int64_t proposer_power = country_power(proposer_slot);
    const int64_t receiver_power = country_power(receiver);
    if (receiver_power > 0 && receiver_power * 2 < proposer_power) willing += 10 * MILITARY_Q16;
    const int64_t occupied_since =
        receiver == war->attacker_slot ? war->fully_occupied_since_a : war->fully_occupied_since_b;
    if (occupied_since >= 0) {
        willing += 60 * MILITARY_Q16;
        willing += ((_last_day - occupied_since) / 30) * 10 * MILITARY_Q16;
    }
    evaluation.valid = true;
    evaluation.price_q16 = (int32_t)clamp64(price_q16, 0, 400 * MILITARY_Q16);
    evaluation.willing_q16 = (int32_t)clamp64(willing, 0, 400 * MILITARY_Q16);
    evaluation.gap_q16 = (int32_t)clamp64(gap, -200 * MILITARY_Q16, 200 * MILITARY_Q16);
    // Acceptance band compares receiver willingness against the demanded term price:
    //   2 (high) = willing >= price (will accept)
    //   1 (mid)  = within 15 points of accepting
    //   0 (low)  = far short of term price
    const int64_t margin_q16 = (int64_t)evaluation.willing_q16 - (int64_t)evaluation.price_q16;
    if (margin_q16 >= 0) {
        evaluation.acceptance_band = 2;
    } else if (margin_q16 >= -15 * MILITARY_Q16) {
        evaluation.acceptance_band = 1;
    } else {
        evaluation.acceptance_band = 0;
    }
    evaluation.reason = "ok";
    return evaluation;
}

void MilitaryCore::execute_treaty(MilitaryWar &war, const std::vector<int32_t> &ints,
                                  const std::vector<int64_t> &longs, int32_t proposer_slot,
                                  int64_t day, std::vector<MilitaryIntent> &out) {
    // sec 12.4: one atomic batch for every term.
    const bool proposer_is_attacker = proposer_slot == war.attacker_slot;
    // Responses may reach execution after the offer was evaluated. Check
    // capacity before applying any clause, not halfway through the batch.
    size_t goods_count = 0;
    for (size_t i = 0; i < ints.size(); i += 3) goods_count += ints[i] == MPEACE_GOODS;
    if (goods_count > uint32_t(INT32_MAX) - war.next_goods) return;
    const auto begin = out.size();
    auto &liability = war.account[proposer_is_attacker ? 1 : 0];
    // The proposer demands the terms (gains); the other side accepts and pays.
    const int32_t receiver = proposer_slot;
    const int32_t payer = proposer_is_attacker ? war.defender_slot : war.attacker_slot;
    const uint64_t receiver_handle = country_handle_for_slot(receiver);
    const uint64_t payer_handle = country_handle_for_slot(payer);
    const auto bilateral_occupation = [&](int32_t cell) {
        if (cell < 0 || cell >= _terrain.cell_count) return false;
        const int32_t controller = controller_of(cell);
        const int32_t owner = owner_of_cell(_last_digest, cell);
        return (owner == payer && controller == receiver) || (owner == receiver && controller == payer);
    };
    std::vector<int32_t> ceded;
    const size_t terms = ints.size() / 3;
    bool annex = false;
    int64_t payout = 0;
    for (size_t t = 0; t < terms; ++t) {
        const int32_t kind = ints[t * 3 + 0];
        const int32_t a = ints[t * 3 + 1];
        const int64_t amount = t < longs.size() ? longs[t] : 0;
        switch (kind) {
            case MPEACE_CEDE_CELL:
                if (a >= 0) ceded.push_back(a);
                break;
            case MPEACE_ANNEX:
                annex = true;
                break;
            case MPEACE_LUMP_SUM:
                payout += amount;
                break;
            case MPEACE_INSTALLMENTS: {
                MilitaryReparation row;
                row.payer = payer_handle;
                row.receiver = receiver_handle;
                row.installment = amount;
                row.remaining = std::max<int32_t>(1, a);
                row.next_day = day + kReparationPeriodDays;
                row.war_id = war.id;
                MilitaryCampaignAccount::credit(liability.promised, amount * row.remaining);
                _reparations.push_back(row);
                break;
            }
            case MPEACE_GOODS: {
                MilitaryIntent goods;
                goods.kind = MILITARY_INTENT_TRANSFER_GOODS;
                goods.good = a;
                goods.country_a = payer_handle;
                goods.country_b = receiver_handle;
                goods.count = amount;
                const uint32_t serial = war.next_goods++;
                goods.source_id = war.goods_source(serial);
                war.goods_due.emplace(serial, MilitaryWar::GoodsDue{a, amount, uint8_t(proposer_is_attacker ? 1 : 0)});
                out.push_back(goods);
                break;
            }
            case MPEACE_RETURN_OCCUPATION:
                if (bilateral_occupation(a)) clear_controller(a);
                break;
            default:
                break;
        }
    }
    // A country cannot remain active with zero territory in PKCN. Check
    // actual ownership, not the number of clauses (duplicates are possible).
    if (!annex && !ceded.empty()) {
        auto unique = ceded;
        std::sort(unique.begin(), unique.end());
        bool found = false, retains_land = false;
        for (int32_t cell = 0; cell < _terrain.cell_count; ++cell) {
            if (owner_of_cell(_last_digest, cell) != payer) continue;
            found = true;
            if (!std::binary_search(unique.begin(), unique.end(), cell)) {
                retains_land = true;
                break;
            }
        }
        annex = found && !retains_land;
    }
    for (int32_t cell : ceded) {
        MilitaryIntent intent;
        intent.kind = MILITARY_INTENT_TRANSFER_TERRITORY;
        intent.cell = cell;
        intent.country_a = payer_handle;
        intent.country_b = receiver_handle;
        intent.count = 1;   // cession
        out.push_back(intent);
    }
    if (payout > 0) {
        MilitaryIntent cash;
        cash.kind = MILITARY_INTENT_TRANSFER_CASH;
        cash.country_a = payer_handle;
        cash.country_b = receiver_handle;
        cash.amount = payout;
        out.push_back(cash);
    }
    if (annex) {
        MilitaryIntent intent;
        intent.kind = MILITARY_INTENT_ANNEX_COUNTRY;
        intent.country_a = payer_handle;
        intent.country_b = receiver_handle;
        out.push_back(intent);
    }
    MilitaryCampaignAccount::credit(liability.promised, payout);
    for (size_t i = begin; i < out.size(); ++i) {
        if (out[i].kind != MILITARY_INTENT_TRANSFER_GOODS) out[i].source_id = war.id;
        ++liability.pending;
    }
    // Freeze the home objective at peace. An unrelated occupier is not
    // displaced by a bilateral treaty; later wars cannot rewrite this result.
    bool owned[2] = {}, occupied[2] = {};
    // Return the occupation of every cell that was not ceded (sec 12.4.4).
    for (int32_t cell = 0; cell < _terrain.cell_count; ++cell) {
        if (bilateral_occupation(cell)) clear_controller(cell);
        const auto owner = owner_of_cell(_last_digest, cell);
        if (owner != receiver && owner != payer) continue;
        const int side = owner == war.attacker_slot ? 0 : 1;
        owned[side] = true;
        const auto controller = controller_of(cell);
        if (controller >= 0 && controller != owner) occupied[side] = true;
    }
    for (int side : {0, 1}) war.account[side].home_secured = owned[side] && !occupied[side];
    war.repatriate = true;
    war.territory_pending = int32_t(ceded.size()) + int(annex);
    // Peace: truce 365 days, every engagement of this war closes (sec 11.1).
    MilitaryTruce truce;
    truce.slot_a = war.attacker_slot;
    truce.slot_b = war.defender_slot;
    truce.until_day = day + kTruceDays;
    _truces.push_back(truce);
    _front_recompute = 1;
    const int32_t war_id = war.id;
    for (MilitaryWar &row : _wars) {
        if (row.id == war_id) row.finish(day);
    }
    for (size_t i = 0; i < _engagements.size(); ++i) {
        if (_engagements[i].war_id == war_id) close_engagement((int32_t)i);
    }
    MilitaryEvent event;
    event.day = day;
    event.type = MILITARY_EVENT_WAR_ENDED;
    event.war_id = war_id;
    event.payload_schema = 20;
    event.cell = -1;
    event.i0 = (uint64_t)(uint32_t)(annex ? 2 : 1);
    event.i1 = (uint64_t)(uint32_t)ceded.size();
    event.i2 = (uint64_t)(uint32_t)war_id;
    event.value = payout;
    push_event(event);
    if (annex) {
        const int32_t victim = payer;
        MilitaryEvent annexed;
        annexed.day = day;
        annexed.type = MILITARY_EVENT_COUNTRY_ANNEXED;
        annexed.payload_schema = 23;
        annexed.i0 = payer_handle;
        annexed.i1 = receiver_handle;
        annexed.i2 = (uint64_t)(uint32_t)ceded.size();
        push_event(annexed);
        // Every other war of the victim ends; its reparations are void (sec 12.5).
        for (MilitaryWar &row : _wars) {
            if (!row.active) continue;
            if (row.attacker_slot != victim && row.defender_slot != victim) continue;
            row.finish(day);
            for (size_t i = 0; i < _engagements.size(); ++i) {
                if (_engagements[i].war_id == row.id) close_engagement((int32_t)i);
            }
        }
        // Clear occupations involving the annexed country from those closed wars.
        for (int32_t cell = 0; cell < int32_t(_cell_controller.size()); ++cell) {
            const int32_t ctrl = _cell_controller[(size_t)cell];
            if (ctrl < 0) continue;
            const int32_t owner = owner_of_cell(_last_digest, cell);
            if (ctrl == victim || owner == victim) clear_controller(cell);
        }
        _reparations.erase(std::remove_if(_reparations.begin(), _reparations.end(),
                                          [payer_handle](const MilitaryReparation &r) {
                                              return r.payer == payer_handle;
                                          }),
                           _reparations.end());
    }
    _report.intents_emitted += (int32_t)out.size();
    on_peace_signed_diplomacy(war, annex, day);
}
