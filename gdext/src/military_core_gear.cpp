// Equipment of a corps: three independent mixes (weapons, armour, mobility).
// Gear held by a unit is ordinary army stock, so transport, capture, save and
// the goods ledger already cover it; this file only decides how much a unit
// wants and what the held amount is worth in a fight.
#include "military_core.h"
#include "military_core_internal.h"
#include <algorithm>

namespace pk {

namespace {
int64_t mul_q(int64_t a, int64_t b) { return mil::mul_div(a, b, MILITARY_Q16); }
} // namespace

std::vector<int32_t> military_establishment_wire(const MilitaryCorps &row, int32_t units) {
    std::vector<int32_t> out = row.quotas;
    for (size_t i = 0; i + 1 < row.mix.size(); i += 2) {
        out.push_back(row.mix[i] + units);
        out.push_back(row.mix[i + 1]);
    }
    return out;
}

const MilitaryCorps *MilitaryCore::corps_of_army(int32_t army_slot) const {
    if (_catalog.gear.empty()) return nullptr;
    const uint64_t handle = army_handle(army_slot);
    for (const auto &row : _corps) {
        if (row.is_template) continue;
        for (auto member : row.armies) if (member == handle) return &row;
        for (auto member : row.incoming) if (member == handle) return &row;
    }
    return nullptr;
}

int64_t MilitaryCore::quota_heads(const MilitaryCorps &row, size_t pair) const {
    const int64_t quota = row.quotas[pair + 1];
    const size_t unit = size_t(row.quotas[pair]);
    if (row.is_template || unit >= _catalog.units.size()) return quota;
    const MilitaryUnitType &u = _catalog.units[unit];
    if (!u.mobilized) return quota;
    const int32_t owner = country_slot_for_handle(row.country);
    if (owner < 0 || size_t(owner) >= _policies.size()) return 0;
    const bool at_war = country_at_war(owner);
    if (u.is_default_militia) return at_war ? quota : 0;
    return at_war ? quota : (quota + 1) / 2;
}

int64_t MilitaryCore::gear_need(int64_t heads, int32_t share_bp, const MilitaryGear &gear) const {
    if (heads <= 0 || share_bp <= 0 || gear.per_100 <= 0) return 0;
    return std::max<int64_t>(1, mil::mul_div(heads * share_bp, gear.per_100, 1000000));
}

namespace {
// Spare pieces cover a slot's missing share in this order: newest first.
std::vector<int32_t> stand_in_order(const MilitaryCatalog &catalog) {
    std::vector<int32_t> out(catalog.gear.size());
    for (size_t i = 0; i < out.size(); ++i) out[i] = int32_t(i);
    std::stable_sort(out.begin(), out.end(), [&](int32_t a, int32_t b) {
        return catalog.gear[size_t(a)].era > catalog.gear[size_t(b)].era;
    });
    return out;
}

int64_t army_heads(const MilitaryCore &core, int32_t army, int32_t *unit) {
    int64_t heads = 0, most = 0;
    military_for_each_lot(core, (uint8_t)MILITARY_LOT_ARMY, army, [&](int32_t i) {
        const int64_t count = core._lots.count[(size_t)i];
        heads += count;
        if (unit && count > most) { most = count; *unit = core._lots.unit_type[(size_t)i]; }
    });
    return heads;
}
} // namespace

std::vector<int32_t> MilitaryCore::corps_gear_held(const MilitaryCorps &row, int32_t owner) const {
    std::vector<int32_t> out;
    for (const auto handle : row.armies) {
        int32_t army = -1;
        if (!resolve_army(handle, army)) continue;
        const int64_t heads = army_heads(*this, army, nullptr);
        for (size_t i = 0; i + 1 < row.mix.size(); i += 2) {
            const auto &gear = _catalog.gear[(size_t)row.mix[i]];
            const int64_t need = gear_need(heads, row.mix[i + 1], gear);
            const int64_t held = stock_get(MILITARY_LOT_ARMY, army, owner,
                _catalog.categories[(size_t)gear.category].good_ids[0]);
            out.push_back(row.mix[i]);
            out.push_back(need > 0 ? int32_t(std::min<int64_t>(MILITARY_Q16,
                mil::mul_div(held, MILITARY_Q16, need))) : 0);
        }
        // Old pieces still standing in: their share of the body.
        for (const auto &[index, share] : gear_in_use(army)) {
            bool ordered = false;
            for (size_t i = 0; i + 1 < row.mix.size(); i += 2) ordered |= row.mix[i] == index;
            if (ordered) continue;
            out.push_back(index);
            out.push_back(int32_t(share));
        }
    }
    return out;
}

std::vector<std::pair<int32_t, int64_t>> MilitaryCore::gear_in_use(int32_t army_slot) const {
    std::vector<std::pair<int32_t, int64_t>> out;
    const MilitaryCorps *group = corps_of_army(army_slot);
    const int64_t heads = group ? army_heads(*this, army_slot, nullptr) : 0;
    if (heads <= 0) return out;
    const int32_t owner = _armies.owner_slot[(size_t)army_slot];
    const auto held = [&](const MilitaryGear &gear) {
        return stock_get(MILITARY_LOT_ARMY, army_slot, owner, _catalog.categories[(size_t)gear.category].good_ids[0]);
    };
    std::vector<int64_t> wanted(_catalog.gear.size(), 0);
    int64_t uncovered[3] = {};
    for (size_t i = 0; i + 1 < group->mix.size(); i += 2) {
        const size_t index = size_t(group->mix[i]);
        const auto &gear = _catalog.gear[index];
        wanted[index] = gear_need(heads, group->mix[i + 1], gear);
        if (wanted[index] <= 0) continue;
        const int64_t target = mil::mul_div(group->mix[i + 1], MILITARY_Q16, 10000);
        const int64_t share = mil::mul_div(target, std::min(wanted[index], held(gear)), wanted[index]);
        uncovered[gear.slot] += target - share;
        if (share > 0) out.emplace_back(int32_t(index), share);
    }
    for (const int32_t index : stand_in_order(_catalog)) {
        const auto &gear = _catalog.gear[size_t(index)];
        const int64_t spare = held(gear) - wanted[size_t(index)];
        if (spare <= 0 || uncovered[gear.slot] <= 0) continue;
        const int64_t share = std::min(uncovered[gear.slot],
            mil::mul_div(spare, int64_t(100) * MILITARY_Q16, gear.per_100 * heads));
        if (share <= 0) continue;
        uncovered[gear.slot] -= share;
        out.emplace_back(index, share);
    }
    return out;
}

MilitaryGearEffect MilitaryCore::gear_effect(int32_t army_slot) const {
    MilitaryGearEffect out;
    const MilitaryCorps *group = corps_of_army(army_slot);
    if (!group) return out;
    const int32_t owner = _armies.owner_slot[(size_t)army_slot];
    int32_t unit = -1;
    const int64_t heads = army_heads(*this, army_slot, &unit);
    if (heads <= 0) return out;
    return gear_effect_of(owner, unit, gear_in_use(army_slot));
}

MilitaryGearEffect MilitaryCore::gear_effect_of(int32_t owner, int32_t unit,
        const std::vector<std::pair<int32_t, int64_t>> &shares) const {
    MilitaryGearEffect out;
    if (unit < 0 || size_t(unit) >= _catalog.units.size()) return out;
    const auto &troop = _catalog.units[(size_t)unit];
    int64_t weapon_attack = 0, weapon_defense = 0, gun_attack = 0, gun_defense = 0;
    int64_t add_attack = 0, add_defense = 0, siege = 0, vehicles = 0;
    int32_t speed = 0;
    for (const auto &[index, share] : shares) {
        const auto &gear = _catalog.gear[size_t(index)];
        int64_t attack = gear.attack_q16, defense = gear.defense_q16;
        for (const auto &upgrade : gear.upgrades)
            if (mil::unlocked(last_digest(), owner, upgrade.unlock_bit)) {
                attack = upgrade.attack_q16;
                defense = upgrade.defense_q16;
            }
        const int64_t skill = troop.proficiency_q16[std::min<int>(gear.complexity, 2)];
        const auto learned = [&](int64_t bonus) { return bonus > 0 ? mul_q(bonus, skill) : bonus; };
        if (gear.slot == MILITARY_GEAR_WEAPON) {
            const int64_t a = mul_q(share, MILITARY_Q16 + learned(attack - MILITARY_Q16));
            const int64_t d = mul_q(share, MILITARY_Q16 + learned(defense - MILITARY_Q16));
            weapon_attack += a - share;
            weapon_defense += d - share;
            if (gear.gun) {
                out.gun_share_q16 += int32_t(share);
                gun_attack += a;
                gun_defense += d;
            }
        } else {
            add_attack += mul_q(share, learned(attack));
            add_defense += mul_q(share, learned(defense));
            if (gear.slot == MILITARY_GEAR_MOBILITY) {
                out.mobile_share_q16 += int32_t(share);
                if (gear.vehicle) vehicles += share;
                speed = speed ? std::min(speed, gear.speed_q16) : gear.speed_q16;
            }
        }
        siege += mul_q(share, gear.fort_ignore_q16);
    }
    out.gun_share_q16 = std::min<int32_t>(out.gun_share_q16, MILITARY_Q16);
    out.mobile_share_q16 = std::min<int32_t>(out.mobile_share_q16, MILITARY_Q16);
    const int64_t attack_scale = std::max<int64_t>(0, MILITARY_Q16 + add_attack);
    const int64_t defense_scale = std::max<int64_t>(0, MILITARY_Q16 + add_defense);
    out.gun_attack_q16 = int32_t(mul_q(gun_attack, attack_scale));
    out.gun_defense_q16 = int32_t(mul_q(gun_defense, defense_scale));
    out.foot_attack_q16 = int32_t(mul_q(
        std::max<int64_t>(0, MILITARY_Q16 + weapon_attack - gun_attack), attack_scale));
    out.foot_defense_q16 = int32_t(mul_q(
        std::max<int64_t>(0, MILITARY_Q16 + weapon_defense - gun_defense), defense_scale));
    out.siege_q16 = int32_t(std::min<int64_t>(siege, MILITARY_Q16));
    // Nine in ten must ride for the column to move faster; guns without motor
    // transport to match them hold everyone back.
    const bool mounted = out.mobile_share_q16 >= MILITARY_Q16 * 9 / 10;
    out.speed_q16 = mounted ? speed : MILITARY_Q16;
    if (out.gun_share_q16 >= MILITARY_Q16 / 20 && vehicles < out.gun_share_q16)
        out.speed_q16 = int32_t(mul_q(out.speed_q16, MILITARY_Q16 * 7 / 10));
    return out;
}

void MilitaryCore::add_gear_supply(int32_t army_slot, int64_t heads,
                                   std::array<int64_t, MILITARY_MAX_SUPPLY_CLASSES> &need, bool planned) const {
    const MilitaryCorps *group = corps_of_army(army_slot);
    if (!group || heads <= 0) return;
    std::vector<int64_t> share(_catalog.gear.size(), 0);
    for (const auto &[index, carried] : gear_in_use(army_slot)) share[size_t(index)] += carried;
    // Procurement also stocks for pieces still on order, so they arrive to a supplied body.
    if (planned) for (size_t i = 0; i + 1 < group->mix.size(); i += 2)
        share[size_t(group->mix[i])] = std::max(share[size_t(group->mix[i])],
            mil::mul_div(group->mix[i + 1], MILITARY_Q16, 10000));
    for (size_t index = 0; index < share.size(); ++index) {
        const auto &gear = _catalog.gear[index];
        if (share[index] <= 0) continue;
        for (size_t cls = MILITARY_SUPPLY_FODDER; cls < MILITARY_MAX_SUPPLY_CLASSES; ++cls)
            if (gear.supply_per_100[cls] > 0 && !_catalog.supply_goods[cls].empty())
                need[cls] += mil::mul_div(heads * share[index], gear.supply_per_100[cls], int64_t(100) * MILITARY_Q16);
    }
}

void MilitaryCore::gear_shortfalls(int32_t army_slot, std::vector<std::pair<int32_t, int64_t>> &out) const {
    out.clear();
    const MilitaryCorps *group = corps_of_army(army_slot);
    if (!group || group->closing) return;
    const int32_t owner = _armies.owner_slot[(size_t)army_slot];
    const int64_t heads = army_heads(*this, army_slot, nullptr);
    const uint64_t handle = army_handle(army_slot);
    for (size_t i = 0; i + 1 < group->mix.size(); i += 2) {
        const auto &gear = _catalog.gear[(size_t)group->mix[i]];
        if (!mil::unlocked(last_digest(), owner, gear.unlock_bit)) continue;
        int64_t missing = gear_need(heads, group->mix[i + 1], gear) - stock_get(MILITARY_LOT_ARMY,
            army_slot, owner, _catalog.categories[(size_t)gear.category].good_ids[0]);
        for (const auto &order : _purchase_orders)
            if (order.dest_kind == MILITARY_LOT_ARMY && order.dest_handle == handle &&
                order.category == gear.category) missing -= order.intent.count;
        if (missing > 0) out.emplace_back(gear.category, missing);
    }
}

// Shortages are drawn from the capital's store first; whatever is still missing
// is bought by procurement. A replaced piece goes home only once its successor
// is in hand, so a body is never disarmed by new orders.
void MilitaryCore::run_corps_gear(const MilitaryWorldDigest &digest) {
    if (_catalog.gear.empty()) return;
    for (const auto &group : _corps) {
        if (group.is_template) continue;
        const int32_t owner = country_slot_for_handle(group.country);
        if (owner < 0) continue;
        const int32_t capital = size_t(owner) < digest.country_capital_cell.size()
            ? digest.country_capital_cell[(size_t)owner] : -1;
        for (const auto *list : {&group.armies, &group.incoming}) for (auto handle : *list) {
            int32_t army = -1;
            if (!resolve_army(handle, army)) continue;
            const int64_t heads = army_heads(*this, army, nullptr);
            const int32_t store = capital >= 0 ? capital : _armies.cell[(size_t)army];
            std::vector<int64_t> wanted(_catalog.gear.size(), 0);
            int64_t uncovered[3] = {};
            const auto good_of = [&](size_t index) {
                return _catalog.categories[(size_t)_catalog.gear[index].category].good_ids[0];
            };
            if (!group.closing) for (size_t i = 0; i + 1 < group.mix.size(); i += 2) {
                const size_t index = size_t(group.mix[i]);
                const auto &gear = _catalog.gear[index];
                wanted[index] = gear_need(heads, group.mix[i + 1], gear);
                if (wanted[index] <= 0) continue;
                const int32_t good = good_of(index);
                int64_t held = stock_get(MILITARY_LOT_ARMY, army, owner, good);
                const int64_t take = std::min(wanted[index] - held, stock_get(MILITARY_LOT_GARRISON, store, owner, good));
                if (take > 0) {
                    stock_add(MILITARY_LOT_GARRISON, store, owner, good, -take);
                    stock_add(MILITARY_LOT_ARMY, army, owner, good, take);
                    held += take;
                }
                const int64_t target = mil::mul_div(group.mix[i + 1], MILITARY_Q16, 10000);
                uncovered[gear.slot] += target - mil::mul_div(target, std::min(wanted[index], held), wanted[index]);
            }
            for (const int32_t index : stand_in_order(_catalog)) {
                const auto &gear = _catalog.gear[size_t(index)];
                const int32_t good = good_of(size_t(index));
                const int64_t spare = stock_get(MILITARY_LOT_ARMY, army, owner, good) - wanted[size_t(index)];
                if (spare <= 0) continue;
                const int64_t keep = std::min(spare,
                    mil::mul_div(uncovered[gear.slot] * heads, gear.per_100, int64_t(100) * MILITARY_Q16));
                if (keep > 0) uncovered[gear.slot] -= std::min(uncovered[gear.slot],
                    mil::mul_div(keep, int64_t(100) * MILITARY_Q16, gear.per_100 * heads));
                if (spare == keep) continue;
                stock_add(MILITARY_LOT_ARMY, army, owner, good, keep - spare);
                stock_add(MILITARY_LOT_GARRISON, store, owner, good, spare - keep);
            }
            refresh_army_cache(army);
        }
    }
}

// The fallen take their share of the unit's gear with them.
void MilitaryCore::lose_gear(int32_t army_slot, int64_t dead, int64_t heads_before) {
    if (_catalog.gear.empty() || dead <= 0 || heads_before <= 0) return;
    const int32_t owner = _armies.owner_slot[(size_t)army_slot];
    for (const auto &gear : _catalog.gear) {
        const int32_t good = _catalog.categories[(size_t)gear.category].good_ids[0];
        const int64_t lost = mil::mul_div(stock_get(MILITARY_LOT_ARMY, army_slot, owner, good),
            std::min(dead, heads_before), heads_before);
        if (lost <= 0) continue;
        stock_add(MILITARY_LOT_ARMY, army_slot, owner, good, -lost);
        _ledger_consumed += lost;
    }
}

} // namespace pk
