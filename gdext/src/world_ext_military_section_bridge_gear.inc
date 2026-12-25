// Private part of world_ext_military.cpp: the gear rows of the compiled catalog.

bool parse_gear(const Array &rows, MilitaryCatalog &out, std::string &error) {
    out.gear.clear();
    for (int64_t i = 0; i < rows.size(); ++i) {
        const Dictionary row = rows[i];
        MilitaryGear gear;
        gear.id = dict_string(row, "id");
        gear.slot = uint8_t(std::clamp<int32_t>(dict_i32(row, "slot", 0), 0, 2));
        gear.gun = dict_bool(row, "gun", false) ? 1 : 0;
        gear.vehicle = dict_bool(row, "vehicle", false) ? 1 : 0;
        gear.complexity = uint8_t(std::clamp<int32_t>(dict_i32(row, "complexity", 0), 0, 2));
        gear.era = int8_t(std::clamp<int32_t>(dict_i32(row, "era", 0), 0, 10));
        gear.category = dict_i32(row, "category", -1);
        gear.unlock_bit = dict_i32(row, "unlock_bit", -1);
        gear.per_100 = goods_from_units(dict_f64(row, "per_100", 0.0));
        gear.attack_q16 = q16_from_float(dict_f64(row, "attack", 0.0));
        gear.defense_q16 = q16_from_float(dict_f64(row, "defense", 0.0));
        gear.fort_ignore_q16 = q16_from_float(std::clamp(dict_f64(row, "fortification_ignore", 0.0), 0.0, 1.0));
        gear.speed_q16 = q16_from_float(dict_f64(row, "speed", 1.0));
        const Dictionary supply = row.get("supply", Dictionary());
        const char *classes[] = {"ration", "fodder", "ammunition", "fuel", "upkeep"};
        for (size_t cls = 0; cls < 5; ++cls)
            gear.supply_per_100[cls] = goods_from_units(dict_f64(supply, classes[cls], 0.0));
        const Array upgrades = row.get("upgrades", Array());
        for (int64_t u = 0; u < upgrades.size(); ++u) {
            const Dictionary up = upgrades[u];
            gear.upgrades.push_back({dict_i32(up, "unlock_bit", -1),
                q16_from_float(dict_f64(up, "attack", 0.0)), q16_from_float(dict_f64(up, "defense", 0.0))});
        }
        if (gear.id.empty() || gear.per_100 <= 0 || gear.category < 0) {
            error = "military_gear_invalid: " + gear.id;
            return false;
        }
        out.gear.push_back(std::move(gear));
    }
    return true;
}
