bool read_corps(Reader &r, MilitaryCore &tmp) {
    if (r.u32() != kCorpsSchema) return false;
    std::set<uint64_t> lanes;
    tmp._next_corps_id = r.u64();
    const uint32_t count = r.u32();
    if (!tmp._next_corps_id || tmp._next_corps_id > INT64_MAX || count > 65536 ||
        count > r.section_remaining() / 63) return false;
    std::vector<uint8_t> assigned(tmp._armies.active.size(), 0);
    uint64_t last = 0;
    for (uint32_t i = 0; i < count; ++i) {
        MilitaryCorps row;
        row.id = r.u64(); row.country = r.u64(); row.front = r.u64();
        row.is_template = r.u8(); row.priority = r.u8(); row.rally_cell = r.i32();
        if (row.rally_cell < -1 || row.rally_cell >= tmp._terrain.cell_count ||
            (row.is_template && row.rally_cell != -1)) return false;
        const int32_t owner = tmp.country_slot_for_handle(row.country);
        if (row.id <= last || row.id >= tmp._next_corps_id || owner < 0 ||
            row.is_template > 1 || row.priority > 2 || (row.is_template && row.front)) return false;
        last = row.id;
        const auto chars = r.u32();
        if (chars > 48) return false;
        for (uint32_t n = 0; n < chars; ++n) {
            const int32_t c = r.i32();
            if (c < 32 || c > 0x10ffff || (c >= 0xd800 && c <= 0xdfff)) return false;
            row.name.push_back(c);
        }
        const auto quotas = r.u32();
        if (quotas % 2 || quotas > 2 * tmp._catalog.units.size()) return false;
        int32_t previous = -1;
        for (uint32_t n = 0; n < quotas; n += 2) {
            const int32_t unit = r.i32(), heads = r.i32();
            if (unit <= previous || size_t(unit) >= tmp._catalog.units.size() || heads <= 0) return false;
            row.quotas.push_back(unit); row.quotas.push_back(heads);
            previous = unit;
        }
        const auto shares = r.u32();
        if (shares % 2 || shares > 2 * tmp._catalog.gear.size()) return false;
        int32_t previous_gear = -1;
        for (uint32_t n = 0; n < shares; n += 2) {
            const int32_t gear = r.i32(), bp = r.i32();
            if (gear <= previous_gear || size_t(gear) >= tmp._catalog.gear.size() || bp <= 0 || bp > 10000)
                return false;
            row.mix.push_back(gear); row.mix.push_back(bp);
            previous_gear = gear;
        }
        for (auto *list : {&row.armies, &row.incoming}) {
            const auto members = r.u32();
            if (members > assigned.size() || (row.is_template && members)) return false;
            for (uint32_t n = 0; n < members; ++n) {
                const uint64_t handle = r.u64();
                int32_t slot = -1;
                if (!tmp.resolve_army(handle, slot) || assigned[slot] ||
                    tmp._armies.owner_slot[slot] != owner) return false;
                assigned[slot] = 1;
                list->push_back(handle);
            }
        }
        const auto closing = r.u8();
        const auto recalling = r.u8();
        row.opening = r.i64();
        row.assigned_war = r.i32();
        const auto locked = r.u8();
        if (locked > 1 || row.assigned_war < 0 || (locked && (!row.assigned_war || !row.front)) ||
            (row.assigned_war && (closing || recalling || row.is_template ||
                (row.opening && row.opening >> 32 != row.assigned_war)))) return false;
        row.manual_front = locked != 0;
        const auto activity = r.u8();
        if (recalling > 1 || activity > CORPS_HOME_UNAVAILABLE || (row.is_template && activity) ||
            (recalling && (closing || row.front || row.is_template)) ||
            (row.opening && (recalling || closing || row.front || row.is_template || (row.opening >> 32) <= 0 ||
                (row.opening & 0xffffffff) >= tmp._terrain.cell_count))) return false;
        row.recalling = recalling != 0;
        row.activity = CorpsActivity(activity);
        row.resume_q16 = r.i32();
        if (row.resume_q16 != 0 && row.resume_q16 != MILITARY_Q16 / 4 && row.resume_q16 != MILITARY_Q16 * 3 / 4)
            return false;
        bool blocked = false;
        for (auto &factor : row.blocked_q16) {
            factor = r.i32();
            if (factor < -1 || factor >= row.resume_q16) return false;
            blocked |= factor >= 0;
        }
        if (blocked != (row.resume_q16 != 0) || (row.is_template && blocked) ||
            (row.activity == CORPS_RECOVERING && !blocked)) return false;
        const auto samples = r.u32();
        if (samples > 30 || (row.is_template && samples)) return false;
        for (uint32_t n = 0; n < samples; ++n) {
            MilitaryCorps::Day entry{r.i64(), r.i64(), r.i64(), r.i64()};
            if (!r.ok() || entry.day < 0 || entry.day > tmp._last_day || tmp._last_day - entry.day >= 30 ||
                (n && entry.day <= row.history.back().day) || entry.joined < 0 || entry.lost < 0 ||
                entry.payroll < 0 || (!entry.joined && !entry.lost && !entry.payroll)) return false;
            row.history.push_back(entry);
        }
        const auto returning = r.u32();
        if (closing > 1 || (closing && (row.is_template || !row.quotas.empty() || row.front)) ||
            returning > row.armies.size() + row.incoming.size()) return false;
        row.closing = closing != 0;
        for (uint32_t n = 0; n < returning; ++n) {
            MilitaryCorpsReturn move{r.u64(), r.i32(), r.i64()};
            int32_t slot = -1;
            if (!tmp.resolve_army(move.army, slot) || assigned[slot] != 1 || move.count <= 0 ||
                move.cell < 0 || move.cell >= tmp._terrain.cell_count || tmp.army_lane_pending(slot) ||
                (std::find(row.armies.begin(), row.armies.end(), move.army) == row.armies.end() &&
                 std::find(row.incoming.begin(), row.incoming.end(), move.army) == row.incoming.end())) return false;
            assigned[slot] = 2;
            row.returns.push_back(move);
        }
        {
            row.regrouping = r.u32();
            if (row.regrouping > row.incoming.size()) return false;
            const auto moves = r.u32();
            if (row.armies.size() > 1 || (row.is_template && moves) || moves > kMaxRows || moves > r.section_remaining() / 49) return false;
            for (uint32_t k = 0; k < moves; ++k) {
                MilitaryTransfer m;
                m.lane = r.u64(); m.course = r.u64(); m.heads = r.i64(); m.origin = r.i32(); m.cell = r.i32(); m.unit = r.i32();
                m.kit = r.i32(); m.condition = r.i32(); m.quality = r.i16(); m.equipment = r.u16();
                m.phase = r.u8(); m.credit = r.i32();
                const auto length = r.u32();
                const auto valid = [&](int cell) { return cell >= 0 && cell < tmp._terrain.cell_count; };
                if (!r.ok() || uint32_t(m.lane) != UINT32_MAX || !(m.lane >> 32) || m.lane > INT64_MAX ||
                    (m.lane >> 32) >= tmp._next_id || !lanes.insert(m.lane).second || m.heads <= 0 || m.heads > INT32_MAX ||
                    !valid(m.cell) || !valid(m.origin) || size_t(m.unit) >= tmp._catalog.units.size() ||
                    m.kit < 0 || m.kit > MILITARY_Q16 || m.condition < 0 || m.condition > MILITARY_Q16 ||
                    (m.course && (m.phase != MilitaryTransfer::BOARDING || m.course >= tmp._next_id)) ||
                    m.phase > MilitaryTransfer::RETURNING || (m.phase == MilitaryTransfer::RETURNING && (!row.closing || length)) ||
                    (m.phase == MilitaryTransfer::BOARDING && (m.cell != m.origin || m.credit)) ||
                    m.credit < 0 || m.credit > 32 * MILITARY_Q16 || length > r.section_remaining() / 4 ||
                    length > uint32_t(tmp._terrain.cell_count)) return false;
                int previous_cell = m.cell;
                for (uint32_t j = 0; j < length; ++j) {
                    const int cell = r.i32();
                    if (tmp._terrain.neighbors.size() < (size_t(previous_cell) + 1) * 6) return false;
                    const auto first = tmp._terrain.neighbors.begin() + size_t(previous_cell) * 6;
                    if (!valid(cell) || std::find(first, first + 6, cell) == first + 6) return false;
                    m.path.push_back(cell);
                    previous_cell = cell;
                }
                row.transfers.push_back(std::move(m));
            }
        }
        tmp._corps.push_back(std::move(row));
    }
    return r.ok();
}
