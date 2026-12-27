// Inside EconomyTargetSelectorTests::run_personnel_receipts (friend fixture).
// Two requests both see the same two ethnicities before structural settlement.
// Neither the planned count nor the final lane balance is a valid receipt.
using E = NativeEconomyRuntime;
auto fixture = std::make_unique<E>();
auto &world_rt = *fixture;
world_rt._cell_count = 1;
// Embark converts each source ethnicity to its soldier identity.
world_rt._profession_ids = {"unemployed", "soldier"};
world_rt._unemployed_profession_id = 0;
world_rt._signatures.resize(4);
world_rt._ethnicity_ids = std::vector<std::string>{"first", "second"};
world_rt._signature_by_profession_ethnicity = {0, 1, 2, 3};
auto &pop = world_rt.population_store();
pop.clear(1);
for (int i = 0; i < 2; ++i) {
    world_rt._signatures[i].profession_id = 0;
    world_rt._signatures[i].ethnicity_id = i;
    world_rt._signatures[i + 2].profession_id = 1;
    world_rt._signatures[i + 2].ethnicity_id = i;
    const int slot = pop.allocate_slot(0, i);
    if (!expect(slot >= 0, "personnel_test_slot")) return false;
    pop.population.write_scalar(slot, i ? 4 : 2);
    pop.funds.write_scalar(slot, i ? 41 : 20);
}
world_rt._epoch_active = true;
world_rt._sample_day = 3;
world_rt._last_committed_day = 2;
RuntimeEconomyPodCommand order;
order.opcode = E::COMMAND_ARMY_EMBARK;
order.payload2 = E::COMMAND_MILITARY_CONVERSION_RECEIPT;
order.target_cell = 0;
order.target_cohort = 101;
order.payload0 = 5;
int64_t heads = -1;
const auto read = [&](int64_t id, int32_t opcode, int64_t count) {
    return world_rt.military_personnel_receipt(id, opcode, heads) && heads == count;
};
for (int id = 1; id <= 3; ++id) {
    order.request_id = id;
    if (!world_rt.apply_pod_command(order, error)) return false;
}
if (!expect(world_rt._structural_commands.size() == 6, "personnel_multisource_plan")) return false;
// Interleave by source signature, exactly as the structural sort does.
for (int index : {0, 2, 4, 1, 3, 5}) {
    if (!world_rt.commit_structural(world_rt._structural_commands[index], error)) return false;
    if (!expect(!world_rt.military_personnel_receipt(1, order.opcode, heads),
                "personnel_unpublished_epoch_hidden")) return false;
}
world_rt._structural_commands.clear();
world_rt._epoch_active = false;
world_rt._last_committed_day = 3;
if (!expect(read(1, order.opcode, 5) && read(2, order.opcode, 1) && read(3, order.opcode, 0) &&
            !world_rt.military_personnel_receipt(1, E::COMMAND_ARMY_DISEMBARK, heads),
            "personnel_exact_partial_zero_typed")) return false;
if (!expect(world_rt.military_army_population(101) == 6 && world_rt.military_army_funds(101) == 61,
            "personnel_embark_cash_and_heads")) return false;
const auto embarked = world_rt._army_personnel.find(101);
if (!expect(embarked >= 0 && world_rt._army_personnel.signature_id[embarked] == 2 &&
            world_rt._army_personnel.profession_id[embarked] == 1, "personnel_embark_identity")) return false;
order.request_id = 4;
order.opcode = E::COMMAND_ARMY_SPLIT_LANES;
order.payload0 = 3;
order.payload1 = 102;
if (!world_rt.apply_pod_command(order, error) || !expect(read(4, order.opcode, 3), "personnel_split_actual")) return false;
const auto src = world_rt._army_personnel.find(101), dst = world_rt._army_personnel.find(102);
if (!expect(src >= 0 && dst >= 0 && world_rt.military_army_population(101) == 3 &&
            world_rt.military_army_population(102) == 3 && world_rt.military_army_funds(101) == 31 &&
            world_rt.military_army_funds(102) == 30 && world_rt._army_personnel.cell[src] == 0 &&
            world_rt._army_personnel.cell[dst] == 0 &&
            world_rt._army_personnel.country_handle[src] == world_rt._army_personnel.country_handle[dst],
            "personnel_split_retains_remainder_and_owner")) return false;
order.request_id = 5;
order.opcode = E::COMMAND_ARMY_MERGE_LANES;
order.payload0 = 1;
if (!world_rt.apply_pod_command(order, error) || !expect(read(5, order.opcode, 3), "personnel_merge_actual")) return false;
order.request_id = 6;
order.opcode = E::COMMAND_ARMY_DISEMBARK;
order.target_cohort = 102;
order.payload0 = 10;
order.payload1 = 0;
if (!world_rt.apply_pod_command(order, error) || !expect(read(6, order.opcode, 6), "personnel_return_actual")) return false;
const int32_t returned_slot = pop.find_signature(0, 0);
if (!expect(returned_slot >= 0 && pop.population[returned_slot] == 6 && pop.funds[returned_slot] == 61, "personnel_return_population")) return false;
order.opcode = E::COMMAND_ADD_POPULATION;
order.target_cohort = pop.handle_for_slot(returned_slot);
order.payload0 = -4;
for (int id = 7; id <= 8; ++id) {
    order.request_id = id;
    if (!world_rt.apply_pod_command(order, error) ||
        !expect(read(id, order.opcode, id == 7 ? 4 : 2), "personnel_loss_capped_by_survivors")) return false;
}
// Unrelated garrison at the encounter cell. No formation death may
// create or decrement that cohort, including the last person in the lane.
const auto lane = world_rt._army_personnel.ensure(103);
world_rt._army_personnel.population[lane] = 5;
world_rt._army_personnel.signature_id[lane] = 1;
world_rt._army_personnel.country_handle[lane] = 72;
world_rt._army_personnel.funds[lane] = 29;
pop.population.write_scalar(returned_slot, 7);
const auto before_losses = world_rt._external_population_delta;
order.opcode = E::COMMAND_ARMY_DISEMBARK;
order.target_cohort = 103;
order.target_country = -1;
order.payload1 = 1;
order.payload0 = 2;
order.request_id = 9;
if (!world_rt.apply_pod_command(order, error) || !expect(read(9, order.opcode, 2) &&
    world_rt.military_army_population(103) == 3 && world_rt.military_army_funds(103) == 29 &&
    pop.population[returned_slot] == 7 && pop.find_signature(0, 1) < 0,
    "formation_loss_does_not_disembark_or_touch_garrison")) return false;
RuntimeEconomyAssetRequest estate;
estate.target_slot = -1;
estate.operation = RuntimeEconomyAssetOperation::CASH_FROM_COHORT;
estate.target_handle = 103;
estate.country_handle = 73;
estate.requested_cash = estate.requested_quantity = 29;
std::string refused;
if (!expect(!world_rt.apply_peer_asset_side_effects(estate, refused) && world_rt.military_army_funds(103) == 29,
            "estate_wrong_country_rejected")) return false;
estate.country_handle = 72;
estate.requested_cash = estate.requested_quantity = 28;
if (!expect(!world_rt.apply_peer_asset_side_effects(estate, refused) && world_rt.military_army_funds(103) == 29,
            "estate_wrong_amount_rejected")) return false;
estate.requested_quantity = 29;
if (!expect(!world_rt.apply_peer_asset_side_effects(estate, refused) && world_rt.military_army_funds(103) == 29,
            "estate_cash_mismatch_rejected")) return false;
estate.requested_cash = 29;
estate.target_slot = -2;
if (!expect(!world_rt.apply_peer_asset_side_effects(estate, refused) && world_rt.military_army_funds(103) == 29,
            "estate_invalid_slot_rejected")) return false;
estate.target_slot = -1;
if (!world_rt.apply_peer_asset_side_effects(estate, error) || !expect(world_rt.military_army_funds(103) == 0 &&
    !world_rt.apply_peer_asset_side_effects(estate, refused), "estate_debited_once")) return false;
order.payload0 = 8;
for (int id = 10; id <= 11; ++id) {
    order.request_id = id;
    if (!world_rt.apply_pod_command(order, error) || !expect(read(id, order.opcode, id == 10 ? 3 : 0) &&
        world_rt._army_personnel.find(103) < 0 && world_rt._external_population_delta == before_losses - 5 &&
        pop.population[returned_slot] == 7 && pop.funds[returned_slot] == 61 && pop.find_signature(0, 1) < 0,
        "formation_loss_capped_and_stale_generation_zero")) return false;
}
order.opcode = E::COMMAND_MILITARY_PURCHASE_ACK;
order.payload1 = E::COMMAND_MILITARY_CONVERSION_RECEIPT;
for (int id = 1; id <= 11; ++id) {
    order.payload0 = id;
    if (!world_rt.apply_pod_command(order, error)) return false;
}
if (!expect(world_rt._pending_commands.empty(), "personnel_receipts_acknowledged")) return false;
// Idle drain queues STRUCTURAL_REMOVE_EMPTY on an active slot; a subsequent
// idle survivor disembark reuses that slot before the next epoch's
// STRUCTURAL_COMMIT runs. Releasing a refilled slot would delete living people.
world_rt._epoch_active = false;
world_rt._opening_audit_force_full = false;
world_rt._structural_commands.clear();
{
    RuntimeEconomyPodCommand drain;
    drain.request_id = 12;
    drain.opcode = E::COMMAND_ADD_POPULATION;
    drain.target_cohort = pop.handle_for_slot(returned_slot);
    drain.payload0 = -pop.population[returned_slot];
    if (!world_rt.apply_pod_command(drain, error) ||
        !expect(pop.population[returned_slot] == 0 && world_rt._opening_audit_force_full &&
                world_rt._structural_commands.size() == 1 &&
                world_rt._structural_commands.front().opcode == E::STRUCTURAL_REMOVE_EMPTY &&
                world_rt._structural_commands.front().source_slot == returned_slot,
                "idle_drain_queues_remove_empty_and_forces_opening_audit")) return false;
    const int32_t survivor_row = world_rt._army_personnel.ensure(104);
    world_rt._army_personnel.cell[survivor_row] = 0;
    world_rt._army_personnel.signature_id[survivor_row] = 0;
    world_rt._army_personnel.population[survivor_row] = 1;
    world_rt._army_personnel.funds[survivor_row] = 13;
    RuntimeEconomyPodCommand disembark;
    disembark.request_id = 13;
    disembark.opcode = E::COMMAND_ARMY_DISEMBARK;
    disembark.target_cohort = 104;
    disembark.target_cell = 0;
    disembark.target_country = 0;
    disembark.payload0 = 1;
    disembark.payload1 = 0;
    if (!world_rt.apply_pod_command(disembark, error) ||
        !expect(pop.active[returned_slot] != 0 && pop.population[returned_slot] == 1 &&
                pop.funds[returned_slot] == 74,
                "idle_disembark_refills_drained_slot")) return false;
    const auto stale_remove = world_rt._structural_commands.front();
    world_rt._structural_commands.clear();
    if (!world_rt.commit_structural(stale_remove, error) ||
        !expect(pop.active[returned_slot] != 0 && pop.population[returned_slot] == 1 &&
                pop.funds[returned_slot] == 74,
                "remove_empty_skips_refilled_living_slot")) return false;
}
