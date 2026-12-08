#include "economy_runtime.h"
#include "economy_runtime_variant_helpers.h"

#include <algorithm>
#include <chrono>
#include <numeric>
#include <tuple>

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>

namespace pk {

using namespace godot;
using namespace variant_helpers;

namespace {
using Clock = std::chrono::steady_clock;

double elapsed_ms(const Clock::time_point &start) {
    return std::chrono::duration<double, std::milli>(Clock::now() - start).count();
}
} // namespace

int64_t NativeEconomyRuntime::population_total_for_cell(int32_t cell) const {
    if (cell < 0 ||
        cell >= static_cast<int32_t>(_committed_cells.size()))
        return 0;
    return std::max<int64_t>(0, _committed_cells[cell].population);
}

uint8_t NativeEconomyRuntime::prosperity_tier_for_population(
        int64_t population, uint8_t current) const {
    if (_prosperity_thresholds.empty()) return 0;
    int32_t tier = std::min<int32_t>(
        current, static_cast<int32_t>(_prosperity_thresholds.size()) - 1);
    while (tier + 1 < static_cast<int32_t>(_prosperity_thresholds.size()) &&
           population >= _prosperity_thresholds[tier + 1])
        ++tier;
    while (tier > 0) {
        const int64_t downgrade = (_prosperity_thresholds[tier] *
            _settlement_downgrade_bp + 9999) / 10000;
        if (population >= downgrade) break;
        --tier;
    }
    return static_cast<uint8_t>(tier);
}

std::string NativeEconomyRuntime::settlement_name_for_cell(int32_t cell) const {
    if (cell >= 0 && cell < _cell_count.get()) {
        const auto custom = _settlements.custom_names.find(cell);
        if (custom != _settlements.custom_names.end()) return custom->second;
    }
    return generated_settlement_name_for_cell(cell);
}

std::string NativeEconomyRuntime::generated_settlement_name_for_cell(int32_t cell) const {
    if (cell < 0 || cell >= _cell_count.get() ||
        cell >= static_cast<int32_t>(_settlements.name_active.size()) ||
        _settlements.name_active[cell] == 0) return {};
    const int32_t p = _settlements.prefix[cell];
    const int32_t r = _settlements.root[cell];
    const int32_t s = _settlements.suffix[cell];
    if (r < 0) {
        if (p < 0 ||
            p >= static_cast<int32_t>(_settlement_full_name_text.size()))
            return {};
        std::string value = _settlement_full_name_text[p];
        if (_settlements.disambiguator[cell] > 0)
            value += "\xE8\xB7\xAF" + std::to_string(
                _settlements.disambiguator[cell] + 1);
        return value;
    }
    if (p < 0 || p >= static_cast<int32_t>(_settlement_prefix_text.size()) ||
        r < 0 || r >= static_cast<int32_t>(_settlement_root_text.size()) ||
        s < 0 || s >= static_cast<int32_t>(_settlement_suffix_text.size()))
        return {};
    std::string value = _settlement_prefix_text[p] +
        _settlement_root_text[r] + _settlement_suffix_text[s];
    if (_settlements.disambiguator[cell] > 0)
        value += "\xE8\xB7\xAF" + std::to_string(_settlements.disambiguator[cell] + 1);
    return value;
}

void NativeEconomyRuntime::assign_settlement_name(int32_t cell) {
    if (cell < 0 || cell >= _cell_count.get() ||
        _settlements.name_active[cell] != 0) return;
    const uint64_t full_count = _settlement_full_name_text.size();
    const uint64_t pc = _settlement_prefix_text.size();
    const uint64_t rc = _settlement_root_text.size();
    const uint64_t sc = _settlement_suffix_text.size();
    const uint64_t component_count = pc * rc * sc;
    const uint64_t combinations = full_count + component_count;
    uint64_t hash = 1469598103934665603ULL;
    hash = trace_hash_mix(hash, static_cast<uint64_t>(_seed.get()));
    hash = trace_hash_mix(hash, static_cast<uint32_t>(cell));
    hash = trace_hash_mix(hash, _settlements.name_roll_generation[cell]);
    for (unsigned char ch : _settlement_name_pack_id.get())
        hash = trace_hash_mix(hash, ch);
    const auto weighted_pick = [&](const std::vector<int32_t> &weights,
                                   uint64_t salt) {
        int64_t total = 0;
        for (int32_t weight : weights) total += weight;
        int64_t roll = static_cast<int64_t>(
            trace_hash_mix(hash, salt) % static_cast<uint64_t>(total));
        for (int32_t i = 0; i < static_cast<int32_t>(weights.size()); ++i) {
            if (roll < weights[i]) return i;
            roll -= weights[i];
        }
        return static_cast<int32_t>(weights.size()) - 1;
    };
    const bool choose_full = full_count > 0 &&
        (component_count == 0 ||
         static_cast<int32_t>(trace_hash_mix(hash, 0x4d4f4445ULL) & 0xffffULL) <
            _settlement_full_name_share_q16);
    int32_t p = choose_full
        ? weighted_pick(_settlement_full_name_weights, 0x46554c4cULL)
        : weighted_pick(_settlement_prefix_weights, 0x50524546ULL);
    int32_t r = choose_full ? -1 :
        weighted_pick(_settlement_root_weights, 0x524f4f54ULL);
    int32_t s = choose_full ? -1 :
        weighted_pick(_settlement_suffix_weights, 0x53554646ULL);
    uint64_t flat = choose_full ? static_cast<uint64_t>(p) :
        full_count + (static_cast<uint64_t>(p) * rc +
            static_cast<uint64_t>(r)) * sc + static_cast<uint64_t>(s);
    uint64_t step = (trace_hash_mix(hash, 0x53544550ULL) | 1ULL) % combinations;
    if (step == 0) step = 1;
    while (std::gcd(step, combinations) != 1) {
        step = (step + 2) % combinations;
        if (step == 0) step = 1;
    }
    uint32_t disambiguator = 0;
    std::string name;
    for (uint64_t probe = 0; probe < combinations; ++probe) {
        const uint64_t candidate = (flat + probe * step) % combinations;
        if (candidate < full_count) {
            p = static_cast<int32_t>(candidate);
            r = -1;
            s = -1;
            name = _settlement_full_name_text[p];
        } else {
            const uint64_t component = candidate - full_count;
            p = static_cast<int32_t>(component / (rc * sc));
            const uint64_t tail = component % (rc * sc);
            r = static_cast<int32_t>(tail / sc);
            s = static_cast<int32_t>(tail % sc);
            name = _settlement_prefix_text[p] + _settlement_root_text[r] +
                _settlement_suffix_text[s];
        }
        if (_settlements.active_names.find(name) ==
            _settlements.active_names.end()) {
            _settlement_name_collision_probes += static_cast<int64_t>(probe);
            break;
        }
        name.clear();
    }
    if (name.empty()) {
        std::string base;
        if (flat < full_count) {
            p = static_cast<int32_t>(flat);
            r = -1;
            s = -1;
            base = _settlement_full_name_text[p];
        } else {
            const uint64_t component = flat - full_count;
            p = static_cast<int32_t>(component / (rc * sc));
            const uint64_t tail = component % (rc * sc);
            r = static_cast<int32_t>(tail / sc);
            s = static_cast<int32_t>(tail % sc);
            base = _settlement_prefix_text[p] +
                _settlement_root_text[r] + _settlement_suffix_text[s];
        }
        do {
            ++disambiguator;
            name = base + "\xE8\xB7\xAF" + std::to_string(disambiguator + 1);
        } while (_settlements.active_names.find(name) !=
                 _settlements.active_names.end());
    }
    _settlements.prefix.write_scalar(cell, p, market_mutation_sink());
    _settlements.root.write_scalar(cell, r, market_mutation_sink());
    _settlements.suffix.write_scalar(cell, s, market_mutation_sink());
    _settlements.disambiguator.write_scalar(cell, disambiguator, market_mutation_sink());
    _settlements.name_active.write_scalar(cell, 1, market_mutation_sink());
    _settlements.active_names.emplace(name, cell);
    ++_settlement_names_assigned;
}

void NativeEconomyRuntime::release_settlement_name(int32_t cell) {
    if (cell < 0 || cell >= _cell_count.get() ||
        _settlements.name_active[cell] == 0) return;
    // The generated name stays reserved while a custom name is shown, so a
    // save (which stores generated components) never reloads two cells that
    // share one generated name.
    _settlements.active_names.erase(generated_settlement_name_for_cell(cell));
    const auto custom_name = _settlements.custom_names.find(cell);
    if (custom_name != _settlements.custom_names.end()) {
        _settlements.active_names.erase(custom_name->second);
        _settlements.custom_names.erase(custom_name);
    }
    _settlements.name_active.write_scalar(cell, 0, market_mutation_sink());
    _settlements.prefix.write_scalar(cell, -1, market_mutation_sink());
    _settlements.root.write_scalar(cell, -1, market_mutation_sink());
    _settlements.suffix.write_scalar(cell, -1, market_mutation_sink());
    _settlements.disambiguator.write_scalar(cell, 0, market_mutation_sink());
    _settlements.name_roll_generation.write_scalar(cell, _settlements.name_roll_generation[cell] + 1, market_mutation_sink());
    ++_settlement_names_released;
}

void NativeEconomyRuntime::initialize_settlements_from_population() {
    _settlements.clear(_cell_count.get());
    std::vector<int32_t> cells;
    cells.reserve(_cell_count.get());
    for (int32_t cell = 0; cell < _cell_count.get(); ++cell) cells.push_back(cell);
    for (int32_t cell : cells) {
        const uint8_t tier = prosperity_tier_for_population(
            population_total_for_cell(cell), 0);
        _settlements.tier.write_scalar(cell, tier, market_mutation_sink());
        if (tier >= _settlement_named_tier) assign_settlement_name(cell);
    }
    _settlement_names_assigned = 0;
    _settlement_name_collision_probes = 0;
    _settlements.revision = 1;
}

void NativeEconomyRuntime::update_settlements_for_changed_cells() {
    const auto started = Clock::now();
    std::sort(_population_changed_cells.begin(), _population_changed_cells.end());
    _population_changed_cells.erase(std::unique(
        _population_changed_cells.begin(), _population_changed_cells.end()),
        _population_changed_cells.end());
    SettlementRevision revision;
    for (int32_t cell : _population_changed_cells) {
        if (cell < 0 || cell >= _cell_count.get()) continue;
        const uint8_t before = _settlements.tier[cell];
        const uint8_t after = prosperity_tier_for_population(
            population_total_for_cell(cell), before);
        if (after == before) continue;
        record_annual_event(cell, after > before ? AnnualMetric::SETTLEMENTS_UPGRADED
                                                : AnnualMetric::SETTLEMENTS_DOWNGRADED, 1);
        if (before == 0 && after > 0) record_annual_event(cell, AnnualMetric::SETTLEMENTS_FOUNDED, 1);
        if (before > 0 && after == 0) record_annual_event(cell, AnnualMetric::SETTLEMENTS_LOST, 1);
        _settlements.tier.write_scalar(cell, after, market_mutation_sink());
        _settlements.prosperity_generation.write_scalar(cell, _settlements.prosperity_generation[cell] + 1, market_mutation_sink());
        mark_building_visual_cell(cell);
        if (after > before) ++_prosperity_promotions;
        else ++_prosperity_demotions;
        if (before < _settlement_named_tier &&
            after >= _settlement_named_tier)
            assign_settlement_name(cell);
        else if (before >= _settlement_named_tier &&
                 after < _settlement_named_tier &&
                 _settlements.name_forced[cell] == 0)
            release_settlement_name(cell);
        if (after > before) {
            if (_family_cell_offsets.size() == static_cast<size_t>(_cell_count.get()) + 1) {
                for (int32_t cursor = _family_cell_offsets[cell];
                     cursor < _family_cell_offsets[cell + 1]; ++cursor) {
                    const int32_t family = _family_cell_indices[
                        static_cast<size_t>(cursor)];
                    // city_founder pays "等级提升的本地块": only the branches
                    // that actually live in this cell may collect, otherwise one
                    // promotion pays the family's whole branch network and the
                    // people land in cells whose tier never moved.
                    fire_family_event_once_effect(family,
                        "family.effect.city_founder", cell);
                }
            }
        }
        revision.changes.push_back({
            cell, after, _settlements.name_active[cell]});
    }
    _prosperity_changed_cells += static_cast<int64_t>(revision.changes.size());
    if (!revision.changes.empty()) {
        revision.revision = ++_settlements.revision;
        _settlements.revisions.push_back(std::move(revision));
        while (_settlements.revisions.size() > 8)
            _settlements.revisions.pop_front();
        size_t entries = 0;
        for (const auto &item : _settlements.revisions)
            entries += item.changes.size();
        while (!_settlements.revisions.empty() &&
               entries > static_cast<size_t>(std::max(1, _cell_count.get() * 2))) {
            entries -= _settlements.revisions.front().changes.size();
            _settlements.revisions.pop_front();
        }
    }
    _prosperity_update_ms += elapsed_ms(started);
}

void NativeEconomyRuntime::append_settlement_fields(
        Dictionary &out, int32_t cell) const {
    if (cell < 0 || cell >= _cell_count.get() ||
        cell >= static_cast<int32_t>(_settlements.tier.size())) return;
    const int32_t tier = _settlements.tier[cell];
    out["prosperity_tier"] = tier;
    out["prosperity_id"] = from_utf8(_prosperity_ids[tier]);
    out["prosperity_name"] = from_utf8(_prosperity_names[tier]);
    out["prosperity_generation"] = static_cast<int64_t>(
        _settlements.prosperity_generation[cell]);
    out["settlement_name_active"] =
        _settlements.name_active[cell] != 0;
    out["settlement_name_forced"] =
        _settlements.name_forced[cell] != 0;
    out["settlement_name"] = from_utf8(settlement_name_for_cell(cell));
    out["name_roll_generation"] = static_cast<int64_t>(
        _settlements.name_roll_generation[cell]);
    out["settlement_revision"] = _settlements.revision;
}

Dictionary NativeEconomyRuntime::settlement_rows(
        const std::vector<SettlementChange> &changes, bool full_snapshot) const {
    Dictionary out;
    PackedInt32Array cells;
    PackedByteArray tiers;
    PackedByteArray active;
    PackedStringArray names;
    PackedStringArray pack_ids;
    PackedStringArray prefix_ids;
    PackedStringArray root_ids;
    PackedStringArray suffix_ids;
    PackedInt32Array disambiguators;
    for (const SettlementChange &change : changes) {
        if (change.cell < 0 || change.cell >= _cell_count.get()) continue;
        cells.push_back(change.cell);
        tiers.push_back(_settlements.tier[change.cell]);
        active.push_back(_settlements.name_active[change.cell]);
        names.push_back(from_utf8(settlement_name_for_cell(change.cell)));
        const bool named = _settlements.name_active[change.cell] != 0;
        const bool full_name = named &&
            _settlements.root[change.cell] < 0;
        pack_ids.push_back(named
            ? from_utf8(_settlement_name_pack_id.get()) : String());
        prefix_ids.push_back(named
            ? from_utf8((full_name ? _settlement_full_name_ids[
                _settlements.prefix[change.cell]] : _settlement_prefix_ids[
                _settlements.prefix[change.cell]])) : String());
        root_ids.push_back(named && !full_name
            ? from_utf8(_settlement_root_ids[
                _settlements.root[change.cell]]) : String());
        suffix_ids.push_back(named && !full_name
            ? from_utf8(_settlement_suffix_ids[
                _settlements.suffix[change.cell]]) : String());
        disambiguators.push_back(named
            ? static_cast<int32_t>(_settlements.disambiguator[change.cell])
            : 0);
    }
    out["ok"] = true;
    out["revision"] = _settlements.revision;
    out["full_snapshot"] = full_snapshot;
    out["cell_indices"] = cells;
    out["prosperity_tiers"] = tiers;
    out["name_active"] = active;
    out["settlement_names"] = names;
    out["naming_pack_ids"] = pack_ids;
    out["prefix_ids"] = prefix_ids;
    out["root_ids"] = root_ids;
    out["suffix_ids"] = suffix_ids;
    out["disambiguators"] = disambiguators;
    return out;
}

// ── Player settlement rename ─────────────────────────────────────────────

namespace {
// Shape rules shared by ingress and restore: no leading/trailing blanks, no
// control characters, 1..SETTLEMENT_NAME_MAX_BYTES UTF-8 bytes.
bool settlement_name_shape_valid(const std::string &name, size_t max_bytes) {
    if (name.empty() || name.size() > max_bytes) return false;
    if (name.front() == ' ' || name.back() == ' ') return false;
    for (unsigned char ch : name)
        if (ch < 0x20 || ch == 0x7f) return false;
    return true;
}
} // namespace

Dictionary NativeEconomyRuntime::queue_settlement_rename(
        int32_t cell, int64_t country_handle, const String &name,
        int64_t effective_day, int64_t sequence) {
    Dictionary out;
    // Trim ASCII and ideographic blanks; the stored name never has them.
    const std::string trimmed = to_utf8(name.strip_edges());
    if (cell < 0) {
        out["ok"] = false;
        out["code"] = "settlement_rename_cell_invalid";
        return out;
    }
    if (_country_runtime == nullptr || !country_reads().valid_handle(country_handle)) {
        out["ok"] = false;
        out["code"] = "settlement_rename_country_invalid";
        return out;
    }
    if (!settlement_name_shape_valid(trimmed, SETTLEMENT_NAME_MAX_BYTES)) {
        out["ok"] = false;
        out["code"] = trimmed.empty() ? "settlement_rename_name_empty"
                                      : "settlement_rename_name_invalid";
        return out;
    }
    PendingSettlementRename pending;
    pending.cell = cell;
    pending.country_handle = country_handle;
    pending.name = trimmed;
    pending.effective_day = std::max<int64_t>(0, effective_day);
    pending.sequence = sequence;
    {
        std::lock_guard<std::mutex> lock(_settlement_rename_inbox->mutex);
        pending.order = _settlement_rename_inbox->next_order++;
        _settlement_rename_inbox->pending.push_back(std::move(pending));
    }
    out["ok"] = true;
    out["code"] = "settlement_rename_queued";
    out["queued"] = true;
    out["effective_day"] = effective_day;
    out["sequence"] = sequence;
    return out;
}

Dictionary NativeEconomyRuntime::settlement_rename_results() const {
    PackedInt64Array sequences;
    PackedInt32Array cells;
    PackedInt64Array days;
    PackedStringArray codes;
    {
        std::lock_guard<std::mutex> lock(_settlement_rename_inbox->mutex);
        for (const SettlementRenameResult &result : _settlement_rename_inbox->results) {
            sequences.push_back(result.sequence);
            cells.push_back(result.cell);
            days.push_back(result.day);
            codes.push_back(from_utf8(result.code));
        }
    }
    Dictionary out;
    out["ok"] = true;
    out["sequences"] = sequences;
    out["cells"] = cells;
    out["days"] = days;
    out["codes"] = codes;
    return out;
}

void NativeEconomyRuntime::publish_settlement_name_change(int32_t cell) {
    SettlementRevision revision;
    revision.changes.push_back({
        cell, _settlements.tier[cell], _settlements.name_active[cell]});
    revision.revision = ++_settlements.revision;
    _settlements.revisions.push_back(std::move(revision));
    while (_settlements.revisions.size() > 8)
        _settlements.revisions.pop_front();
    size_t entries = 0;
    for (const auto &item : _settlements.revisions)
        entries += item.changes.size();
    while (!_settlements.revisions.empty() &&
           entries > static_cast<size_t>(std::max(1, _cell_count.get() * 2))) {
        entries -= _settlements.revisions.front().changes.size();
        _settlements.revisions.pop_front();
    }
}

const char *NativeEconomyRuntime::apply_settlement_rename(
        int32_t cell, int64_t country_handle, const std::string &name) {
    if (cell < 0 || cell >= _cell_count.get() ||
        cell >= static_cast<int32_t>(_settlements.name_active.size()) ||
        _settlements.name_active[cell] == 0)
        return "settlement_rename_no_settlement";
    // Only the country that owns the cell on the effective day may rename it.
    if (_country_runtime == nullptr ||
        country_reads().country_handle_for_cell(cell) != country_handle)
        return "settlement_rename_not_owner";
    const std::string generated = generated_settlement_name_for_cell(cell);
    const std::string current = settlement_name_for_cell(cell);
    if (current == name) return "settlement_rename_unchanged";
    const auto taken = _settlements.active_names.find(name);
    if (taken != _settlements.active_names.end() && taken->second != cell)
        return "settlement_rename_duplicate";
    // The generated name stays reserved (see release_settlement_name); only a
    // previous custom name is given back.
    const auto previous = _settlements.custom_names.find(cell);
    if (previous != _settlements.custom_names.end()) {
        _settlements.active_names.erase(previous->second);
        _settlements.custom_names.erase(previous);
    }
    if (name != generated) {
        _settlements.active_names.emplace(name, cell);
        _settlements.custom_names[cell] = name;
    }
    publish_settlement_name_change(cell);
    return "settlement_renamed";
}

void NativeEconomyRuntime::apply_pending_settlement_renames(int64_t day_index) {
    std::vector<PendingSettlementRename> due;
    {
        std::lock_guard<std::mutex> lock(_settlement_rename_inbox->mutex);
        auto &pending = _settlement_rename_inbox->pending;
        if (pending.empty()) return;
        std::vector<PendingSettlementRename> future;
        for (PendingSettlementRename &entry : pending) {
            if (entry.effective_day <= day_index) due.push_back(std::move(entry));
            else future.push_back(std::move(entry));
        }
        pending.swap(future);
    }
    if (due.empty()) return;
    std::stable_sort(due.begin(), due.end(),
        [](const PendingSettlementRename &a, const PendingSettlementRename &b) {
            return std::tie(a.effective_day, a.sequence, a.order) <
                std::tie(b.effective_day, b.sequence, b.order);
        });
    std::vector<SettlementRenameResult> results;
    results.reserve(due.size());
    for (const PendingSettlementRename &entry : due) {
        SettlementRenameResult result;
        result.sequence = entry.sequence;
        result.cell = entry.cell;
        result.day = day_index;
        result.code = apply_settlement_rename(entry.cell, entry.country_handle, entry.name);
        results.push_back(std::move(result));
    }
    std::lock_guard<std::mutex> lock(_settlement_rename_inbox->mutex);
    for (SettlementRenameResult &result : results) {
        _settlement_rename_inbox->results.push_back(std::move(result));
        while (_settlement_rename_inbox->results.size() >
               SETTLEMENT_RENAME_RESULT_CAPACITY)
            _settlement_rename_inbox->results.pop_front();
    }
}

bool NativeEconomyRuntime::install_settlement_custom_names(
        const std::vector<std::pair<int32_t, std::string>> &names,
        std::string &error) {
    // Restore path: every record is validated before anything is installed,
    // and a late conflict puts the previous name set back untouched.
    std::map<int32_t, std::string> next;
    for (const auto &[cell, name] : names) {
        if (cell < 0 || cell >= _cell_count.get() ||
            cell >= static_cast<int32_t>(_settlements.name_active.size()) ||
            _settlements.name_active[cell] == 0 ||
            !settlement_name_shape_valid(name, SETTLEMENT_NAME_MAX_BYTES) ||
            !next.emplace(cell, name).second) {
            error = "save_settlement_custom_name_invalid";
            return false;
        }
    }
    if (next.empty()) return true;
    // Generated names are still reserved from the settlement records, so each
    // custom name only has to be free of every other cell's reserved name.
    const auto saved_active = _settlements.active_names;
    for (const auto &[cell, name] : next) {
        const auto taken = _settlements.active_names.find(name);
        if (taken != _settlements.active_names.end() ||
            !_settlements.active_names.emplace(name, cell).second) {
            _settlements.active_names = saved_active;
            error = "save_settlement_custom_name_duplicate";
            return false;
        }
    }
    _settlements.custom_names = std::move(next);
    return true;
}

} // namespace pk
