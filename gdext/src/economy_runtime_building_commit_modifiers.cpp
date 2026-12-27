#include "economy_runtime_building_commit_includes.inc"

namespace pk {

using namespace godot;
using namespace variant_helpers;

namespace {
using Clock = std::chrono::steady_clock;
double elapsed_ms(const Clock::time_point &start) {
    return std::chrono::duration<double, std::milli>(Clock::now() - start).count();
}

constexpr int32_t kEconomyDomain = ModifierApi::ECONOMY;
constexpr int32_t kCountryDomain = ModifierApi::COUNTRY;
constexpr int32_t kCityGroupScope = ModifierApi::GROUP;
int32_t modifier_factor_q16(double factor) {
    if (!std::isfinite(factor) || factor <= 0.0) return 0;
    const double scaled = std::round(factor *
        static_cast<double>(NativeEconomyRuntime::Q16_ONE));
    return static_cast<int32_t>(std::clamp(
        scaled, 0.0, static_cast<double>(std::numeric_limits<int32_t>::max())));
}
} // namespace

int32_t NativeEconomyRuntime::combine_additive_output_q16(
        const double *factors, int32_t count) {
    double delta_sum = 0.0;
    for (int32_t i = 0; i < count; ++i) {
        const double factor = factors[i];
        if (!std::isfinite(factor) || factor <= 0.0) return 0;
        delta_sum += (factor - 1.0);
    }
    const int32_t raw_q16 = modifier_factor_q16(1.0 + delta_sum);
    return std::max<int32_t>(raw_q16, OUTPUT_FACTOR_MIN_Q16);
}

#include "economy_runtime_city_consumption_factors.inc"

void NativeEconomyRuntime::refresh_local_economy_factors() {
    // Family commands target GROUP(cell). Keep just these buckets, including
    // cell 0. Rebuild after removals, restores and magnitude changes.
    auto &local = _local_factors;
    if (_modifier_runtime == nullptr || local.stats.empty()) return;
    const uint64_t version = modifier_api::stat_bucket_version(*_modifier_runtime,
        kEconomyDomain, local.stats.data(), local.stats.size());
    if (local.valid && version == local.version) return;
    std::vector<uint64_t> cells;
    std::vector<int32_t> stats;
    modifier_api::collect_scope_stat_entries(*_modifier_runtime,
        kEconomyDomain, kCityGroupScope, local.stats.data(), local.stats.size(), cells, stats);
    local.values.clear();
    local.cell_flags.assign(_cell_count.get(), 0);
    for (size_t i = 0; i < cells.size(); ++i) {
        if (cells[i] >= static_cast<uint64_t>(_cell_count.get())) continue;
        const int32_t stat = stats[i];
        const bool bias = stat == local.satisfaction ||
            std::find(local.professions.begin(), local.professions.end(), stat) != local.professions.end();
        const double result = modifier_api::effective_value(*_modifier_runtime,
            kEconomyDomain, stat, 0, cells[i], bias ? 0.0 : 1.0);
        const int32_t value = bias ? static_cast<int32_t>(std::round(result))
                                   : modifier_factor_q16(result);
        const int32_t cell = static_cast<int32_t>(cells[i]);
        local.values[LocalEconomyFactors::key(cell, stat)] = value;
        local.cell_flags[cell] |= LocalEconomyFactors::HAS_LOCAL_VALUE;
        if (value != Q16_ONE && std::find(local.household_use.begin(),
                local.household_use.end(), stat) != local.household_use.end()) {
            local.cell_flags[cell] |= LocalEconomyFactors::HAS_HOUSEHOLD_USE;
        }
    }
    local.version = version;
    local.valid = true;
}

int64_t NativeEconomyRuntime::satisfaction_bias_q16(
        int32_t cell, const Signature &signature) const {
    const int64_t local_bp = _local_factors.get(cell, _local_factors.satisfaction, 0) +
        _local_factors.selected(cell, _local_factors.professions, signature.profession_id, 0);
    const int64_t local_bias = local_bp * Q16_ONE / 10000;
    const int32_t country_slot = cell_country_slot(cell);
    if (country_slot < 0) return local_bias;
    const int32_t profession_id = signature.profession_id;
    if (profession_id < 0) {
        if (static_cast<size_t>(country_slot) >=
                _epoch_country_general_satisfaction_bp.size())
            return local_bias;
        return local_bias + static_cast<int64_t>(
            _epoch_country_general_satisfaction_bp[
                static_cast<size_t>(country_slot)]) * Q16_ONE / 10000;
    }
    const size_t professions = _profession_ids.size();
    const size_t index = static_cast<size_t>(country_slot) *
        professions + static_cast<size_t>(profession_id);
    if (professions == 0 ||
            static_cast<size_t>(profession_id) >= professions ||
            index >= _epoch_country_profession_satisfaction_bp.size())
        return local_bias;
    return local_bias + static_cast<int64_t>(
        _epoch_country_profession_satisfaction_bp[index]) * Q16_ONE / 10000;
}

int32_t NativeEconomyRuntime::city_output_factor_for_test(
        int32_t cell, int32_t good_id) const {
    return city_good_output_factor_q16(cell, good_id);
}

int32_t NativeEconomyRuntime::city_good_output_factor_q16(
        int32_t cell, int32_t good_id) const {
    if (good_id < 0 || good_id >= static_cast<int32_t>(
            _city_output_shared_goods_q16.size()))
        return Q16_ONE;
    const int32_t shared = _city_output_shared_goods_q16[
        static_cast<size_t>(good_id)];
    if (cell < 0 || cell + 1 >= static_cast<int32_t>(
            _city_output_cell_offsets.size()))
        return shared;
    const int32_t begin = _city_output_cell_offsets[
        static_cast<size_t>(cell)];
    const int32_t end = _city_output_cell_offsets[
        static_cast<size_t>(cell + 1)];
    const auto first = _city_output_good_indices.begin() + begin;
    const auto last = _city_output_good_indices.begin() + end;
    const auto found = std::lower_bound(first, last, good_id);
    if (found == last || *found != good_id) return shared;
    return _city_output_factors_q16[static_cast<size_t>(
        std::distance(_city_output_good_indices.begin(), found))];
}

bool NativeEconomyRuntime::refresh_city_output_modifier_factors() {
    const size_t cells = static_cast<size_t>(std::max(0, _cell_count.get()));
    const size_t good_count = _good_ids.size();
    const bool shape_valid =
        _city_output_shared_goods_q16.size() == good_count &&
        _city_output_cell_offsets.size() == cells + 1 &&
        _city_output_good_indices.size() == _city_output_factors_q16.size();
    if (_modifier_runtime == nullptr) {
        if (_epoch_city_output_factor_valid && shape_valid) return true;
        _city_output_shared_goods_q16.assign(good_count, Q16_ONE);
        _city_output_cell_offsets.assign(cells + 1, 0);
        _city_output_good_indices.clear();
        _city_output_factors_q16.clear();
        _city_output_scope_cells_scratch.clear();
        _city_output_scope_stat_ids_scratch.clear();
        _epoch_city_output_factor_stat_version = 0;
        _epoch_city_output_factor_valid = true;
        _city_output_shard_cursor = -1;
        return true;
    }

    const uint64_t version = modifier_api::stat_bucket_version(*_modifier_runtime,
        kEconomyDomain, _city_good_output_stat_ids.data(),
        _city_good_output_stat_ids.size());
    // Same rule as the city reader: a shard in flight must keep resuming, so the
    // version gate only short-circuits when no shard is pending.
    if (_city_output_shard_cursor < 0 && _epoch_city_output_factor_valid &&
        shape_valid && _epoch_city_output_factor_stat_version == version) {
        return true;
    }

    _city_output_shared_goods_q16.resize(good_count);
    for (size_t good = 0; good < good_count; ++good) {
        _city_output_shared_goods_q16[good] = modifier_factor_q16(
            modifier_api::effective_value(*_modifier_runtime,
                kEconomyDomain,
                _city_good_output_stat_ids[good], 0,
                std::numeric_limits<uint64_t>::max(), 1.0));
    }

    struct OutputOverride {
        int32_t cell = -1;
        int32_t good = -1;
        int32_t factor_q16 = Q16_ONE;
        bool operator<(const OutputOverride &other) const {
            return cell != other.cell ? cell < other.cell : good < other.good;
        }
    };

    // ── Sharded per-cell query loop (plan §14.3) ───────────────────────────
    //
    // Only this loop is sharded. The sort + carry merge + CSR rebuild below
    // cannot stop mid-way, so the partial `overrides` list has to survive across
    // slices in `_city_output_shard_partial`. Keeping the two readers on
    // separate cursors is what stops the output factors from being updated only
    // on the LAST city shard.
    if (_city_output_shard_cursor < 0 ||
            _city_output_shard_version != version) {
        modifier_api::collect_scope_stat_entries(*_modifier_runtime,
            kEconomyDomain, kCityGroupScope,
            _city_good_output_stat_ids.data(), _city_good_output_stat_ids.size(),
            _city_output_scope_cells_scratch,
            _city_output_scope_stat_ids_scratch);
        _city_output_shard_partial.clear();
        _city_output_shard_partial.reserve(_city_output_scope_cells_scratch.size());
        _city_output_shard_cursor = 0;
        _city_output_shard_version = version;
    }

    std::unordered_map<int32_t, int32_t> good_by_stat;
    good_by_stat.reserve(good_count);
    for (size_t good = 0; good < good_count; ++good)
        good_by_stat.emplace(_city_good_output_stat_ids[good],
                             static_cast<int32_t>(good));

    {
        const int32_t shard_start = _city_output_shard_cursor;
        int32_t &cursor = _city_output_shard_cursor;
        const int32_t total = static_cast<int32_t>(
            std::min(_city_output_scope_cells_scratch.size(),
                     _city_output_scope_stat_ids_scratch.size()));
        while (cursor < total) {
            const size_t entry = static_cast<size_t>(cursor);
            ++cursor;
            const uint64_t scope = _city_output_scope_cells_scratch[entry];
            const auto found = good_by_stat.find(
                _city_output_scope_stat_ids_scratch[entry]);
            if (scope >= cells || found == good_by_stat.end()) continue;
            const int32_t good = found->second;
            const int32_t factor_q16 = modifier_factor_q16(
                modifier_api::effective_value(*_modifier_runtime,
                    kEconomyDomain,
                    _city_good_output_stat_ids[static_cast<size_t>(good)], 0,
                    scope, 1.0));
            if (factor_q16 == _city_output_shared_goods_q16[
                    static_cast<size_t>(good)])
                continue;
            _city_output_shard_partial.push_back(
                {static_cast<int32_t>(scope), good, factor_q16});
            // Yield check after doing one entry, for the same reason the city
            // reader does: stopping before any work livelocks a re-entering
            // caller.
            if (cursor < total &&
                    (cursor - shard_start) >= CITY_FACTOR_SHARD_CELLS) {
                return false;
            }
        }
    }
    _city_output_shard_cursor = -1;

    std::vector<OutputOverride> overrides;
    overrides.reserve(_city_output_shard_partial.size());
    for (const CityOutputOverrideRow &row : _city_output_shard_partial) {
        overrides.push_back({row.cell, row.good, row.factor_q16});
    }
    _city_output_shard_partial.clear();
    std::sort(overrides.begin(), overrides.end());
    _city_output_cell_offsets.assign(cells + 1, 0);
    for (const OutputOverride &entry : overrides)
        ++_city_output_cell_offsets[static_cast<size_t>(entry.cell) + 1];
    for (size_t cell = 1; cell < _city_output_cell_offsets.size(); ++cell)
        _city_output_cell_offsets[cell] += _city_output_cell_offsets[cell - 1];
    _city_output_good_indices.resize(overrides.size());
    _city_output_factors_q16.resize(overrides.size());
    for (size_t index = 0; index < overrides.size(); ++index) {
        _city_output_good_indices[index] = overrides[index].good;
        _city_output_factors_q16[index] = overrides[index].factor_q16;
    }
    _epoch_city_output_factor_stat_version = version;
    _epoch_city_output_factor_valid = true;
    return true;
}

void NativeEconomyRuntime::refresh_building_modifier_factors() {
    const auto factor_refresh_started = Clock::now();
    struct RefreshTimer {
        NativeEconomyRuntime *self;
        const std::chrono::steady_clock::time_point &start;
        ~RefreshTimer() {
            self->_building_factor_refresh_ms += elapsed_ms(start);
        }
    } refresh_timer{this, factor_refresh_started};
    // Groups are only ever appended in place, so growing the cache must keep
    // the existing entries; a full assign() would force every group to
    // recompute its factor whenever a single building finishes construction.
    // The entry carries the full group identity, so a stale slot can never be
    // mistaken for a different group.
    if (_building_factor_cache.size() != building_count())
        _building_factor_cache.resize(building_count(),
                                      BuildingFactorCacheEntry{});
    // Gated on the building output stats alone: an unrelated economy modifier
    // must not invalidate every building group's cached factor.
    const uint64_t mod_version = _modifier_runtime != nullptr
        ? modifier_api::building_output_stat_version(*_modifier_runtime)
        : 0;
    const uint64_t country_mod_version = _modifier_runtime != nullptr
        ? modifier_api::domain_snapshot_version(*_modifier_runtime, kCountryDomain)
        : 0;
    const uint64_t economy_mod_version = _modifier_runtime != nullptr
        ? modifier_api::domain_snapshot_version(*_modifier_runtime, kEconomyDomain)
        : 0;
    if (_modifier_runtime == nullptr) {
        _epoch_family_scoped_output_factor_q16.clear();
        _epoch_family_scoped_output_mod_version = 0;
    } else {
        const size_t family_count = families_store().active.size();
        if (_epoch_family_scoped_output_mod_version != economy_mod_version ||
            _epoch_family_scoped_output_factor_q16.size() != family_count) {
            _epoch_family_scoped_output_factor_q16.resize(family_count, Q16_ONE);
            for (size_t fi = 0; fi < family_count; ++fi) {
                _epoch_family_scoped_output_factor_q16[fi] =
                    family_scoped_output_factor_q16(
                        families_store().handle_for_index(static_cast<int32_t>(fi)));
            }
            _epoch_family_scoped_output_mod_version = economy_mod_version;
        }
    }
    const bool has_family_csr =
        _family_building_offsets.size() == building_count() + 1;
    // exact_building_mod_version 只由 type_id 决定，原来每个 group 各查一次 bucket
    // 版本。组数随存档单调增长，类型数不变，故按类型算一遍复用。-1 表示尚未解析。
    thread_local std::vector<uint64_t> exact_building_mod_version_by_type;
    exact_building_mod_version_by_type.assign(
        _city_building_output_stat_ids.size(),
        std::numeric_limits<uint64_t>::max());
    for (size_t group_index = 0; group_index < building_count();
         ++group_index) {
        const auto group = building_view(static_cast<size_t>(group_index));
        BuildingFactorCacheEntry &cache = _building_factor_cache[group_index];
        const uint8_t count_positive = group.count > 0 ? uint8_t{1} : uint8_t{0};
        const int32_t exact_building_stat_id = group.type_id >= 0 &&
                group.type_id < static_cast<int32_t>(
                    _city_building_output_stat_ids.size())
            ? _city_building_output_stat_ids[static_cast<size_t>(group.type_id)]
            : -1;
        uint64_t exact_building_mod_version = 0;
        if (_modifier_runtime != nullptr && exact_building_stat_id >= 0) {
            uint64_t &memo = exact_building_mod_version_by_type[
                static_cast<size_t>(group.type_id)];
            if (memo == std::numeric_limits<uint64_t>::max())
                memo = modifier_api::stat_bucket_version(*_modifier_runtime,
                    kEconomyDomain, &exact_building_stat_id, 1);
            exact_building_mod_version = memo;
        }
        // 空组无产出，其唯一非平凡输入（family-owned 混合）也已早退成 Q16_ONE。
        // 身份与两个 modifier 版本都没变时，重算结果必然与缓存逐位一致，
        // 于是省掉十几次 epoch 因子查表和一次家族持股遍历。
        if (count_positive == 0 && cache.count_positive == 0 &&
            cache.cell == group.cell && cache.type_id == group.type_id &&
            cache.owner_signature_id == group.owner_signature_id &&
            cache.mod_version == mod_version &&
            cache.exact_building_mod_version == exact_building_mod_version) {
            ++_building_factor_cache_hits;
            ++_building_factor_cache_hits_epoch;
            continue;
        }
        const bool cell_country_valid = _modifier_runtime != nullptr &&
            group.cell >= 0 &&
            group.cell < static_cast<int32_t>(_epoch_cell_country.size());
        const int32_t country_slot = cell_country_valid
            ? _epoch_cell_country[static_cast<size_t>(group.cell)] : -1;
        const uint64_t country_handle = country_slot >= 0 &&
                country_slot < static_cast<int32_t>(_epoch_country_handles.size())
            ? _epoch_country_handles[static_cast<size_t>(country_slot)] : 0;
        const uint8_t has_family_edges = (count_positive != 0 && has_family_csr &&
                _family_building_offsets[group_index] <
                    _family_building_offsets[group_index + 1])
            ? uint8_t{1} : uint8_t{0};
        const int64_t country_factor_q16 = country_slot >= 0 &&
                country_slot < static_cast<int32_t>(
                    _epoch_country_output_factor_q16.size())
            ? _epoch_country_output_factor_q16[
                static_cast<size_t>(country_slot)] : Q16_ONE;
        // AI control and its difficulty multiplier can change without any
        // modifier bucket changing. Check the frozen value on both fast paths.
        if (cache.country_factor_q16 == country_factor_q16 &&
            cache.country_mod_version == country_mod_version &&
            cache.economy_mod_version == economy_mod_version &&
            cache.country_handle == country_handle &&
            cache.cell == group.cell && cache.type_id == group.type_id &&
            cache.owner_signature_id == group.owner_signature_id &&
            cache.count_positive == count_positive &&
            cache.mod_version == mod_version &&
            cache.exact_building_mod_version == exact_building_mod_version) {
            if (has_family_edges == 0 && cache.has_family_edges == 0) {
                ++_building_factor_cache_hits;
                ++_building_factor_cache_hits_epoch;
                continue;
            }
            if (has_family_edges != 0) {
                const int32_t fam_q16 =
                    family_group_owned_output_factor_q16(static_cast<int32_t>(group_index));
                if (cache.family_owned_factor_q16 == fam_q16) {
                    cache.has_family_edges = 1;
                    ++_building_factor_cache_hits;
                    ++_building_factor_cache_hits_epoch;
                    continue;
                }
            }
        }
        const int32_t sector = group.type_id >= 0 &&
                group.type_id < static_cast<int32_t>(_building_types.size())
            ? _building_types[static_cast<size_t>(group.type_id)].economic_sector
            : 2;
        // Sector modifiers are authored for civil sectors only. Military
        // buildings must not inherit the knowledge-sector bucket.
        const bool sector_factor_applicable =
            sector >= 0 && sector < CIVIL_SECTOR_COUNT;
        const int64_t sector_factor_q16 = sector_factor_applicable &&
                country_slot >= 0 &&
                static_cast<size_t>(country_slot) * 5U +
                        static_cast<size_t>(sector) <
                    _epoch_country_sector_output_factor_q16.size()
            ? _epoch_country_sector_output_factor_q16[
                static_cast<size_t>(country_slot) * 5U +
                static_cast<size_t>(sector)] : Q16_ONE;
        int32_t family = -1;
        if (group.type_id >= 0 &&
            group.type_id < static_cast<int32_t>(
                _building_upgrade_family_indices.size())) {
            family = _building_upgrade_family_indices[
                static_cast<size_t>(group.type_id)];
        }
        const bool research_institution = family >= 0 &&
            family < static_cast<int32_t>(_building_upgrade_family_ids.size()) &&
            _building_upgrade_family_ids[static_cast<size_t>(family)] ==
                "research_institution";
        const int64_t research_factor_q16 = research_institution &&
                country_slot >= 0 &&
                country_slot < static_cast<int32_t>(
                    _epoch_country_research_output_factor_q16.size())
            ? _epoch_country_research_output_factor_q16[
                static_cast<size_t>(country_slot)] : Q16_ONE;
        const size_t family_factor_index = static_cast<size_t>(
            std::max(0, country_slot)) * _building_upgrade_family_ids.size() +
            static_cast<size_t>(std::max(0, family));
        const int64_t family_factor_q16 = country_slot >= 0 && family >= 0 &&
                family_factor_index < _epoch_country_family_output_factor_q16.size()
            ? _epoch_country_family_output_factor_q16[family_factor_index]
            : Q16_ONE;
        const size_t building_factor_index = static_cast<size_t>(
            std::max(0, country_slot)) * _building_type_ids.size() +
            static_cast<size_t>(std::max(0, group.type_id));
        const int64_t building_type_factor_q16 = country_slot >= 0 &&
                group.type_id >= 0 &&
                building_factor_index <
                    _epoch_country_building_output_factor_q16.size()
            ? _epoch_country_building_output_factor_q16[building_factor_index]
            : Q16_ONE;
        const int32_t terrain = group.cell >= 0 && group.cell < static_cast<int32_t>(
                _building_terrain.size()) ? _building_terrain[group.cell] : -1;
        const int32_t landform = group.cell >= 0 && group.cell < static_cast<int32_t>(
                _building_landform.size()) ? _building_landform[group.cell] : -1;
        const size_t terrain_index = (static_cast<size_t>(std::max(0, country_slot)) *
                _modifier_terrain_ids.size() + static_cast<size_t>(std::max(0, terrain))) *
                5U + static_cast<size_t>(std::max(0, sector));
        const size_t landform_index = (static_cast<size_t>(std::max(0, country_slot)) *
                _modifier_landform_ids.size() + static_cast<size_t>(std::max(0, landform))) *
                5U + static_cast<size_t>(std::max(0, sector));
        const int64_t terrain_sector_factor_q16 = sector_factor_applicable &&
                country_slot >= 0 && terrain >= 0 &&
                terrain_index < _epoch_country_terrain_sector_output_factor_q16.size()
            ? _epoch_country_terrain_sector_output_factor_q16[terrain_index] : Q16_ONE;
        const int64_t landform_sector_factor_q16 = sector_factor_applicable &&
                country_slot >= 0 && landform >= 0 &&
                landform_index < _epoch_country_landform_sector_output_factor_q16.size()
            ? _epoch_country_landform_sector_output_factor_q16[landform_index] : Q16_ONE;
        const int32_t family_owned_factor_q16 =
            family_group_owned_output_factor_q16(static_cast<int32_t>(group_index));
        const size_t cell_sector_index = static_cast<size_t>(
            std::max(0, group.cell)) * 5U + static_cast<size_t>(std::max(0, sector));
        const int32_t cell_sector_factor_q16 =
            sector_factor_applicable && group.cell >= 0 && cell_sector_index <
                _epoch_cell_sector_output_factor_q16.size()
            ? _epoch_cell_sector_output_factor_q16[cell_sector_index] : Q16_ONE;
        if (cache.country_factor_q16 == country_factor_q16 &&
            cache.sector_factor_q16 == sector_factor_q16 &&
            cache.research_factor_q16 == research_factor_q16 &&
            cache.family_factor_q16 == family_factor_q16 &&
            cache.building_type_factor_q16 == building_type_factor_q16 &&
            cache.terrain_sector_factor_q16 == terrain_sector_factor_q16 &&
            cache.landform_sector_factor_q16 == landform_sector_factor_q16 &&
            cache.family_owned_factor_q16 == family_owned_factor_q16 &&
            cache.cell_sector_factor_q16 == cell_sector_factor_q16 &&
            cache.country_handle == country_handle &&
            cache.mod_version == mod_version &&
            cache.exact_building_mod_version == exact_building_mod_version &&
            cache.output_key == BuildingOutputFactorKey{
                country_slot, group.type_id, terrain, landform, sector} &&
            cache.cell == group.cell &&
            cache.type_id == group.type_id &&
            cache.owner_signature_id == group.owner_signature_id &&
            cache.count_positive == count_positive) {
            ++_building_factor_cache_hits;
            ++_building_factor_cache_hits_epoch;
            continue;
        }
        ++_building_factor_cache_misses;
        ++_building_factor_cache_misses_epoch;
        if (cache.mod_version != mod_version ||
            cache.exact_building_mod_version != exact_building_mod_version)
            ++_building_factor_miss_modver_epoch;
        if (cache.country_factor_q16 != country_factor_q16 ||
            cache.country_handle != country_handle)
            ++_building_factor_miss_country_epoch;
        if (cache.sector_factor_q16 != sector_factor_q16)
            ++_building_factor_miss_sector_epoch;
        if (cache.research_factor_q16 != research_factor_q16)
            ++_building_factor_miss_research_epoch;
        if (cache.cell != group.cell || cache.type_id != group.type_id ||
            cache.owner_signature_id != group.owner_signature_id)
            ++_building_factor_miss_identity_epoch;
        uint64_t modifier_handle = 0;
        int32_t output_factor_q16;
        if (!cell_country_valid) {
            const double unowned_factors[] = {
                static_cast<double>(family_owned_factor_q16) / Q16_ONE,
                static_cast<double>(cell_sector_factor_q16) / Q16_ONE};
            output_factor_q16 = combine_additive_output_q16(
                unowned_factors, 2);
        } else {
            modifier_handle = modifier_api::ensure_building_identity(*_modifier_runtime,
                group.cell, group.type_id, group.owner_signature_id);
            const double building_factor =
                modifier_api::economy_building_output_factor(*_modifier_runtime,
                    modifier_handle, static_cast<uint64_t>(group.cell), sector);
            const double exact_building_factor = exact_building_stat_id >= 0
                ? modifier_api::effective_value(*_modifier_runtime,
                    kEconomyDomain, exact_building_stat_id, 0,
                    static_cast<uint64_t>(group.cell), 1.0)
                : 1.0;
            const double owned_factors[] = {
                static_cast<double>(country_factor_q16) / Q16_ONE,
                static_cast<double>(sector_factor_q16) / Q16_ONE,
                static_cast<double>(research_factor_q16) / Q16_ONE,
                static_cast<double>(family_factor_q16) / Q16_ONE,
                static_cast<double>(building_type_factor_q16) / Q16_ONE,
                static_cast<double>(terrain_sector_factor_q16) / Q16_ONE,
                static_cast<double>(landform_sector_factor_q16) / Q16_ONE,
                static_cast<double>(family_owned_factor_q16) / Q16_ONE,
                static_cast<double>(cell_sector_factor_q16) / Q16_ONE,
                building_factor,
                exact_building_factor};
            output_factor_q16 = combine_additive_output_q16(
                owned_factors, 11);
        }
        buildings_store().modifier_handle.write_scalar(group_index, modifier_handle, market_mutation_sink());
        buildings_store().output_factor_q16.write_scalar(group_index, output_factor_q16, market_mutation_sink());
        cache.country_factor_q16 = country_factor_q16;
        cache.sector_factor_q16 = sector_factor_q16;
        cache.research_factor_q16 = research_factor_q16;
        cache.family_factor_q16 = family_factor_q16;
        cache.building_type_factor_q16 = building_type_factor_q16;
        cache.terrain_sector_factor_q16 = terrain_sector_factor_q16;
        cache.landform_sector_factor_q16 = landform_sector_factor_q16;
        cache.family_owned_factor_q16 = family_owned_factor_q16;
        cache.cell_sector_factor_q16 = cell_sector_factor_q16;
        cache.country_handle = country_handle;
        cache.mod_version = mod_version;
        cache.exact_building_mod_version = exact_building_mod_version;
        cache.country_mod_version = country_mod_version;
        cache.economy_mod_version = economy_mod_version;
        cache.output_key = BuildingOutputFactorKey{
            country_slot, group.type_id, terrain, landform, sector};
        cache.cell = group.cell;
        cache.type_id = group.type_id;
        cache.owner_signature_id = group.owner_signature_id;
        cache.count_positive = count_positive;
        cache.has_family_edges = has_family_edges;
        _building_handle_index_clean = false;
    }
}

int32_t NativeEconomyRuntime::resolve_target_building_output_factor_q16(
        int32_t cell, int32_t type_id, int32_t owner_signature_id) {
    if (_modifier_runtime == nullptr) return Q16_ONE;
    const int32_t country_slot = cell >= 0 &&
            cell < static_cast<int32_t>(_epoch_cell_country.size())
        ? _epoch_cell_country[static_cast<size_t>(cell)] : -1;
    const uint64_t modifier_handle = owner_signature_id >= 0
        ? modifier_api::ensure_building_identity(*_modifier_runtime,
            cell, type_id, owner_signature_id)
        : 0;
    const double country_factor = country_slot >= 0 &&
            country_slot < static_cast<int32_t>(_epoch_country_output_factor_q16.size())
        ? static_cast<double>(_epoch_country_output_factor_q16[
            static_cast<size_t>(country_slot)]) / Q16_ONE
        : 1.0;
    const int32_t sector = type_id >= 0 &&
            type_id < static_cast<int32_t>(_building_types.size())
        ? _building_types[static_cast<size_t>(type_id)].economic_sector : 2;
    const bool sector_factor_applicable =
        sector >= 0 && sector < CIVIL_SECTOR_COUNT;
    const double sector_factor = sector_factor_applicable &&
            country_slot >= 0 &&
            static_cast<size_t>(country_slot) * 5U +
                    static_cast<size_t>(sector) <
                _epoch_country_sector_output_factor_q16.size()
        ? static_cast<double>(_epoch_country_sector_output_factor_q16[
            static_cast<size_t>(country_slot) * 5U +
            static_cast<size_t>(sector)]) / Q16_ONE
        : 1.0;
    int32_t family = -1;
    if (type_id >= 0 &&
        type_id < static_cast<int32_t>(_building_upgrade_family_indices.size())) {
        family = _building_upgrade_family_indices[
            static_cast<size_t>(type_id)];
    }
    const bool research_institution = family >= 0 &&
        family < static_cast<int32_t>(_building_upgrade_family_ids.size()) &&
        _building_upgrade_family_ids[static_cast<size_t>(family)] ==
            "research_institution";
    const double research_factor = research_institution && country_slot >= 0 &&
            country_slot < static_cast<int32_t>(
                _epoch_country_research_output_factor_q16.size())
        ? static_cast<double>(_epoch_country_research_output_factor_q16[
            static_cast<size_t>(country_slot)]) / Q16_ONE
        : 1.0;
    const size_t family_factor_index = static_cast<size_t>(
        std::max(0, country_slot)) * _building_upgrade_family_ids.size() +
        static_cast<size_t>(std::max(0, family));
    const double family_factor = country_slot >= 0 && family >= 0 &&
            family_factor_index < _epoch_country_family_output_factor_q16.size()
        ? static_cast<double>(_epoch_country_family_output_factor_q16[
            family_factor_index]) / Q16_ONE
        : 1.0;
    const size_t building_factor_index = static_cast<size_t>(
        std::max(0, country_slot)) * _building_type_ids.size() +
        static_cast<size_t>(std::max(0, type_id));
    const double building_type_factor = country_slot >= 0 && type_id >= 0 &&
            building_factor_index <
                _epoch_country_building_output_factor_q16.size()
        ? static_cast<double>(_epoch_country_building_output_factor_q16[
            building_factor_index]) / Q16_ONE
        : 1.0;
    const int32_t terrain = cell >= 0 && cell < static_cast<int32_t>(
            _building_terrain.size()) ? _building_terrain[cell] : -1;
    const int32_t landform = cell >= 0 && cell < static_cast<int32_t>(
            _building_landform.size()) ? _building_landform[cell] : -1;
    const size_t terrain_index = (static_cast<size_t>(std::max(0, country_slot)) *
            _modifier_terrain_ids.size() + static_cast<size_t>(std::max(0, terrain))) *
            5U + static_cast<size_t>(std::max(0, sector));
    const size_t landform_index = (static_cast<size_t>(std::max(0, country_slot)) *
            _modifier_landform_ids.size() + static_cast<size_t>(std::max(0, landform))) *
            5U + static_cast<size_t>(std::max(0, sector));
    const double terrain_factor = sector_factor_applicable && country_slot >= 0 && terrain >= 0 &&
            terrain_index < _epoch_country_terrain_sector_output_factor_q16.size()
        ? static_cast<double>(_epoch_country_terrain_sector_output_factor_q16[
            terrain_index]) / Q16_ONE : 1.0;
    const double landform_factor = sector_factor_applicable && country_slot >= 0 && landform >= 0 &&
            landform_index < _epoch_country_landform_sector_output_factor_q16.size()
        ? static_cast<double>(_epoch_country_landform_sector_output_factor_q16[
            landform_index]) / Q16_ONE : 1.0;
    const size_t cell_sector_index = static_cast<size_t>(
        std::max(0, cell)) * 5U + static_cast<size_t>(std::max(0, sector));
    const double cell_sector_factor = sector_factor_applicable && cell >= 0 &&
            cell_sector_index < _epoch_cell_sector_output_factor_q16.size()
        ? static_cast<double>(_epoch_cell_sector_output_factor_q16[
            cell_sector_index]) / Q16_ONE : 1.0;
    const int32_t exact_building_stat_id = type_id >= 0 &&
            type_id < static_cast<int32_t>(
                _city_building_output_stat_ids.size())
        ? _city_building_output_stat_ids[static_cast<size_t>(type_id)] : -1;
    const double exact_building_factor = exact_building_stat_id >= 0
        ? modifier_api::effective_value(*_modifier_runtime,
            kEconomyDomain, exact_building_stat_id, 0,
            static_cast<uint64_t>(cell), 1.0)
        : 1.0;
    const double building_factor = modifier_api::economy_building_output_factor(
        *_modifier_runtime, modifier_handle, static_cast<uint64_t>(cell), sector);
    const double factors[] = {
        country_factor, sector_factor, research_factor, family_factor,
        building_type_factor, terrain_factor, landform_factor,
        cell_sector_factor, building_factor, exact_building_factor};
    return combine_additive_output_q16(factors, 10);
}

int64_t NativeEconomyRuntime::effective_building_output_quantity_for_target(
        int32_t cell, int32_t type_id, int32_t owner_signature_id,
        int32_t good_id, int64_t base_quantity, int64_t utilization_q16,
        int64_t building_days, int64_t &sat) {
    const int32_t output_factor_q16 = resolve_target_building_output_factor_q16(
        cell, type_id, owner_signature_id);
    return effective_building_output_quantity_at(cell,
        output_factor_q16, good_id, base_quantity, utilization_q16,
        building_days, sat);
}

Dictionary NativeEconomyRuntime::cell_sector_output_efficiency(int32_t cell) const {
    Dictionary out;
    if (cell < 0 || cell >= _cell_count.get()) {
        out["ok"] = false;
        out["reason"] = "cell_out_of_range";
        return out;
    }
    const bool owned = cell < static_cast<int32_t>(_epoch_cell_country.size()) &&
        _epoch_cell_country[static_cast<size_t>(cell)] >= 0;
    const int32_t country_slot = owned
        ? _epoch_cell_country[static_cast<size_t>(cell)] : -1;
    const int32_t terrain = cell < static_cast<int32_t>(_building_terrain.size())
        ? static_cast<int32_t>(_building_terrain[static_cast<size_t>(cell)]) : -1;
    const int32_t landform = cell < static_cast<int32_t>(_building_landform.size())
        ? static_cast<int32_t>(_building_landform[static_cast<size_t>(cell)]) : -1;
    PackedInt32Array total_q16;
    PackedInt32Array national_q16;
    PackedInt32Array local_q16;
    PackedByteArray national_applicable;
    uint64_t version = 1469598103934665603ULL;
    const auto mix = [&](uint64_t value) {
        version ^= value;
        version *= 1099511628211ULL;
    };
    mix(static_cast<uint64_t>(_sample_day));
    mix(_committed_generation);
    mix(static_cast<uint64_t>(cell));
    for (int32_t sector = 0; sector < CIVIL_SECTOR_COUNT; ++sector) {
        const auto factor_at = [](const std::vector<int32_t> &table, size_t index) -> double {
            if (index >= table.size()) return 1.0;
            return static_cast<double>(table[index]) / static_cast<double>(Q16_ONE);
        };
        const double country_factor = owned &&
                country_slot >= 0 &&
                country_slot < static_cast<int32_t>(_epoch_country_output_factor_q16.size())
            ? static_cast<double>(_epoch_country_output_factor_q16[
                static_cast<size_t>(country_slot)]) / static_cast<double>(Q16_ONE)
            : 1.0;
        const size_t sector_index = static_cast<size_t>(std::max(0, country_slot)) * 5U +
            static_cast<size_t>(sector);
        const double sector_factor = owned
            ? factor_at(_epoch_country_sector_output_factor_q16, sector_index) : 1.0;
        const size_t terrain_index = (static_cast<size_t>(std::max(0, country_slot)) *
                _modifier_terrain_ids.size() + static_cast<size_t>(std::max(0, terrain))) *
                5U + static_cast<size_t>(sector);
        const size_t landform_index = (static_cast<size_t>(std::max(0, country_slot)) *
                _modifier_landform_ids.size() + static_cast<size_t>(std::max(0, landform))) *
                5U + static_cast<size_t>(sector);
        const double terrain_factor = owned && terrain >= 0
            ? factor_at(_epoch_country_terrain_sector_output_factor_q16, terrain_index) : 1.0;
        const double landform_factor = owned && landform >= 0
            ? factor_at(_epoch_country_landform_sector_output_factor_q16, landform_index) : 1.0;
        const size_t cell_sector_index = static_cast<size_t>(std::max(0, cell)) * 5U +
            static_cast<size_t>(sector);
        const double cell_factor = cell >= 0 &&
                cell_sector_index < _epoch_cell_sector_output_factor_q16.size()
            ? static_cast<double>(_epoch_cell_sector_output_factor_q16[cell_sector_index]) /
                static_cast<double>(Q16_ONE)
            : 1.0;
        // Narrative events write temporary city modifiers on these two stats.
        // Production multiplies them into one building-factor term, then adds
        // (term − 1) with the country and sector factors. The cell total has
        // to do the same, or a local "+15% for 540 days" never leaves ×1.
        static const char *kCitySectorStats[5] = {
            "economy.city.building.agriculture_output_factor",
            "economy.city.building.extractive_output_factor",
            "economy.city.building.manufacturing_output_factor",
            "economy.city.building.energy_output_factor",
            "economy.city.building.knowledge_output_factor",
        };
        double city_factor = 1.0;
        if (owned && _modifier_runtime != nullptr) {
            const uint64_t scope = static_cast<uint64_t>(cell);
            const double city_wide = modifier_api::effective_value(*_modifier_runtime,
                kEconomyDomain, "economy.city.output_factor", 0, scope, 1.0);
            const double city_sector = modifier_api::effective_value(*_modifier_runtime,
                kEconomyDomain, kCitySectorStats[sector], 0, scope, 1.0);
            if (std::isfinite(city_wide) && std::isfinite(city_sector) &&
                    city_wide > 0.0 && city_sector > 0.0)
                city_factor = city_wide * city_sector;
        }
        int32_t total = Q16_ONE;
        int32_t national = Q16_ONE;
        if (owned) {
            const double national_factors[] = {country_factor, sector_factor};
            const double all_factors[] = {
                country_factor, sector_factor, terrain_factor, landform_factor,
                cell_factor, city_factor};
            national = combine_additive_output_q16(national_factors, 2);
            total = combine_additive_output_q16(all_factors, 6);
        } else {
            const double local_only[] = {cell_factor};
            total = combine_additive_output_q16(local_only, 1);
        }
        // Reconcile the displayed local piece so the two deviations add to the
        // total after Q16 rounding. Unowned cells have no national piece.
        const int32_t local = owned
            ? Q16_ONE + (total - national)
            : total;
        total_q16.push_back(total);
        national_q16.push_back(national);
        local_q16.push_back(local);
        national_applicable.push_back(owned ? 1 : 0);
        mix(static_cast<uint64_t>(static_cast<uint32_t>(total)));
        mix(static_cast<uint64_t>(static_cast<uint32_t>(national)));
        mix(static_cast<uint64_t>(static_cast<uint32_t>(local)));
    }
    out["ok"] = true;
    out["cell"] = cell;
    out["owned"] = owned;
    out["sample_day"] = _sample_day;
    out["factor_version"] = static_cast<int64_t>(version);
    out["total_q16"] = total_q16;
    out["national_q16"] = national_q16;
    out["local_q16"] = local_q16;
    out["national_applicable"] = national_applicable;
    return out;
}

} // namespace pk
