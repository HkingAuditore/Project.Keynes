namespace {
// A signed peace can strand a formation more than one tile inside territory
// whose control just reverted. Only the automatic journey home may traverse
// that same signatory's contiguous land. Never grant ordinary transit rights.
int32_t withdrawal_partner(const MilitaryCore &core, int32_t slot, int32_t target,
                           const MilitaryWorldDigest &d) {
    const auto &a = core._armies;
    const int32_t us = a.owner_slot[slot], from = a.cell[slot];
    if (size_t(from) >= d.cell_owner_slot.size() || size_t(target) >= d.cell_owner_slot.size() ||
        d.cell_owner_slot[target] != us || (core.controller_of(target) >= 0 && core.controller_of(target) != us)) return -1;
    const auto partner = d.cell_owner_slot[from];
    if (partner < 0 || partner == us || core.at_war(us, partner)) return -1;
    // Allow smooth withdrawal during post-war truce or the 90-day open-borders revocation window.
    if (!core.truce_active(us, partner, d.day) &&
        !core.open_borders_withdrawal_active(us, partner, d.day)) return -1;
    const auto handle = core.army_handle(slot);
    for (const auto &group : core._corps) {
        if (!group.recalling || group.front || group.country != core.country_handle_for_slot(us)) continue;
        if (std::find(group.armies.begin(), group.armies.end(), handle) != group.armies.end()) return partner;
    }
    return -1;
}

bool withdrawal_step(const MilitaryCore &core, int32_t from, int32_t to, int32_t partner,
                     const MilitaryWorldDigest &d) {
    if (partner < 0) return false;
    for (const auto cell : {from, to}) {
        if (size_t(cell) >= d.cell_owner_slot.size() || d.cell_owner_slot[cell] != partner ||
            core._terrain.is_water[cell]) return false;
        const auto ctrl = core.controller_of(cell);
        if (ctrl >= 0 && ctrl != partner) return false;
    }
    return true;
}
} // namespace
