// Included in RuntimeEconomyPodAuthority::self_test.
    {
        RuntimeEconomyPopulationStore pages;
        pages.clear(2);
        constexpr int32_t width = RuntimeEconomyPopulationStore::COHORT_PAGE_SIZE;
        for (int32_t i = 0; i < width + 2; ++i) {
            if (pages.allocate_slot(0, 100 + i) != i) {
                error = "economy_population_lookup_setup_failed";
                return false;
            }
        }
        for (int32_t i = 8; i < 24; ++i) pages.release_slot(i);
        const int32_t held = pages.reserve_slot(0, 900, 11);
        const int64_t before = pages.scan_steps;
        if (held < 0 || pages.find_signature(0, 100) != 0 || pages.scan_steps != before + 1 ||
            pages.find_signature(0, 108) != -1 || pages.find_signature(0, 900) != -1 ||
            pages.find_signature(0, 100 + width + 1) != width + 1 ||
            pages.find_signature(1, 100) != -1 || pages.find_signature(-1, 100) != -1 ||
            pages.find_signature(2, 100) != -1) {
            error = "economy_population_sparse_lookup_failed";
            return false;
        }
    }
