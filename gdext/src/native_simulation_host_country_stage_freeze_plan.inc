        // Freeze the executor's committed Modifier view, including restored effects.
        std::vector<double> district_bonuses;
        std::vector<double> district_radius_bonuses;
        const auto *prior = _country_pod_authority.borrow_state();
        if (_economy_modifier_view && prior) {
            district_bonuses.resize(prior->country_count);
            district_radius_bonuses.resize(prior->country_count);
            for (uint32_t slot = 0; slot < prior->country_count; ++slot) {
                if (!prior->country_active[slot]) continue;
                const uint64_t handle =
                    (uint64_t{prior->country_generation[slot]} << 32u) | slot;
                district_bonuses[slot] =
                    modifier_api::country_admin_district_limit_bonus(
                        *_economy_modifier_view, handle);
                district_radius_bonuses[slot] =
                    modifier_api::country_admin_district_radius_bonus(
                        *_economy_modifier_view, handle);
            }
        }
        // Country AI: plan day D from the authority committed through D-1.
        // AI commands are tracked separately so a rejection never strands
        // them in _pending (plan_day fails the whole day on any bad command).
        std::vector<uint64_t> ai_ids;
        if (country_ai != nullptr && country_ai->due(day)) {
            std::string snapshot_error;
            if (_country_pod_authority.snapshot(
                    _country_ai_snapshot, snapshot_error)) {
                if (!district_bonuses.empty()) {
                    refresh_district_limits(
                        _country_ai_snapshot, _country_pod_catalog,
                        district_bonuses);
                }
                std::string radius_error;
                if (!country_core_update_country_district_radii(
                        _country_ai_snapshot, _country_pod_catalog,
                        district_radius_bonuses, radius_error)) {
                    country_ai->reject_staged(day, radius_error.c_str());
                } else {
                    const auto economy_view = copy_country_ai_economy_view();
                    assert(!economy_view.data ||
                           economy_view.observe(_country_ai_economy_view_version));
                    const auto digest = economy_view.data;
                    std::vector<CountryAiCommand> planned;
                    if (country_ai->plan(
                            day, _country_ai_snapshot, _country_pod_catalog,
                            digest.get(), planned)) {
                        for (uint32_t i = 0; i < planned.size(); ++i) {
                            RuntimeCountryCommand command =
                                CountryAiRuntime::to_runtime_command(
                                    planned[i], day, i);
                            command.request_id = allocate_command_request_id();
                            std::string queue_error;
                            if (!_country_pod_authority.queue_command(
                                    command, queue_error)) {
                                _country_pod_authority.remove_pending_commands(
                                    ai_ids);
                                ai_ids.clear();
                                country_ai->reject_staged(
                                    day, queue_error.c_str());
                                break;
                            }
                            ai_ids.push_back(command.request_id);
                        }
                    }
                }
            }
        }
