#include "economy_authority_transfer.h"
#include "economy_runtime.h"
#include "economy_runtime_owned_state_codec.h"
#include "economy_runtime_publication_codec.h"
#include "runtime_economy_ecp2.h"

namespace pk {
namespace {
struct Cooldown { int32_t cell, source_group, target_group; int64_t until_day; };
constexpr uint32_t MOBILITY_MAGIC = 0x32424F4Du; // MOB2; impossible legacy count
struct LowReturnRow {
    std::array<int32_t, 3> key;
    int64_t last_day;
    uint16_t days;
};
bool decode(const RuntimeEconomyEcp2State &state, std::vector<Cooldown> &rows,
            std::vector<LowReturnRow> &returns, size_t types, size_t signatures,
            std::string &error) {
    const auto found = state.domain_blobs.find(ECP2_DOMAIN_OWNED_STATE);
    if (found == state.domain_blobs.end()) {
        error = "ecp2_owner_mobility_continuation_missing"; return false;
    }
    const auto wire = persistence_codec::publication_block(found->second, 10u);
    publication_codec::PublicationReader in{wire};
    uint32_t count = 0;
    if (!in.scalar(count)) {
        error = "ecp2_owner_mobility_continuation_invalid"; return false;
    }
    const bool version2 = count == MOBILITY_MAGIC;
    if ((version2 && !in.scalar(count)) || count > (wire.size() - in.cursor) / 20u) {
        error = "ecp2_owner_mobility_continuation_invalid"; return false;
    }
    rows.resize(count);
    for (auto &row : rows) {
        if (!in.scalar(row.cell) || !in.scalar(row.source_group) ||
            !in.scalar(row.target_group) || !in.scalar(row.until_day) ||
            row.cell < 0 || row.cell >= state.envelope.cell_count ||
            row.source_group < 0 || row.target_group < 0 || row.until_day < 0) {
            error = "ecp2_owner_mobility_continuation_invalid"; return false;
        }
    }
    if (version2) {
        uint32_t n = 0;
        if (!in.scalar(n) || n > (wire.size() - in.cursor) / 22u) {
            error = "ecp2_owner_low_return_count"; return false;
        }
        returns.resize(n);
        for (size_t i = 0; i < n; ++i) {
            auto &r = returns[i];
            if (!in.scalar(r.key[0]) || !in.scalar(r.key[1]) ||
                !in.scalar(r.key[2]) || !in.scalar(r.last_day) || !in.scalar(r.days) ||
                r.key[0] < 0 || r.key[0] >= state.envelope.cell_count ||
                static_cast<size_t>(r.key[1]) >= types ||
                static_cast<size_t>(r.key[2]) >= signatures ||
                r.last_day < 0 || r.last_day > state.envelope.current_day ||
                r.days == 0 || r.days > 90 || (i && !(returns[i - 1].key < r.key))) {
                error = "ecp2_owner_low_return_invalid"; return false;
            }
        }
    }
    if (in.cursor != wire.size()) {
        error = "ecp2_owner_mobility_continuation_trailing"; return false;
    }
    return true;
}
} // namespace

std::vector<uint8_t> EconomyAuthorityTransfer::capture_owner_mobility_continuation(
        const NativeEconomyRuntime &runtime) {
    publication_codec::PublicationWriter out;
    uint32_t count = static_cast<uint32_t>(runtime._owner_mobility_cooldowns.size());
    uint32_t magic = MOBILITY_MAGIC;
    out.scalar(magic);
    out.scalar(count);
    // Keep the exact owner order, including expired rows. No pruning on save.
    for (auto row : runtime._owner_mobility_cooldowns) {
        out.scalar(row.cell); out.scalar(row.source_group);
        out.scalar(row.target_group); out.scalar(row.until_day);
    }
    uint32_t n = static_cast<uint32_t>(runtime._owner_low_returns.size());
    out.scalar(n);
    for (const auto &entry : runtime._owner_low_returns) {
        auto key = entry.first;
        auto value = entry.second;
        for (auto &id : key) out.scalar(id);
        out.scalar(value.last_day);
        out.scalar(value.days);
    }
    return std::move(out.bytes);
}

bool EconomyAuthorityTransfer::validate_owner_mobility_continuation(
        const NativeEconomyRuntime &runtime, const RuntimeEconomyEcp2State &state,
        std::string &error) {
    std::vector<Cooldown> rows;
    std::vector<LowReturnRow> returns;
    return decode(state, rows, returns, runtime._building_types.size(),
                  runtime._signatures.size(), error);
}

bool EconomyAuthorityTransfer::restore_owner_mobility_continuation(
        NativeEconomyRuntime &runtime, const RuntimeEconomyEcp2State &state,
        std::string &error) {
    std::vector<Cooldown> rows;
    std::vector<LowReturnRow> returns;
    if (!decode(state, rows, returns, runtime._building_types.size(),
                runtime._signatures.size(), error)) return false;
    runtime._owner_low_returns.clear();
    for (const auto &r : returns)
        runtime._owner_low_returns.emplace_hint(runtime._owner_low_returns.end(), r.key,
            NativeEconomyRuntime::OwnerLowReturn{r.last_day, r.days});
    runtime._owner_mobility_cooldowns.clear();
    runtime._owner_mobility_cooldowns.reserve(rows.size());
    for (const auto &row : rows)
        runtime._owner_mobility_cooldowns.push_back(
            {row.cell, row.source_group, row.target_group, row.until_day});
    runtime._owner_mobility_cooldown_index.clear();
    runtime._owner_mobility_cooldown_index_dirty = true;
    runtime._owner_mobility_cooldowns_pruned_day = -1;
    return true;
}
} // namespace pk
