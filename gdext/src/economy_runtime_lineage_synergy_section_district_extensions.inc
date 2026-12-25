        // 126: Mine-smelter split across two distinct cells in the district.
        if (requested(FAMILY_METRIC_DISTRICT_HAS_MINE_SMELTER_SPLIT)) {
            int32_t extractive_cells = 0;
            int32_t manufacturing_cells = 0;
            int32_t first_extractive = -1;
            int32_t first_manufacturing = -1;
            if (in_district &&
                _building_cell_offsets.size() == static_cast<size_t>(cells) + 1U) {
                for (int32_t k = c_begin; k < c_end; ++k) {
                    if (k < 0 || static_cast<size_t>(k) >= _district_cells.size())
                        continue;
                    const int32_t mc = _district_cells[static_cast<size_t>(k)];
                    if (mc < 0 || mc >= cells) continue;
                    int64_t total_out = 0;
                    int64_t ext_out = 0;
                    int64_t mfg_out = 0;
                    for (int32_t gi = _building_cell_offsets[static_cast<size_t>(mc)];
                         gi < _building_cell_offsets[static_cast<size_t>(mc) + 1U];
                         ++gi) {
                        const auto group = building_view(static_cast<size_t>(gi));
                        if (group.count <= 0 || group.last_output <= 0 ||
                            group.type_id < 0 ||
                            static_cast<size_t>(group.type_id) >=
                                _building_economic_sectors.size())
                            continue;
                        total_out += group.last_output;
                        const int32_t sec = _building_economic_sectors[
                            static_cast<size_t>(group.type_id)];
                        if (sec == 1) ext_out += group.last_output;
                        else if (sec == 2) mfg_out += group.last_output;
                    }
                    if (total_out <= 0) continue;
                    if (ext_out >= (total_out + 1) / 2) {
                        ++extractive_cells;
                        if (first_extractive < 0) first_extractive = mc;
                    }
                    if (mfg_out >= (total_out + 1) / 2) {
                        ++manufacturing_cells;
                        if (first_manufacturing < 0) first_manufacturing = mc;
                    }
                }
            }
            const bool has_split = extractive_cells > 0 && manufacturing_cells > 0 &&
                (extractive_cells > 1 || manufacturing_cells > 1 ||
                 first_extractive != first_manufacturing);
            metrics[FAMILY_METRIC_DISTRICT_HAS_MINE_SMELTER_SPLIT] =
                has_split ? Q16_ONE : 0;
        }

        // 127: River or coastal cells in the administrative district.
        if (requested(FAMILY_METRIC_DISTRICT_WATERWAY_CELL_COUNT)) {
            int32_t water_cells = 0;
            if (in_district) {
                const bool has_river =
                    _building_has_river.size() == static_cast<size_t>(cells);
                const bool has_water =
                    _building_is_water.size() == static_cast<size_t>(cells);
                const bool has_nb =
                    _building_neighbors.size() == static_cast<size_t>(cells) * 6U;
                for (int32_t k = c_begin; k < c_end; ++k) {
                    if (k < 0 || static_cast<size_t>(k) >= _district_cells.size())
                        continue;
                    const int32_t mc = _district_cells[static_cast<size_t>(k)];
                    if (mc < 0 || mc >= cells) continue;
                    bool is_waterway = has_river &&
                        _building_has_river[static_cast<size_t>(mc)] != 0;
                    if (!is_waterway && has_water && has_nb &&
                        _building_is_water[static_cast<size_t>(mc)] == 0) {
                        for (int32_t dir = 0; dir < 6; ++dir) {
                            const int32_t nb = _building_neighbors[
                                static_cast<size_t>(mc) * 6U +
                                static_cast<size_t>(dir)];
                            if (nb >= 0 && nb < cells &&
                                _building_is_water[static_cast<size_t>(nb)] != 0) {
                                is_waterway = true;
                                break;
                            }
                        }
                    }
                    if (is_waterway) ++water_cells;
                }
            }
            metrics[FAMILY_METRIC_DISTRICT_WATERWAY_CELL_COUNT] =
                synergy_count_q16(water_cells);
        }

        // 128 & 129: District dominant sector and share across populated cells (>= 2 cells).
        if (requested(FAMILY_METRIC_DISTRICT_DOMINANT_SECTOR_ID) ||
            requested(FAMILY_METRIC_DISTRICT_DOMINANT_SECTOR_SHARE_Q16)) {
            int32_t best_sector = -1;
            int32_t best_share_q16 = 0;
            if (in_district &&
                _building_cell_offsets.size() == static_cast<size_t>(cells) + 1U) {
                std::array<int32_t, 5> sector_cells{};
                int32_t populated_with_buildings = 0;
                for (int32_t k = c_begin; k < c_end; ++k) {
                    if (k < 0 || static_cast<size_t>(k) >= _district_cells.size())
                        continue;
                    const int32_t mc = _district_cells[static_cast<size_t>(k)];
                    if (mc < 0 || mc >= cells) continue;
                    if (static_cast<size_t>(mc) >= _committed_cells.size() ||
                        _committed_cells[static_cast<size_t>(mc)].population <= 0)
                        continue;
                    std::array<int64_t, 5> counts{};
                    int64_t total_b = 0;
                    for (int32_t gi = _building_cell_offsets[static_cast<size_t>(mc)];
                         gi < _building_cell_offsets[static_cast<size_t>(mc) + 1U];
                         ++gi) {
                        const auto group = building_view(static_cast<size_t>(gi));
                        if (group.count <= 0 || group.type_id < 0 ||
                            static_cast<size_t>(group.type_id) >=
                                _building_economic_sectors.size())
                            continue;
                        const int32_t sec = _building_economic_sectors[
                            static_cast<size_t>(group.type_id)];
                        if (sec >= 0 && sec < 5) {
                            counts[static_cast<size_t>(sec)] += group.count;
                            total_b += group.count;
                        }
                    }
                    if (total_b <= 0) continue;
                    int32_t cell_dom = 0;
                    for (int32_t s = 1; s < 5; ++s) {
                        if (counts[static_cast<size_t>(s)] >
                            counts[static_cast<size_t>(cell_dom)])
                            cell_dom = s;
                    }
                    ++sector_cells[static_cast<size_t>(cell_dom)];
                    ++populated_with_buildings;
                }
                if (populated_with_buildings >= 2) {
                    int32_t best_count = 0;
                    for (int32_t s = 0; s < 5; ++s) {
                        if (sector_cells[static_cast<size_t>(s)] > best_count) {
                            best_count = sector_cells[static_cast<size_t>(s)];
                            best_sector = s;
                        }
                    }
                    if (best_sector >= 0) {
                        best_share_q16 = static_cast<int32_t>(
                            std::clamp<int64_t>(
                                static_cast<int64_t>(best_count) * Q16_ONE /
                                    populated_with_buildings,
                                0, Q16_ONE));
                    }
                }
            }
            if (requested(FAMILY_METRIC_DISTRICT_DOMINANT_SECTOR_ID)) {
                metrics[FAMILY_METRIC_DISTRICT_DOMINANT_SECTOR_ID] =
                    best_sector < 0 ? -Q16_ONE : synergy_count_q16(best_sector);
            }
            if (requested(FAMILY_METRIC_DISTRICT_DOMINANT_SECTOR_SHARE_Q16)) {
                metrics[FAMILY_METRIC_DISTRICT_DOMINANT_SECTOR_SHARE_Q16] =
                    best_share_q16;
            }
        }

        // 130: Distinct natural resource types in non-anchor subordinate cells
        // that are absent at the district anchor cell.
        if (requested(FAMILY_METRIC_DISTRICT_HINTERLAND_COMPLEMENTARY_RESOURCES)) {
            int32_t complementary = 0;
            const auto &stock = resource_stock_lanes();
            const size_t stride = static_cast<size_t>(std::max(0, cells));
            const size_t res_count = stride > 0 ? stock.size() / stride : 0;
            if (in_district && anchor >= 0 && anchor < cells && res_count > 0) {
                for (size_t r = 0; r < res_count; ++r) {
                    if (stock[r * stride + static_cast<size_t>(anchor)] > 0)
                        continue;
                    bool found_sub = false;
                    for (int32_t k = c_begin; k < c_end; ++k) {
                        if (k < 0 || static_cast<size_t>(k) >= _district_cells.size())
                            continue;
                        const int32_t mc = _district_cells[static_cast<size_t>(k)];
                        if (mc < 0 || mc >= cells || mc == anchor) continue;
                        if (stock[r * stride + static_cast<size_t>(mc)] > 0) {
                            found_sub = true;
                            break;
                        }
                    }
                    if (found_sub) ++complementary;
                }
            }
            metrics[FAMILY_METRIC_DISTRICT_HINTERLAND_COMPLEMENTARY_RESOURCES] =
                synergy_count_q16(complementary);
        }
