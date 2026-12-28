bool country_pod_radius_checkpoint_self_test(
        const RuntimeCountryPodCatalog &catalog,
        const RuntimeCountryPodSnapshot &state, std::string &error) {
    {
        RuntimeCountryPodSnapshot checkpoint_state = state;
        checkpoint_state.capital_cell = {0, 2};
        checkpoint_state.next_admin_district_id = 3;
        for (int32_t slot = 0; slot < 2; ++slot) {
            auto &district = checkpoint_state.admin_districts.emplace_back();
            district.district_id = slot + 1;
            district.country_slot = slot;
            district.center_cell = slot * 2;
        }
        checkpoint_state.cell_admin_manual_release = {{1, 0}, {3, 1}};
        checkpoint_state.country_district_limits = {2, 3};
        checkpoint_state.country_district_radii = {35, 50};
        checkpoint_state.country_district_processed_radii = {35, 40};

        const auto read_u32_at = [](const std::vector<uint8_t> &data,
                                    size_t offset) -> uint32_t {
            if (offset + 4u > data.size()) return 0u;
            return static_cast<uint32_t>(data[offset]) |
                   (static_cast<uint32_t>(data[offset + 1u]) << 8u) |
                   (static_cast<uint32_t>(data[offset + 2u]) << 16u) |
                   (static_cast<uint32_t>(data[offset + 3u]) << 24u);
        };
        const auto write_u32_at = [](std::vector<uint8_t> &data,
                                     size_t offset, uint32_t value) -> bool {
            if (offset + 4u > data.size()) return false;
            for (uint32_t byte = 0; byte < 4u; ++byte) {
                data[offset + byte] =
                    static_cast<uint8_t>((value >> (byte * 8u)) & 0xffu);
            }
            return true;
        };

        RuntimeCountryPodAuthority checkpoint_authority;
        if (!checkpoint_authority.bootstrap(
                checkpoint_state, catalog, error)) {
            return false;
        }
        RuntimeCountryPodSaveSection checkpoint_save;
        if (!checkpoint_authority.encode_save(checkpoint_save, error) ||
            checkpoint_save.descriptor.version != 4u ||
            read_u32_at(checkpoint_save.payload, 4u) != 4u) {
            error = "country_pod_self_test_checkpoint_abi4_not_written";
            return false;
        }
        RuntimeCountryPodAuthority restored_checkpoint;
        if (!restored_checkpoint.bootstrap(state, catalog, error) ||
            !restored_checkpoint.restore_save(
                checkpoint_save, catalog, error)) {
            error = "country_pod_self_test_abi4_restore_failed:" + error;
            return false;
        }
        RuntimeCountryPodSnapshot restored_snapshot;
        if (!restored_checkpoint.snapshot(restored_snapshot, error) ||
            restored_snapshot.cell_admin_manual_release !=
                checkpoint_state.cell_admin_manual_release ||
            restored_snapshot.country_district_limits !=
                checkpoint_state.country_district_limits ||
            restored_snapshot.country_district_radii !=
                checkpoint_state.country_district_radii ||
            restored_snapshot.country_district_processed_radii !=
                checkpoint_state.country_district_processed_radii) {
            error = "country_pod_self_test_abi4_roundtrip_mismatch";
            return false;
        }

        const uint64_t installed_hash = restored_checkpoint.state_hash();
        const size_t processed_offset =
            checkpoint_save.payload.size() - 4u -
            (4u + restored_snapshot.country_district_processed_radii.size() * 4u);
        const size_t release_offset =
            processed_offset - 4u -
            restored_snapshot.cell_admin_manual_release.size() * 8u;
        const size_t second_release = release_offset + 4u + 8u;
        if (checkpoint_save.payload.size() < 8u ||
            release_offset < 8u || second_release + 8u > processed_offset) {
            error = "country_pod_self_test_checkpoint_layout_invalid";
            return false;
        }
        const auto expect_restore_rejected =
            [&](RuntimeCountryPodSaveSection bad,
                const std::string &expected_error) -> bool {
            std::string rejection;
            return !restored_checkpoint.restore_save(
                        bad, catalog, rejection) &&
                   rejection == expected_error &&
                   restored_checkpoint.state_hash() == installed_hash;
        };

        auto unordered_release = checkpoint_save;
        if (!write_u32_at(unordered_release.payload, second_release, 1u)) {
            error = "country_pod_self_test_release_patch_failed";
            return false;
        }
        unordered_release.descriptor.checksum =
            checksum(unordered_release.payload.data(),
                     unordered_release.payload.size());
        if (!expect_restore_rejected(
                unordered_release,
                "country_section_administration_invalid")) {
            error = "country_pod_self_test_unordered_release_accepted";
            return false;
        }

        auto wrong_owner_release = checkpoint_save;
        if (!write_u32_at(
                wrong_owner_release.payload, second_release + 4u, 0u)) {
            error = "country_pod_self_test_release_owner_patch_failed";
            return false;
        }
        wrong_owner_release.descriptor.checksum =
            checksum(wrong_owner_release.payload.data(),
                     wrong_owner_release.payload.size());
        if (!expect_restore_rejected(
                wrong_owner_release,
                "country_pod_admin_manual_release_invalid")) {
            error = "country_pod_self_test_wrong_release_owner_accepted";
            return false;
        }

        auto seat_release = checkpoint_save;
        if (!write_u32_at(
                seat_release.payload, release_offset + 4u, 0u)) {
            error = "country_pod_self_test_release_seat_patch_failed";
            return false;
        }
        seat_release.descriptor.checksum =
            checksum(seat_release.payload.data(), seat_release.payload.size());
        if (!expect_restore_rejected(
                seat_release,
                "country_pod_admin_manual_release_invalid")) {
            error = "country_pod_self_test_district_seat_release_accepted";
            return false;
        }

        auto bad_processed = checkpoint_save;
        if (!write_u32_at(bad_processed.payload, processed_offset + 4u, 9u)) {
            error = "country_pod_self_test_processed_patch_failed";
            return false;
        }
        bad_processed.descriptor.checksum =
            checksum(bad_processed.payload.data(), bad_processed.payload.size());
        if (!expect_restore_rejected(
                bad_processed,
                "country_pod_district_processed_radius_invalid")) {
            error = "country_pod_self_test_invalid_processed_radius_accepted";
            return false;
        }

        auto zero_processed = checkpoint_save;
        if (!write_u32_at(zero_processed.payload, processed_offset + 4u, 0u)) {
            error = "country_pod_self_test_zero_processed_patch_failed";
            return false;
        }
        zero_processed.descriptor.checksum =
            checksum(zero_processed.payload.data(),
                     zero_processed.payload.size());
        if (!expect_restore_rejected(
                zero_processed,
                "country_pod_district_processed_radius_invalid")) {
            error = "country_pod_self_test_zero_processed_radius_accepted";
            return false;
        }

        RuntimeCountryPodSnapshot invalid_state = checkpoint_state;
        std::string validation_error;
        invalid_state.country_district_processed_radii = {35};
        if (RuntimeCountryPodAdapter::validate_snapshot(
                invalid_state, validation_error)) {
            error = "country_pod_self_test_processed_shape_accepted";
            return false;
        }
        invalid_state = checkpoint_state;
        invalid_state.country_district_processed_radii = {0, 40};
        if (RuntimeCountryPodAdapter::validate_snapshot(
                invalid_state, validation_error) ||
            validation_error != "country_pod_district_processed_radius_invalid") {
            error = "country_pod_self_test_zero_processed_radius_accepted";
            return false;
        }
        invalid_state = checkpoint_state;
        invalid_state.country_district_processed_radii.clear();
        if (!RuntimeCountryPodAdapter::validate_snapshot(
                invalid_state, validation_error)) {
            error = "country_pod_self_test_empty_processed_radius_rejected:" +
                    validation_error;
            return false;
        }
        invalid_state = checkpoint_state;
        invalid_state.country_district_radii = {9, 50};
        if (RuntimeCountryPodAdapter::validate_snapshot(
                invalid_state, validation_error)) {
            error = "country_pod_self_test_effective_radius_accepted";
            return false;
        }
        invalid_state = checkpoint_state;
        invalid_state.cell_admin_manual_release = {{3, 1}, {1, 0}};
        if (RuntimeCountryPodAdapter::validate_snapshot(
                invalid_state, validation_error)) {
            error = "country_pod_self_test_unsorted_release_accepted";
            return false;
        }
        invalid_state = checkpoint_state;
        invalid_state.cell_admin_manual_release = {{0, 0}, {3, 1}};
        if (RuntimeCountryPodAdapter::validate_snapshot(
                invalid_state, validation_error)) {
            error = "country_pod_self_test_seat_release_accepted";
            return false;
        }
        invalid_state = checkpoint_state;
        invalid_state.cell_admin_manual_release = {{1, 1}, {3, 1}};
        if (RuntimeCountryPodAdapter::validate_snapshot(
                invalid_state, validation_error)) {
            error = "country_pod_self_test_owner_mismatch_release_accepted";
            return false;
        }
        invalid_state = checkpoint_state;
        invalid_state.cell_district_override = {{1, 1}};
        if (RuntimeCountryPodAdapter::validate_snapshot(
                invalid_state, validation_error)) {
            error = "country_pod_self_test_release_override_overlap_accepted";
            return false;
        }
        invalid_state = checkpoint_state;
        invalid_state.cell_district_id = {-1, 1, -1, -1};
        if (RuntimeCountryPodAdapter::validate_snapshot(
                invalid_state, validation_error)) {
            error = "country_pod_self_test_assigned_release_accepted";
            return false;
        }
        invalid_state = checkpoint_state;
        invalid_state.is_water[1] = 1;
        if (RuntimeCountryPodAdapter::validate_snapshot(
                invalid_state, validation_error)) {
            error = "country_pod_self_test_water_release_accepted";
            return false;
        }

        RuntimeCountryPodSnapshot legacy_state = checkpoint_state;
        legacy_state.cell_admin_manual_release.clear();
        legacy_state.country_district_processed_radii.clear();
        RuntimeCountryPodAuthority legacy_source;
        if (!legacy_source.bootstrap(legacy_state, catalog, error)) {
            return false;
        }
        RuntimeCountryPodSaveSection legacy_save;
        if (!legacy_source.encode_save(legacy_save, error)) return false;
        RuntimeCountryPodAuthority legacy_abi4_restored;
        if (!legacy_abi4_restored.bootstrap(checkpoint_state, catalog, error) ||
            !legacy_abi4_restored.restore_save(legacy_save, catalog, error)) {
            error = "country_pod_self_test_abi4_legacy_restore_failed:" + error;
            return false;
        }
        RuntimeCountryPodSnapshot legacy_abi4_state;
        if (!legacy_abi4_restored.snapshot(legacy_abi4_state, error) ||
            !legacy_abi4_state.cell_admin_manual_release.empty() ||
            !legacy_abi4_state.country_district_processed_radii.empty() ||
            legacy_abi4_state.country_district_radii !=
                legacy_state.country_district_radii ||
            legacy_abi4_restored.state_hash() != legacy_source.state_hash()) {
            error = "country_pod_self_test_abi4_legacy_restore_mismatch";
            return false;
        }
        const size_t legacy_tail_bytes =
            4u + legacy_state.cell_admin_manual_release.size() * 8u +
            4u + legacy_state.country_district_processed_radii.size() * 4u;
        if (legacy_save.payload.size() < legacy_tail_bytes + 4u) {
            error = "country_pod_self_test_legacy_checkpoint_truncated";
            return false;
        }
        legacy_save.payload.erase(
            legacy_save.payload.end() - 4 -
                static_cast<ptrdiff_t>(legacy_tail_bytes),
            legacy_save.payload.end() - 4);
        if (!write_u32_at(legacy_save.payload, 4u, 3u)) {
            error = "country_pod_self_test_legacy_abi_patch_failed";
            return false;
        }
        legacy_save.descriptor.version = 3u;
        legacy_save.descriptor.payload_size =
            static_cast<uint32_t>(legacy_save.payload.size());
        legacy_save.descriptor.checksum =
            checksum(legacy_save.payload.data(), legacy_save.payload.size());
        RuntimeCountryPodAuthority legacy_restored;
        if (!legacy_restored.restore_save(legacy_save, catalog, error)) {
            error = "country_pod_self_test_abi3_restore_failed:" + error;
            return false;
        }
        RuntimeCountryPodSnapshot legacy_restored_state;
        if (!legacy_restored.snapshot(legacy_restored_state, error) ||
            !legacy_restored_state.cell_admin_manual_release.empty() ||
            !legacy_restored_state.country_district_processed_radii.empty() ||
            legacy_restored_state.country_district_radii !=
                legacy_state.country_district_radii ||
            legacy_restored.state_hash() != legacy_source.state_hash()) {
            error = "country_pod_self_test_abi3_restore_mismatch";
            return false;
        }

        auto unsupported_abi = checkpoint_save;
        unsupported_abi.descriptor.version = 2u;
        if (!expect_restore_rejected(
                unsupported_abi,
                "country_section_checksum_or_abi_mismatch")) {
            error = "country_pod_self_test_unsupported_abi_accepted";
            return false;
        }
        auto mismatched_abi = checkpoint_save;
        if (!write_u32_at(mismatched_abi.payload, 4u, 3u)) {
            error = "country_pod_self_test_mismatched_abi_patch_failed";
            return false;
        }
        mismatched_abi.descriptor.checksum =
            checksum(mismatched_abi.payload.data(),
                     mismatched_abi.payload.size());
        if (!expect_restore_rejected(
                mismatched_abi,
                "country_section_header_mismatch")) {
            error = "country_pod_self_test_mismatched_abi_accepted";
            return false;
        }
    }

    RuntimeCountryPodSnapshot baseline_state = state;
    baseline_state.country_district_radii = {10, 10};
    baseline_state.country_district_processed_radii.clear();
    RuntimeCountryPodAuthority baseline_authority;
    if (!baseline_authority.bootstrap(baseline_state, catalog, error)) {
        error = "country_pod_self_test_legacy_baseline_bootstrap:" + error;
        return false;
    }
    const uint64_t baseline_hash = baseline_authority.state_hash();
    const uint64_t baseline_generation = baseline_authority.generation();
    RuntimeCountryPodPlan baseline_plan;
    if (!baseline_authority.plan_day(
            0, baseline_authority.generation(), baseline_plan, error,
            nullptr, {0.0, 0.0}, {0.0, 0.0}) ||
        baseline_plan.header.dirty_families != 0u ||
        !baseline_authority.commit_day(baseline_plan, {}, error)) {
        error = "country_pod_self_test_legacy_baseline_commit:" + error;
        return false;
    }
    RuntimeCountryPodSnapshot baseline_committed;
    RuntimeCountryPodSaveSection baseline_save;
    RuntimeCountryPodAuthority baseline_restored;
    if (!baseline_authority.snapshot(baseline_committed, error) ||
        baseline_committed.country_district_processed_radii !=
            std::vector<int32_t>({25, 25}) ||
        baseline_committed.generation <= baseline_generation ||
        (baseline_plan.header.dirty_families &
         RUNTIME_DIRTY_COUNTRY_STATE) == 0u ||
        baseline_committed.state_hash == baseline_hash ||
        country_core_hash_business_state(baseline_committed) !=
            baseline_committed.state_hash ||
        !baseline_authority.encode_save(baseline_save, error) ||
        !baseline_restored.restore_save(baseline_save, catalog, error)) {
        error = "country_pod_self_test_legacy_baseline_publication:" + error;
        return false;
    }
    RuntimeCountryPodSnapshot baseline_restored_snapshot;
    if (!baseline_restored.snapshot(baseline_restored_snapshot, error) ||
        baseline_restored_snapshot.generation !=
            baseline_committed.generation ||
        baseline_restored_snapshot.country_district_processed_radii !=
            baseline_committed.country_district_processed_radii ||
        baseline_restored.state_hash() != baseline_committed.state_hash) {
        error = "country_pod_self_test_legacy_baseline_restore:" + error;
        return false;
    }
    return true;
}
