// Local posts require a corps quota, whereas regular corps draw on trained lots.
// Seal only the establishment: personnel must still settle through Economy.
bool decide_local_muster(MilitaryCore &core, const MilitaryWorldDigest &d, const AiScratch &s,
                         int slot, uint64_t handle, bool fighting, int64_t budget) {
    const auto cost = core._policies[slot].per_soldier_cost;
    if (cost <= 0 || budget / cost < 2 || core.country_soldiers(slot)) return false;
    const int32_t militia = core._catalog.militia_unit;
    if (militia < 0 || size_t(militia) >= core._catalog.units.size() ||
        !unlocked(d, slot, core._catalog.units[size_t(militia)].unlock_bit)) return false;
    for (const auto &group : core._corps)
        if (group.country == handle && !group.closing && !group.is_template) return false;
    for (const auto &cmd : core._pending)
        if (cmd.country == handle && cmd.op == MCMD_CORPS_CREATE) return false;
    const auto raw_cap = mul_div(s.owned_pop[slot], fighting ? kPopCapWarBp : kPopCapPeaceBp, 10000);
    const auto cap = s.owned_pop[slot] >= 40 ? std::max<int64_t>(raw_cap, 3) : raw_cap;
    const auto heads = std::min({budget / cost, cap, core.local_muster_capacity(d, slot)});
    if (heads < 2) return false;
    MilitaryCommand cmd;
    cmd.op = MCMD_CORPS_CREATE;
    cmd.count = 1;
    cmd.ints = {militia, int32_t(heads - 1)}; // leave one resident guard
    return ai_submit(core, handle, std::move(cmd));
}
