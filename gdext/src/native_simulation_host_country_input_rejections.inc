void NativeSimulationHost::publish_country_input_rejections() {
    for (const auto &entry : _country_pod_plan.rejected_territory_transfers)
        publish_country_command_terminals({entry.command},
            CountryCommandReceiptCode::REJECTED_AT_EXECUTION,
            _country_pod_authority.generation(), entry.reason.c_str());
    constexpr const char *district_names[] = {
        "country.admin.district.add", "country.admin.district.remove", "country.admin.district.tax.set_default",
        "country.admin.district.tax.set_override", "country.admin.district.tax.clear_override", "country.admin.district.tax.clear_policy",
        "country.admin.district.move", "country.admin.district.rename", "country.admin.district.tax.clear_default",
        "country.admin.district.assign_cell", "country.admin.district.clear_cell"};
    constexpr int32_t district_name_count =
        static_cast<int32_t>(sizeof(district_names) / sizeof(district_names[0]));
    static_assert(district_name_count ==
        CountryApi::COMMAND_ADMIN_DISTRICT_LAST - CountryApi::COMMAND_ADD_ADMIN_DISTRICT + 1,
        "district_names must cover every admin district opcode");
    for (const auto &entry : _country_pod_plan.rejected_admin_districts) {
        const auto &row = entry.command;
        publish_country_command_terminals({row}, CountryCommandReceiptCode::REJECTED_AT_EXECUTION,
            _country_pod_authority.generation(), entry.reason.c_str());
        if (row.opcode == CountryApi::COMMAND_MOVE_CAPITAL) {
            godot::Dictionary result;
            result["ok"] = false;
            result["code"] = godot::String(entry.reason.c_str());
            result["cell"] = row.cell;
            publish_boundary_command_result("country.capital.move",
                static_cast<int64_t>(row.sequence), std::move(result));
            continue;
        }
        const int32_t idx = row.opcode - CountryApi::COMMAND_ADD_ADMIN_DISTRICT;
        if (idx < 0 || idx >= district_name_count) continue;
        godot::Dictionary result;
        result["ok"] = false; result["code"] = godot::String(entry.reason.c_str());
        result["cell"] = row.cell; result["district_id"] = row.aux;
        result["kind"] = row.tax_kind; result["item_id"] = godot::String(row.stable_id.data());
        publish_boundary_command_result(district_names[idx], static_cast<int64_t>(row.sequence), std::move(result));
    }
    const auto &rejected = _country_pod_plan.rejected_cell_taxes;
    if (rejected.empty()) return;
    constexpr const char *reason = "country_cell_tax_territory_invalid";
    publish_country_command_terminals(rejected,
        CountryCommandReceiptCode::REJECTED_AT_EXECUTION,
        _country_pod_authority.generation(), reason);
    constexpr const char *names[] = {"country.tax.cell.set_default",
        "country.tax.cell.clear_default", "country.tax.cell.set_override",
        "country.tax.cell.clear_override", "country.tax.cell.clear_all"};
    for (const auto &row : rejected) {
        godot::Dictionary result;
        result["ok"] = false;
        result["code"] = reason;
        result["cell"] = row.cell;
        result["kind"] = row.tax_kind;
        result["item_id"] = godot::String(row.stable_id.data());
        publish_boundary_command_result(
            names[row.opcode - CountryApi::COMMAND_SET_CELL_TAX_DEFAULT],
            static_cast<int64_t>(row.sequence), std::move(result));
    }
}
