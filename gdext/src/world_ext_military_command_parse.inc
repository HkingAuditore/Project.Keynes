// --------------------------------------------------------------- command parse

bool parse_military_command(const Dictionary &row, MilitaryCommand &command,
                            std::string &error) {
    if (!row.has("op")) {
        error = "military_command_op_missing";
        return false;
    }
    const String name = row["op"];
    const bool fixture = name.begins_with("test.army.") || name == "test.scout.create" ||
        name == "test.peace.respond";
    uint16_t op = op_from_name(fixture ? name.substr(5) : name);
    if (fixture) {
        // Explicit low-level lane fixtures, never a flag supplied by gameplay.
        auto *os = OS::get_singleton();
        auto *display = DisplayServer::get_singleton();
        if (!os || !os->has_feature("editor") || !display || display->get_name() != "headless" ||
            row.has("caller_sequence")) { error = "front_command_required"; return false; }
        const auto args = os->get_cmdline_args();
        bool test_script = false;
        for (int64_t i = 1; i < args.size(); ++i)
            if ((args[i - 1] == "--script" || args[i - 1] == "-s") &&
                args[i].simplify_path().begins_with("res://tests/") && args[i].ends_with(".gd")) test_script = true;
        if (!test_script) { error = "front_command_required"; return false; }
    } else if (op == MCMD_SCOUT_CREATE) {
        error = "front_command_required"; return false;
    } else if (op >= MCMD_ARMY_CREATE && op <= MCMD_ARMY_EXPLORE) {
        if (op == MCMD_ARMY_EXPLORE) op = MCMD_SCOUT_EXPLORE;
        else if (op == MCMD_ARMY_STOP) op = MCMD_SCOUT_STOP;
        else if (op == MCMD_ARMY_STATION) op = MCMD_SCOUT_STATION;
        else { error = "front_command_required"; return false; }
    }
    if (op == MCMD_NONE) {
        error = "military_command_op_unknown";
        return false;
    }
    command.op = op;
    command.effective_day = dict_i64(row, "effective_day", 0);
    command.country = static_cast<uint64_t>(dict_i64(row, "country", 0));
    command.army = static_cast<uint64_t>(dict_i64(row, "army", 0));
    command.other = static_cast<uint64_t>(dict_i64(row, "other", 0));
    command.cell = dict_i32(row, "cell", -1);
    command.radius =
        std::clamp(dict_i32(row, "radius", 0), 0, MILITARY_MAX_AREA_RADIUS);
    command.unit_from = dict_i32(row, "unit_from", -1);
    command.unit_to = dict_i32(row, "unit_to", -1);
    if (op == MCMD_SET_MOBILIZATION && (!row.has("count") || Variant(row["count"]).get_type() != Variant::INT)) {
        error = "command_bad_mobilization"; return false;
    }
    if ((op == MCMD_STATE_BUILD || op == MCMD_STATE_DEMOLISH) &&
            row.has("count") && Variant(row["count"]).get_type() != Variant::INT) {
        error = "command_bad_count";
        return false;
    }
    command.count = dict_i64(row, "count",
        (command.op == MCMD_STATE_BUILD || command.op == MCMD_STATE_DEMOLISH) ? 1 : 0);
    if ((command.op == MCMD_STATE_BUILD || command.op == MCMD_STATE_DEMOLISH) &&
            (command.count != 1 && command.count != 10 &&
             command.count != 100 && command.count != 1000)) {
        error = "command_bad_count";
        return false;
    }
    if (op == MCMD_POLICY_SET_RESERVE && (!row.has("count") || Variant(row["count"]).get_type() != Variant::INT)) {
        error = "command_bad_reserve_policy"; return false;
    }
    command.value = dict_i64(row, "value", 0);
    if (op >= MCMD_CORPS_MOVE && op <= MCMD_CORPS_MERGE) {
        auto integer = [&](const char *key) { return row.has(key) && row[key].get_type() == Variant::INT; };
        if (!integer("corps_id") || dict_i64(row, "corps_id", 0) <= 0 || row.has("army") ||
            ((op == MCMD_CORPS_MOVE || op == MCMD_CORPS_EXPLORE) &&
                (!integer("cell") || dict_i64(row, "cell", -1) != command.cell)) ||
            (op == MCMD_CORPS_EXPLORE && (!integer("radius") || dict_i64(row, "radius", -1) != command.radius)) ||
            (op == MCMD_CORPS_EXPLORE && row.has("count")) ||
            (op >= MCMD_CORPS_SPLIT && !integer("count"))) {
            error = "corps_bad_order"; return false;
        }
        command.other = uint64_t(dict_i64(row, "corps_id", 0));
        return true;
    }
    if (op == MCMD_CORPS_OPEN_FRONT) {
        for (const char *key : {"corps_id", "segment_id"})
            if (!row.has(key) || row[key].get_type() != Variant::INT) { error = "corps_bad_order"; return false; }
        command.other = uint64_t(dict_i64(row, "corps_id", 0));
        command.count = dict_i64(row, "segment_id", 0);
        return true;
    }
    if (op == MCMD_WAR_STRATEGY) {
        if (!row.has("war_id") || row["war_id"].get_type() != Variant::INT ||
            !row.has("strategy") || row["strategy"].get_type() != Variant::INT) { error = "front_bad_order"; return false; }
        command.other = uint64_t(dict_i64(row, "war_id", 0));
        command.count = dict_i64(row, "strategy", -1);
        return true;
    }
    if (military_corps_batch(op)) {
        const bool edit = op == MCMD_CORPS_APPLY_TEMPLATE;
        const char *key = op == MCMD_CORPS_ASSIGN_WAR ? "war_id" : edit ? "template_id" : "front_id";
        if (!row.has(key) || row[key].get_type() != Variant::INT || !row.has("corps_ids") ||
            row["corps_ids"].get_type() != Variant::PACKED_INT64_ARRAY || row.has("corps_id") ||
            (op == MCMD_CORPS_ASSIGN_WAR && row.has("front_id")) || row.has(edit ? "front_id" : "template_id") || row.has("int_pairs") != edit ||
            (edit && row["int_pairs"].get_type() != Variant::PACKED_INT32_ARRAY)) {
            error = "corps_bad_batch"; return false;
        }
        command.other = uint64_t(dict_i64(row, key, 0));
        command.longs = dict_i64_array(row, "corps_ids");
        if (edit) command.ints = dict_i32_array(row, "int_pairs");
        return true;
    }
    if ((op >= MCMD_CORPS_ASSIGN_FRONT && op <= MCMD_FRONT_SET_ORDER) || op == MCMD_FRONT_SET_OBJECTIVE) {
        const char *field = op == MCMD_FRONT_SET_OBJECTIVE ? "objective" :
            op == MCMD_FRONT_SET_ORDER ? "order" : "corps_id";
        if (!row.has(field) || row[field].get_type() != Variant::INT ||
            (op != MCMD_CORPS_RECALL && (!row.has("front_id") || row["front_id"].get_type() != Variant::INT))) {
            error = "front_bad_arguments"; return false;
        }
        command.count = dict_i64(row, field, -1);
        command.other = uint64_t(dict_i64(row, "front_id", 0));
        return true;
    }
    if (op >= MCMD_CORPS_CREATE && op <= MCMD_CORPS_REMOVE) {
        if (row.has("cell") && (row["cell"].get_type() != Variant::INT || dict_i64(row, "cell", -1) != command.cell)) {
            error = "corps_bad_rally"; return false;
        }
        command.count = dict_i64(row, "priority", 1);
        const String name = row.get("name", String());
        if (name.length() > 48) { error = "corps_bad_name"; return false; }
        for (int64_t i = 0; i < name.length(); ++i) command.longs.push_back(name[i]);
        if (row.has("int_pairs") && row["int_pairs"].get_type() != Variant::PACKED_INT32_ARRAY) {
            error = "corps_bad_quotas"; return false;
        }
        command.ints = dict_i32_array(row, "int_pairs");
        return true;
    }
    if (op == MCMD_WAR_SET_OBJECTIVE || op == MCMD_WAR_DECLARE || op == MCMD_WAR_DECLARE_FORCED) {
        if ((op == MCMD_WAR_SET_OBJECTIVE && !row.has("aim")) || !row.has("other") ||
            row["other"].get_type() != Variant::INT || (row.has("aim") && row["aim"].get_type() != Variant::INT) ||
            (row.has("aim_value") && row["aim_value"].get_type() != Variant::INT)) {
            error = "war_bad_aim"; return false;
        }
        command.count = dict_i64(row, "aim", 0);
        command.value = dict_i64(row, "aim_value", 0);
        if ((command.count == MPEACE_CEDE_CELL || command.count == MPEACE_LUMP_SUM) && !row.has("aim_value")) {
            error = "war_bad_aim"; return false;
        }
        return true;
    }
    if (military_diplomacy_op(op)) {
        if (!row.has("other") || row["other"].get_type() != Variant::INT) {
            error = "diplomacy_bad_target"; return false;
        }
        if (op == MCMD_DIPLOMACY_TRADE_PROPOSE) {
            if (row.has("items") && row["items"].get_type() == Variant::ARRAY) {
                std::vector<DiplomacyTradeItem> items;
                if (!encode_diplomacy_trade_items(row["items"], items, error)) return false;
                if (!MilitaryCore::encode_trade_items(items, command.ints, command.longs)) {
                    error = "trade_bad_arguments";
                    return false;
                }
            } else if (row.has("ints") && row.has("longs")) {
                command.ints = dict_i32_array(row, "ints");
                command.longs = dict_i64_array(row, "longs");
            } else {
                error = "trade_bad_arguments";
                return false;
            }
            return true;
        }
        if (op == MCMD_DIPLOMACY_TRADE_STANCE || op == MCMD_DIPLOMACY_GIFT) {
            if (!row.has("count") || row["count"].get_type() != Variant::INT) {
                error = "diplomacy_bad_arguments"; return false;
            }
        } else if (op == MCMD_DIPLOMACY_TARIFF_GOOD) {
            command.count = row.has("good") ? dict_i64(row, "good", -1) : dict_i64(row, "count", -1);
            command.value = row.has("mult_bp") ? dict_i64(row, "mult_bp", -1) : dict_i64(row, "value", -1);
            if (row.has("direction")) {
                command.ints.push_back(static_cast<int32_t>(dict_i64(row, "direction", DIPLO_TARIFF_BOTH)));
            }
        } else if (op == MCMD_DIPLOMACY_TARIFF_DEFAULT) {
            command.count = row.has("direction") ? dict_i64(row, "direction", DIPLO_TARIFF_BOTH) : DIPLO_TARIFF_BOTH;
            command.value = row.has("mult_bp") ? dict_i64(row, "mult_bp", DIPLOMACY_TARIFF_SCALE)
                                               : dict_i64(row, "value", DIPLOMACY_TARIFF_SCALE);
        } else {
            command.count = row.has("enabled") ? (bool(row["enabled"]) ? 1 : 0) : dict_i64(row, "count", 1);
        }
        return true;
    }
    command.cells = dict_i32_array(row, "cells");
    // `units` arrives as Dictionary{dense unit id -> count}; the facade also
    // pre-normalizes it to `int_pairs` (unit, count) for cold callers.
    if (row.has("int_pairs")) {
        command.ints = dict_i32_array(row, "int_pairs");
    } else if (row.has("units") && row["units"].get_type() == Variant::DICTIONARY) {
        const Dictionary units = row["units"];
        const Array keys = units.keys();
        std::vector<int32_t> ids;
        ids.reserve(static_cast<size_t>(keys.size()));
        for (int64_t i = 0; i < keys.size(); ++i)
            ids.push_back(static_cast<int32_t>(static_cast<int64_t>(keys[i])));
        std::sort(ids.begin(), ids.end());
        command.ints.reserve(ids.size() * 2);
        for (const int32_t id : ids) {
            const String key = String::num_int64(id);
            const int64_t count = units.has(key) ? dict_i64(units, key.utf8().get_data(), 0)
                                                 : 0;
            command.ints.push_back(id);
            command.ints.push_back(static_cast<int32_t>(std::max<int64_t>(0, count)));
        }
    }
    const bool peace_op = op == MCMD_PEACE_PROPOSE || op == MCMD_PEACE_RESPOND;
    // An answer names the offer it answers. Terms of one's own would let a
    // country dictate what the enemy never proposed; only fixtures may do that.
    if (op == MCMD_PEACE_RESPOND && !fixture) {
        if (dict_i64(row, "proposal", 0) <= 0) { error = "peace_offer_missing"; return false; }
        command.op = MCMD_DIPLOMACY_RESPOND;
        command.other = uint64_t(dict_i64(row, "proposal", 0));
        command.count = dict_i64(row, "count", 0) > 0 ? 1 : 0;
        command.value = DIPLO_PROPOSE_PEACE;
        return true;
    }
    if (peace_op && row.has("terms") && row["terms"].get_type() == Variant::ARRAY) {
        if (!encode_peace_terms(row["terms"], command.ints, command.longs, error))
            return false;
    } else if (row.has("ints")) {
        // Explicit (kind, a, b) triples, used by tests and the AI.
        command.ints = dict_i32_array(row, "ints");
        command.longs = dict_i64_array(row, "longs");
    }
    if (op == MCMD_PEACE_PROPOSE && command.ints.empty()) {
        error = "military_peace_terms_missing";
        return false;
    }
    return true;
}
