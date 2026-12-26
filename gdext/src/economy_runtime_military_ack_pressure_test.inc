// Regression causes and repros (run live and after EQC1 round trips):
// 1. Polling Accepted erased the only pending-ID lookup. Resubmit ACK 51 after
//    draining receipts: rejecting it wrote a terminal over its queued original,
//    cancelling cleanup and making the authority reject its own checkpoint.
// 2. Opcode alone classified ordinary ADD_POPULATION as military. Commit an
//    untagged adjustment, then try to claim a personnel ACK slot for it.
// 3. Pending-only dedup forgot consumed sources. After cleanup, submit fresh
//    ACK IDs for the same purchase and personnel sources; neither may run again.
// A full business queue used to reject cleanup after Military had already
// consumed the terminal. The second independent world reloads the queued batch.
{
    // The preceding idle-drain case ends with a single survivor. This fixture
    // starts with seven people and must debit exactly one of them.
    pop.population.write_scalar(returned_slot, 7);
    class Executor final : public EconomyPodCommandExecutor {
    public:
        E &rt;
        int trades = 0, cleanups = 0;
        explicit Executor(E &source) : rt(source) {}
        bool apply(const RuntimeEconomyPodCommand &c, std::string &why, int64_t &paid) override {
            if (c.opcode == 1) return true; // unrelated traffic occupies business slots
            if (c.opcode == E::COMMAND_MILITARY_PURCHASE_ACK) ++cleanups;
            else ++trades;
            return rt.apply_pod_command(c, why, &paid);
        }
    } executor(world_rt);
    auto pod = std::make_unique<RuntimeEconomyPodAuthority>();
    pod->set_authority_mode(RuntimeEconomyAuthorityMode::POD_ACTIVE);
    pod->attach_command_executor(&executor);
    RuntimeEconomyPodCommand buy, move;
    buy.request_id = 42; buy.opcode = E::COMMAND_MILITARY_PURCHASE;
    buy.target_cell = 0; buy.payload0 = buy.payload1 = 10; // no market: real zero fill
    move.request_id = 43; move.opcode = E::COMMAND_ADD_POPULATION;
    move.target_cell = 0; move.target_cohort = pop.handle_for_slot(returned_slot);
    move.payload0 = -1; move.payload2 = E::COMMAND_MILITARY_CONVERSION_RECEIPT;
    int64_t qty = -1, cash = -1;
    if (!expect(pod->queue_command(buy, error) && pod->queue_command(move, error) &&
            pod->commit_pending_commands() == 2 && read(43, move.opcode, 1) &&
            world_rt.military_purchase_receipt(42, qty, cash) && !qty && !cash &&
            pop.population[returned_slot] == 6, "ack_real_receipts")) return false;
    RuntimeEconomyPodCommand filler;
    filler.opcode = 1;
    for (unsigned i = 0; i < RUNTIME_ECONOMY_COMMAND_CAPACITY - world; ++i) {
        filler.request_id = 1000 + i;
        if (!pod->queue_command(filler, error)) return false;
    }
    RuntimeEconomyPodCommand ack;
    ack.opcode = E::COMMAND_MILITARY_PURCHASE_ACK;
    for (int i : {0, 1}) {
        ack.request_id = 44 + i; ack.payload0 = 42 + i;
        ack.payload1 = i ? E::COMMAND_MILITARY_CONVERSION_RECEIPT : 0;
        if (!expect(pod->queue_command(ack, error) && !pod->terminal_receipt(ack.request_id),
                    "ack_lost_at_full_business_queue")) return false;
    }
    if (world) {
        filler.request_id = 1000 + RUNTIME_ECONOMY_COMMAND_CAPACITY - 1;
        if (!expect(pod->queue_command(filler, error) && !pod->terminal_receipt(filler.request_id),
                    "ack_must_not_consume_last_business_slot")) return false;
    }
    const auto rejected = [&](RuntimeEconomyPodCommand invalid, uint64_t id) {
        invalid.request_id = id;
        if (!pod->queue_command(invalid, error)) return false;
        const auto *result = pod->terminal_receipt(id);
        return result && result->code == RuntimeEconomyCommandReceiptCode::RejectedAtAdmission;
    };
    auto wrong = ack;
    wrong.payload1 = 0;
    if (!expect(rejected(filler, 90) && rejected(ack, 91) && rejected(wrong, 92), "ack_capacity_not_transferable")) return false;
    wrong.payload0 = 9000;
    if (!expect(rejected(wrong, 93), "ack_unknown_source")) return false;
    const auto bytes = pod->encode_command_continuation();
    // EQC1: 12-byte header including count; opcode +40, payload0 +72, payload1 +80.
    const auto start = 12 + 96 * (RUNTIME_ECONOMY_COMMAND_CAPACITY - world);
    if (bytes.size() < start + 192) return false;
    const auto refuses_with = [&](size_t at, uint8_t value, const char *expected) {
        auto corrupt = bytes;
        corrupt[at] = value;
        std::string why;
        return !pod->restore_command_continuation(corrupt, why) &&
            (expected ? why == expected : !why.empty()) &&
            pod->encode_command_continuation() == bytes;
    };
    const auto refuses = [&](size_t at, uint8_t value) { return refuses_with(at, value, nullptr); };
    {
        std::string why;
        if (!expect(!pod->restore_command_continuation({}, why) &&
                why == "economy_command_continuation_empty" &&
                pod->encode_command_continuation() == bytes, "eqc1_empty_restore_refused")) return false;
    }
    // First notification mirrors purchase 42. Reject an orphan, a forged
    // eligibility kind and a consumed notification with a still-live terminal.
    const auto notification = 12 + 96 * pod->pending_command_count() + 4;
    if (bytes.size() < notification + 113 || !expect(
            refuses_with(4, 3, "economy_command_continuation_version_unsupported") &&
            refuses_with(4, 6, "economy_command_continuation_version_unsupported") &&
            refuses_with(0, 0, "economy_command_continuation_invalid") &&
            refuses(notification, 89) &&
            refuses(notification + 40, 41) && refuses(notification + 40, 0) &&
            refuses(notification + 8, 1), "ack_notification_restore_atomic")) return false;
    if (!expect(refuses_with(4, 2, "economy_command_continuation_version_unsupported") &&
            refuses(start + 40, 1) && refuses(start + 72, 43) &&
            refuses(start + 72, 99) && refuses(start + 80, 41), "ack_corrupt_restore_atomic")) return false;
    if (world) {
        pod = std::make_unique<RuntimeEconomyPodAuthority>();
        pod->set_authority_mode(RuntimeEconomyAuthorityMode::POD_ACTIVE);
        pod->attach_command_executor(&executor);
        if (!pod->restore_command_continuation(bytes, error) || pod->encode_command_continuation() != bytes) return false;
    }
    if (!expect(pod->commit_pending_commands() == RUNTIME_ECONOMY_COMMAND_CAPACITY + 2 &&
            world_rt._pending_commands.empty() && !world_rt.military_purchase_receipt(42, qty, cash) &&
            !read(43, move.opcode, 1) && pod->queue_command(move, error) && pod->queue_command(buy, error) &&
            pod->queue_command(ack, error) && !pod->commit_pending_commands() && executor.trades == 2 &&
            executor.cleanups == 2 && pop.population[returned_slot] == 6, "ack_cold_exactly_once")) return false;

    // Only replace the POD journal in the second fixture; preserve its executor.
    const auto roundtrip_ack = [&]() {
        const auto saved = pod->encode_command_continuation();
        auto restored = std::make_unique<RuntimeEconomyPodAuthority>();
        restored->set_authority_mode(RuntimeEconomyAuthorityMode::POD_ACTIVE);
        restored->attach_command_executor(&executor);
        if (saved.empty() || !restored->restore_command_continuation(saved, error) ||
                restored->encode_command_continuation() != saved) return false;
        if (world) pod = std::move(restored);
        return true;
    };
    const auto committed = [&](uint64_t id) {
        const auto *result = pod->terminal_receipt(id);
        return result && result->code == RuntimeEconomyCommandReceiptCode::Committed;
    };
    auto purchase = buy;
    purchase.request_id = 50;
    RuntimeEconomyPodCommand cleanup;
    cleanup.opcode = E::COMMAND_MILITARY_PURCHASE_ACK;
    cleanup.request_id = 51;
    cleanup.payload0 = 50;
    if (!expect(pod->queue_command(purchase, error) && pod->commit_pending_commands() == 1 &&
            committed(50) && world_rt.military_purchase_receipt(50, qty, cash) &&
            qty == 0 && cash == 0, "ack_poll_source_ready")) return false;
    RuntimeEconomyEcp2State saved_economy;
    saved_economy.envelope.last_committed_day = 1;
    std::vector<uint8_t> payload;
    binary_codec::append_le<int32_t>(payload, E::COMMAND_MILITARY_PURCHASE_RECEIPT);
    binary_codec::append_le<int64_t>(payload, 1);
    binary_codec::append_le<uint64_t>(payload, purchase.request_id);
    binary_codec::append_le<uint64_t>(payload, uint64_t{1} << 32);
    payload.resize(76, 0);
    const auto chunk = persistence_codec::make_save_chunk(persistence_codec::SAVE_SECTION_COMMANDS, 1, payload);
    saved_economy.domain_blobs[ECP2_DOMAIN_COMMANDS].assign(chunk.ptr(), chunk.ptr() + chunk.size());
    RuntimeEconomyPodAuthority::PurchaseResults fills;
    if (!expect(pod->restore_purchase_results(saved_economy, fills, error) &&
            fills.claimable.count(50) && pod->queue_command(cleanup, error) &&
            pod->restore_purchase_results(saved_economy, fills, error) && fills.claimable.empty(),
            "purchase_claim_only_before_ack")) return false;
    RuntimeEconomyPodReceipt observed;
    bool saw_accepted = false;
    while (pod->poll_receipt(observed)) {
        if (observed.request_id == 51 && observed.code == RuntimeEconomyCommandReceiptCode::Accepted)
            saw_accepted = true;
    }
    // A separate consumer still queries 42..45 below.
    pod->finish_result_consumption({42, 43, 44, 45});
    if (!expect(committed(50) && !pod->finalized(50), "ack_inflight_protects_source")) return false;
    if (!expect(saw_accepted && pod->pending_command_count() == 1 && roundtrip_ack(),
            "ack_polled_pending_roundtrip")) return false;
    if (!expect(pod->queue_command(cleanup, error) && !pod->terminal_receipt(51) &&
            pod->pending_command_count() == 1 && roundtrip_ack(), "ack_polled_replay_preserves_original")) return false;
    if (!expect(pod->commit_pending_commands() == 1 && committed(51) &&
            !world_rt.military_purchase_receipt(50, qty, cash) && executor.cleanups == 3 &&
            executor.trades == 3, "ack_polled_replay_cleans_once")) return false;

    pod->finish_result_consumption({42, 43, 44, 45});
    if (!expect(pod->finalized(50) && !pod->terminal_receipt(50) && roundtrip_ack() &&
            !pod->queue_command(purchase, error) && error == "economy_request_already_finalized" &&
            executor.trades == 3, "ack_retired_purchase_replay")) return false;
    error.clear();
    // Same opcode and valid cohort, but neither direction requests a military receipt.
    auto ordinary = move;
    ordinary.payload2 = 0;
    for (int i : {0, 1}) {
        ordinary.request_id = 52 + i;
        ordinary.payload0 = i ? -1 : 1;
        if (!expect(pod->queue_command(ordinary, error) && pod->commit_pending_commands() == 1 &&
                committed(ordinary.request_id) && pop.population[returned_slot] == 7 - i &&
                world_rt._pending_commands.empty() && roundtrip_ack(), "ack_ordinary_population_committed")) return false;
        auto invalid = ack;
        invalid.payload0 = ordinary.request_id;
        if (!expect(rejected(invalid, 54 + i) && !pod->pending_command_count() &&
                !pod->commit_pending_commands() && executor.cleanups == 3,
                "ack_ordinary_population_not_eligible")) return false;
    }
    if (!expect(roundtrip_ack() && committed(42) && committed(43) && committed(44) && committed(45),
            "ack_consumed_sources_roundtrip")) return false;
    cleanup.payload0 = 42;
    if (!expect(rejected(cleanup, 56) && rejected(ack, 57) && !pod->pending_command_count() &&
            !pod->commit_pending_commands() && executor.cleanups == 3 && executor.trades == 5 &&
            world_rt._pending_commands.empty() && pop.population[returned_slot] == 6 && roundtrip_ack(),
            "ack_consumed_sources_reject_fresh_ids")) return false;

    // Repro: apply_casualties already removed four of ten military heads. With
    // 256 business rows ahead of opcode 31/mode 1, queue_command returned true
    // but installed a rejection. The bridge folded that as zero, leaving ten
    // Economy heads. At 255 a loss instead stole the final business slot.
    // Start without terminals: an ACK allowance cannot mask a bad restore bound.
    pod = std::make_unique<RuntimeEconomyPodAuthority>();
    pod->set_authority_mode(RuntimeEconomyAuthorityMode::POD_ACTIVE);
    pod->attach_command_executor(&executor);
    constexpr int64_t formation = (int64_t{1} << 32) | 104;
    const auto loss_lane = world_rt._army_personnel.ensure(formation);
    if (!expect(loss_lane >= 0, "loss_pressure_lane_created")) return false;
    world_rt._army_personnel.population[loss_lane] = 10;
    world_rt._army_personnel.signature_id[loss_lane] = 1;
    world_rt._army_personnel.country_handle[loss_lane] = 72;
    const auto delta_before = world_rt._external_population_delta;
    const auto trades_before = executor.trades;
    const auto business = RUNTIME_ECONOMY_COMMAND_CAPACITY - world;
    for (unsigned i = 0; i < business; ++i) {
        filler.request_id = 2000 + i;
        if (!pod->queue_command(filler, error) || pod->terminal_receipt(filler.request_id)) return false;
    }
    RuntimeEconomyPodCommand loss;
    loss.request_id = 60;
    loss.opcode = E::COMMAND_ARMY_DISEMBARK;
    loss.target_cohort = formation;
    loss.target_country = -1;
    loss.target_cell = 0;
    loss.payload0 = 4;
    loss.payload1 = 1;
    loss.payload2 = E::COMMAND_MILITARY_CONVERSION_RECEIPT;
    if (!expect(pod->queue_command(loss, error) && !pod->terminal_receipt(60) &&
            pod->pending_command_count() == business + 1 && roundtrip_ack(),
            "loss_pressure_admitted_and_restorable")) return false;
    if (world) {
        filler.request_id = 2000 + business;
        if (!expect(pod->queue_command(filler, error) && !pod->terminal_receipt(filler.request_id),
                "loss_pressure_preserves_business_slot")) return false;
    }
    auto survivor = loss;
    survivor.payload1 = 0;
    auto untyped = loss;
    untyped.payload2 = 0;
    if (!expect(rejected(survivor, 61) && rejected(untyped, 62) && rejected(filler, 63) &&
            pod->pending_command_count() == RUNTIME_ECONOMY_COMMAND_CAPACITY + 1,
            "loss_pressure_no_borrowing")) return false;
    const auto queued = pod->encode_command_continuation();
    // Same EQC1 command layout as the ACK checks above. An ordinary return
    // would overflow the business quota; an untyped loss has no receipt.
    const auto loss_offset = start; // Same number of preceding business rows as in the ACK fixture.
    for (const auto field : {80, 88}) {
        if (queued.size() < loss_offset + 96) return false;
        auto invalid = queued;
        invalid[loss_offset + field] = 0;
        std::string why;
        if (!expect(!pod->restore_command_continuation(invalid, why) && !why.empty() &&
                pod->encode_command_continuation() == queued, "loss_pressure_invalid_restore_atomic")) return false;
    }
    while (pod->poll_receipt(observed)) {}
    if (!expect(pod->queue_command(loss, error) && !pod->terminal_receipt(60) && roundtrip_ack() &&
            pod->commit_pending_commands() == RUNTIME_ECONOMY_COMMAND_CAPACITY + 1 && committed(60) &&
            read(60, loss.opcode, 4) && world_rt.military_army_population(formation) == 6 &&
            world_rt._external_population_delta == delta_before - 4 && pop.population[returned_slot] == 6,
            "loss_pressure_exact_debit")) return false;
    auto loss_ack = ack;
    loss_ack.request_id = 64;
    loss_ack.payload0 = 60;
    if (!expect(pod->queue_command(loss_ack, error) && roundtrip_ack() && pod->commit_pending_commands() == 1 &&
            committed(64) && world_rt._pending_commands.empty() && roundtrip_ack() &&
            pod->queue_command(loss, error) && !pod->commit_pending_commands() && executor.trades == trades_before + 1 &&
            world_rt.military_army_population(formation) == 6 && world_rt._external_population_delta == delta_before - 4,
            "loss_pressure_ack_and_replay_once")) return false;

    // No executor in POD_ACTIVE produces a durable execution rejection.
    auto refusal_pod = std::make_unique<RuntimeEconomyPodAuthority>();
    refusal_pod->set_authority_mode(RuntimeEconomyAuthorityMode::POD_ACTIVE);
    if (!refusal_pod->queue_command(buy, error) || refusal_pod->commit_pending_commands() != 0)
        return false;
    auto cold_rejection = std::make_unique<RuntimeEconomyPodAuthority>();
    RuntimeEconomyPodAuthority::PurchaseResults results;
    if (!expect(cold_rejection->restore_command_continuation(refusal_pod->encode_command_continuation(), error) &&
            cold_rejection->pending_restore_commands().empty() &&
            cold_rejection->restore_purchase_results({}, results, error) &&
            results.rejected.size() == 1 && results.rejected.count(buy.request_id) &&
            pod->restore_purchase_results({}, results, error) && results.rejected.empty(),
            "purchase_rejection_restore_identity")) return false;
}
