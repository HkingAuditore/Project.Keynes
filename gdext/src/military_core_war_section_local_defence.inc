// Shared by tactical engagements, front settlement and the published forecast.
int32_t local_defence_rate(const MilitaryCore &core, const MilitaryWorldDigest &digest, int32_t controller) {
    int32_t era = 0;
    if (controller >= 0 && (size_t)controller < digest.country_era.size()) {
        era = digest.country_era[(size_t)controller];
    }
    int32_t best_defence_q16 = MILITARY_Q16;
    for (const MilitaryUnitType &type : core.catalog().units) {
        if (type.unit_class != (uint8_t)MILITARY_CLASS_LINE) continue;
        if (type.era_index > era) continue;
        if (type.defense_q16 > best_defence_q16) best_defence_q16 = type.defense_q16;
    }
    for (const MilitaryGear &gear : core.catalog().gear) {
        if (gear.slot != MILITARY_GEAR_WEAPON || gear.gun || gear.era > era) continue;
        if (gear.defense_q16 > best_defence_q16) best_defence_q16 = gear.defense_q16;
    }
    return best_defence_q16;
}

int64_t local_defence(const MilitaryCore &core, const MilitaryWorldDigest &digest, int32_t cell, int32_t best_defence_q16 = 0) {
    int64_t population = 0;
    if ((size_t)cell < digest.cell_population.size()) population = digest.cell_population[(size_t)cell];
    // Resident soldiers are already assigned to the military ledger. They
    // cannot double as civilian resistance while awaiting deployment.
    if (population > 0 && size_t(cell) < digest.cell_soldiers.size())
        population -= std::max<int64_t>(0,digest.cell_soldiers[cell]);
    if (population <= 0) return 0;
    const int32_t controller = effective_controller(core, digest, cell);
    if (!best_defence_q16) best_defence_q16 = local_defence_rate(core,digest,controller);
    // Local resistance and deployed strength must use the same Q16 scale.
    const int64_t base = combat_mul_div(population, int64_t(kLocalDefenceBp) * MILITARY_Q16, 10000);
    // v5: 民兵训练与筑城科技此前对城防毫无影响（两个 stat 从未被读取）。
    // 现在按控制国的 MSTAT_MILITIA / MSTAT_FORTIFICATION 各乘一次；
    // 没有相关科技时 stat_q16 返回 1.0，行为与改造前一致。
    const int32_t militia_q16 =
        (controller >= 0) ? stat_q16(digest, controller, MSTAT_MILITIA) : MILITARY_Q16;
    const int32_t fort_stat_q16 =
        (controller >= 0) ? stat_q16(digest, controller, MSTAT_FORTIFICATION) : MILITARY_Q16;
    return mul_q(mul_q(mul_q(mul_q(base, best_defence_q16), fort_q16(core, cell)),
                       militia_q16),
                 fort_stat_q16);
}
