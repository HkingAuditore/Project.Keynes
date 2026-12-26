// Whole-body strength for publication only: no terrain, no frontage, and
// nothing here is saved, hashed or read by settlement.
int64_t MilitaryCore::army_power(int32_t army) const {
    if (!army_live(_armies, army)) return 0;
    const int32_t owner = _armies.owner_slot[size_t(army)];
    const int64_t cohesion = cohesion_q16(_armies, size_t(army));
    CombatForce force;
    add_force(force, army_force(*this, size_t(army)), {cohesion, stat_q16(_last_digest, owner, MSTAT_ATTACK)},
        {cohesion, stat_q16(_last_digest, owner, MSTAT_DEFENSE)});
    return force_power(force);
}

MilitaryCorpsStrength MilitaryCore::corps_strength(const MilitaryCorps &row) const {
    MilitaryCorpsStrength out;
    const int32_t owner = country_slot_for_handle(row.country);
    if (owner < 0 || row.is_template || row.closing || row.quotas.size() < 2) return out;
    const int32_t unit = row.quotas[0];
    if (unit < 0 || size_t(unit) >= _catalog.units.size()) return out;
    const int64_t attack = stat_q16(_last_digest, owner, MSTAT_ATTACK);
    const int64_t defence = stat_q16(_last_digest, owner, MSTAT_DEFENSE);

    // Full: the establishment, fully equipped, rested, fed and paid.
    std::vector<std::pair<int32_t, int64_t>> wanted;
    for (size_t i = 0; i + 1 < row.mix.size(); i += 2)
        wanted.emplace_back(row.mix[i], mul_div(row.mix[i + 1], MILITARY_Q16, 10000));
    MilitaryGearEffect ideal;
    if (!wanted.empty()) ideal = gear_effect_of(owner, unit, wanted);
    const MilitaryUnitType &type = _catalog.units[size_t(unit)];
    const int64_t max_organization = type.is_default_militia ? (MILITARY_Q16 * 60 + 50) / 100
        : type.mobilized ? (MILITARY_Q16 * 80 + 50) / 100 : MILITARY_Q16;
    const int64_t best = mul_q(91751, 32768 + mul_q(32768, max_organization));
    const auto rated = [&](int64_t heads) {
        CombatForce body, sum;
        add_heads(body, *this, unit, heads, MILITARY_Q16, MILITARY_Q16, owner, wanted.empty() ? nullptr : &ideal);
        add_force(sum, body, {best, attack}, {best, defence});
        return force_power(sum);
    };

    int64_t heads = 0;
    CombatForce equipped, actual;
    for (const auto handle : row.armies) {
        int32_t army = -1;
        if (!resolve_army(handle, army)) continue;
        heads += _armies.cached_headcount[size_t(army)];
        MilitaryGearEffect gear;
        if (!row.mix.empty()) gear = gear_effect(army);
        CombatForce body;
        military_for_each_lot(*this, MILITARY_LOT_ARMY, army, [&](int32_t i) {
            add_lot(body, *this, size_t(i), owner, row.mix.empty() ? nullptr : &gear, true);
        });
        add_force(equipped, body, {best, attack}, {best, defence});
        const int64_t cohesion = cohesion_q16(_armies, size_t(army));
        add_force(actual, army_force(*this, size_t(army)), {cohesion, attack}, {cohesion, defence});
    }
    const int64_t manned = rated(heads);
    out.full = rated(row.quotas[1]);
    out.now = force_power(actual);
    out.short_heads = std::max<int64_t>(0, out.full - manned);
    out.short_gear = std::max<int64_t>(0, manned - force_power(equipped));
    out.short_condition = std::max<int64_t>(0, force_power(equipped) - out.now);
    return out;
}