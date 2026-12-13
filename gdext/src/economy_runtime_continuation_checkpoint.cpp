#include "economy_authority_transfer.h"
#include "economy_runtime.h"
#include "economy_runtime_owned_state_codec.h"
#include "runtime_checkpoint_wire.h"
#include "runtime_economy_ecp2.h"

#include <algorithm>

namespace pk {
namespace {
constexpr auto structural_fields = [](auto &io, auto &entry) {
    return io.field(entry.opcode) && io.field(entry.source_slot) &&
        io.field(entry.cell) && io.field(entry.signature) &&
        io.field(entry.population) && io.field(entry.funds) &&
        io.field(entry.sequence);
};

constexpr uint32_t PROCUREMENT_CONTINUATION_VERSION = 2u;

// Settlement names the player chose, and renames still waiting for their
// effective day. The block is written only when one of them exists, so a
// world that was never renamed produces the same bytes as before.
constexpr uint32_t SETTLEMENT_NAME_CONTINUATION_VERSION = 1u;
constexpr size_t SETTLEMENT_NAME_WIRE_MAX_BYTES = 63;

struct SettlementNameWire {
    int32_t cell = -1;
    std::vector<uint8_t> text;
};

struct SettlementRenameWire {
    int32_t cell = -1;
    int64_t country_handle = 0;
    std::vector<uint8_t> text;
    int64_t effective_day = 0;
    int64_t sequence = 0;
    uint64_t order = 0;
};

constexpr auto settlement_name_fields = [](auto &io, auto &row) {
    return io.field(row.cell) && io.rows(row.text, checkpoint_scalar);
};

constexpr auto settlement_rename_fields = [](auto &io, auto &row) {
    return io.field(row.cell) && io.field(row.country_handle) &&
        io.rows(row.text, checkpoint_scalar) && io.field(row.effective_day) && io.field(row.sequence) && io.field(row.order);
};

bool settlement_name_wire_text_valid(const std::vector<uint8_t> &text) {
    if (text.empty() || text.size() > SETTLEMENT_NAME_WIRE_MAX_BYTES) return false;
    if (text.front() == ' ' || text.back() == ' ') return false;
    for (uint8_t ch : text)
        if (ch < 0x20 || ch == 0x7f) return false;
    return true;
}

bool parse_settlement_name_block(const std::vector<uint8_t> &block,
        uint64_t &next_order, std::vector<SettlementNameWire> &names,
        std::vector<SettlementRenameWire> &renames, std::string &error) {
    CheckpointReader in{block.data(), block.size()};
    uint32_t version = 0;
    if (!in.field(version) || version != SETTLEMENT_NAME_CONTINUATION_VERSION) {
        error = "economy_settlement_name_checkpoint_version_mismatch";
        return false;
    }
    if (!in.field(next_order) || !in.rows(names, settlement_name_fields) ||
        !in.rows(renames, settlement_rename_fields) || in.cursor != in.size) {
        error = "economy_settlement_name_checkpoint_corrupt";
        return false;
    }
    for (const auto &row : names) {
        if (row.cell < 0 || !settlement_name_wire_text_valid(row.text)) {
            error = "economy_settlement_name_checkpoint_corrupt";
            return false;
        }
    }
    for (const auto &row : renames) {
        if (row.cell < 0 || row.effective_day < 0 ||
            !settlement_name_wire_text_valid(row.text)) {
            error = "economy_settlement_name_checkpoint_corrupt";
            return false;
        }
    }
    return true;
}

constexpr auto procurement_line_fields = [](auto &io, auto &line) {
    return io.field(line.good) && io.rows(line.candidates, checkpoint_scalar) &&
        io.field(line.required) && io.field(line.purchased_total);
};

constexpr auto procurement_state_fields = [](auto &io, auto &state) {
    return io.field(state.country_handle) && io.field(state.policy_enabled) &&
        io.field(state.treasury_share_bp) && io.field(state.research_share_bp) &&
        io.field(state.era_share_bp) && io.field(state.colonization_share_bp) &&
        io.field(state.era_active) && io.rows(state.era_goods, procurement_line_fields) &&
        io.field(state.national_daily) && io.field(state.research_daily) &&
        io.field(state.other_daily) && io.field(state.era_daily) &&
        io.field(state.colonization_daily) && io.field(state.colonization_allowance) &&
        io.field(state.colonization_allowance_day) && io.field(state.era_cash_spent_total) &&
        io.field(state.era_cash_epoch) && io.field(state.era_last_epoch_cash) &&
        io.field(state.research_cash_epoch) && io.field(state.research_cash_last_epoch) &&
        io.field(state.colonization_cash_epoch) && io.field(state.colonization_cash_last_epoch);
};

constexpr auto procurement_update_fields = [](auto &io, auto &update) {
    return io.field(update.kind) && io.field(update.country_handle) && io.field(update.flag) &&
        io.field(update.treasury_share_bp) && io.field(update.research_share_bp) &&
        io.field(update.era_share_bp) && io.field(update.colonization_share_bp) &&
        io.rows(update.goods, checkpoint_scalar) &&
        io.rows(update.candidate_offsets, checkpoint_scalar) &&
        io.rows(update.candidate_goods, checkpoint_scalar) &&
        io.rows(update.quantities, checkpoint_scalar) &&
        update.goods.size() == update.quantities.size() &&
        io.field(update.effective_day) && io.field(update.sequence) && io.field(update.order);
};

constexpr auto pair_fields = [](auto &io, auto &row) {
    return io.field(row.first) && io.field(row.second);
};

template<class Labor>
int64_t archived_living_cost(const Labor &labor, size_t cell) {
    if (cell + 1 >= labor.cell_offsets.size()) return 0;
    int64_t cost = 0;
    // The daily sample is shared across professions. New rows start at zero.
    for (int32_t row = labor.cell_offsets[cell]; row < labor.cell_offsets[cell + 1]; ++row)
        cost = std::max(cost, labor.base_living_cost[row]);
    return cost;
}
} // namespace

void EconomyAuthorityTransfer::append_continuations(
        const NativeEconomyRuntime &runtime, std::vector<uint8_t> &wire) {
    persistence_codec::append_publication_block(wire, capture_resource_continuation(runtime), 9u);
    persistence_codec::append_publication_block(wire, capture_owner_mobility_continuation(runtime), 10u);
    persistence_codec::append_publication_block(wire, capture_cadence_continuation(runtime), 11u);
    persistence_codec::append_publication_block(wire, capture_population_continuation(runtime), 12u);
    persistence_codec::append_publication_block(wire, capture_climate_continuation(runtime), 13u);
    // A command applied after the Economy epoch closes can enqueue structural
    // work for the next epoch. Its committed receipt does not store that work.
    if (!runtime._structural_commands.empty()) {
        CheckpointWriter out;
        out.rows(runtime._structural_commands, structural_fields);
        persistence_codec::append_publication_block(
            wire, out.bytes, persistence_codec::OWNED_PENDING_STRUCTURE_BLOCK);
    }
    if (!runtime._deferred_population_reconcile_cells.empty()) {
        CheckpointWriter out;
        out.rows(runtime._deferred_population_reconcile_cells, checkpoint_scalar);
        persistence_codec::append_publication_block(
            wire, out.bytes, persistence_codec::OWNED_POPULATION_RECONCILE_BLOCK);
    }
    {
        auto &inbox = *runtime._procurement_inbox;
        std::lock_guard<std::mutex> lock(inbox.mutex);
        CheckpointWriter out;
        uint32_t version = PROCUREMENT_CONTINUATION_VERSION;
        out.field(version);
        out.field(inbox.next_order);
        out.rows(runtime._country_procurement, [](auto &io, const auto &entry) {
            return procurement_state_fields(io, entry.second);
        });
        out.rows(inbox.updates, procurement_update_fields);
        out.rows(runtime._country_trade_orders_by_slot, pair_fields);
        out.rows(runtime._epoch_research_daily, checkpoint_scalar);
        persistence_codec::append_publication_block(
            wire, out.bytes, persistence_codec::OWNED_PROCUREMENT_BLOCK);
    }
    {
        auto &inbox = *runtime._settlement_rename_inbox;
        std::lock_guard<std::mutex> lock(inbox.mutex);
        if (!runtime._settlements.custom_names.empty() || !inbox.pending.empty()) {
            std::vector<SettlementNameWire> names;
            for (const auto &entry : runtime._settlements.custom_names) {
                SettlementNameWire row;
                row.cell = entry.first;
                row.text.assign(entry.second.begin(), entry.second.end());
                names.push_back(std::move(row));
            }
            std::vector<SettlementRenameWire> renames;
            for (const auto &entry : inbox.pending) {
                SettlementRenameWire row;
                row.cell = entry.cell;
                row.country_handle = entry.country_handle;
                row.text.assign(entry.name.begin(), entry.name.end());
                row.effective_day = entry.effective_day;
                row.sequence = entry.sequence;
                row.order = entry.order;
                renames.push_back(std::move(row));
            }
            std::stable_sort(renames.begin(), renames.end(),
                [](const SettlementRenameWire &a, const SettlementRenameWire &b) {
                    return a.order < b.order;
                });
            CheckpointWriter out;
            uint32_t version = SETTLEMENT_NAME_CONTINUATION_VERSION;
            out.field(version);
            out.field(inbox.next_order);
            out.rows(names, settlement_name_fields);
            out.rows(renames, settlement_rename_fields);
            persistence_codec::append_publication_block(
                wire, out.bytes, persistence_codec::OWNED_SETTLEMENT_NAME_BLOCK);
        }
    }
    const auto trade = capture_trade_continuation(runtime);
    if (!trade.empty()) {
        persistence_codec::append_publication_block(
            wire, trade, persistence_codec::OWNED_TRADE_PLAN_BLOCK);
    }
    std::vector<std::pair<uint32_t, int64_t>> living_cost_exceptions;
    for (size_t cell = 0; cell < runtime._cell_living_cost_per_capita.size(); ++cell) {
        const int64_t cost = runtime._cell_living_cost_per_capita[cell];
        if (cost != archived_living_cost(runtime._labor_signals, cell))
            living_cost_exceptions.emplace_back(cell, cost);
    }
    if (!living_cost_exceptions.empty()) {
        CheckpointWriter out;
        out.rows(living_cost_exceptions, pair_fields);
        persistence_codec::append_publication_block(
            wire, out.bytes, persistence_codec::OWNED_LIVING_COST_EXCEPTIONS_BLOCK);
    }
}
bool EconomyAuthorityTransfer::validate_continuations(
        const NativeEconomyRuntime &runtime, const RuntimeEconomyEcp2State &state,
        std::string &error) {
    if (!validate_resource_continuation(runtime, state, error) ||
        !validate_owner_mobility_continuation(runtime, state, error) ||
        !validate_cadence_continuation(runtime, state, error) ||
        !validate_population_continuation(runtime, state, error) ||
        !validate_climate_continuation(runtime, state, error)) return false;
    bool structure_present = false;
    const auto wire = persistence_codec::publication_block(
        state.domain_blobs.at(ECP2_DOMAIN_OWNED_STATE),
        persistence_codec::OWNED_PENDING_STRUCTURE_BLOCK, &structure_present);
    if (structure_present) {
        CheckpointReader in{wire.data(), wire.size()};
        std::vector<NativeEconomyRuntime::StructuralCommand> pending;
        if (!in.rows(pending, structural_fields) || in.cursor != in.size) {
            error = "economy_pending_structure_checkpoint_corrupt";
            return false;
        }
        std::vector<int64_t> requests;
        for (const auto &row : pending) {
            // Checkpoints are boundary-only. Unlike a conversion, lane moves
            // are synchronous outside an epoch; no fragment may outlive it.
            if (row.opcode == NativeEconomyRuntime::STRUCTURAL_ARMY_EMBARK ||
                row.opcode == NativeEconomyRuntime::STRUCTURAL_ARMY_DISEMBARK) {
                error = "economy_pending_lane_outside_epoch";
                return false;
            }
            if (row.opcode != NativeEconomyRuntime::COMMAND_MILITARY_CONVERT_COHORT) continue;
            if (row.sequence <= 0 || row.cell < 0 || row.cell >= runtime.cell_count() || row.population <= 0 ||
                row.funds < 0 || row.signature < 0 || row.funds == row.signature ||
                static_cast<size_t>(row.funds) >= runtime._signatures.size() ||
                static_cast<size_t>(row.signature) >= runtime._signatures.size() ||
                runtime._signatures[row.funds].ethnicity_id != runtime._signatures[row.signature].ethnicity_id) {
                error = "economy_pending_conversion_invalid";
                return false;
            }
            requests.push_back(row.sequence);
        }
        std::sort(requests.begin(), requests.end());
        if (std::adjacent_find(requests.begin(), requests.end()) != requests.end()) {
            error = "economy_pending_conversion_duplicate";
            return false;
        }
    }
    bool procurement_present = false;
    const auto procurement = persistence_codec::publication_block(
        state.domain_blobs.at(ECP2_DOMAIN_OWNED_STATE),
        persistence_codec::OWNED_PROCUREMENT_BLOCK, &procurement_present);
    if (procurement_present) {
        CheckpointReader in{procurement.data(), procurement.size()};
        uint32_t version = 0;
        uint64_t next_order = 1;
        std::vector<decltype(runtime._country_procurement)::mapped_type> rows;
        std::vector<NativeEconomyRuntime::PendingProcurementUpdate> updates;
        std::vector<std::pair<uint64_t, int64_t>> trades;
        std::vector<int64_t> research;
        if (!in.field(version) || version != PROCUREMENT_CONTINUATION_VERSION) {
            error = "economy_procurement_checkpoint_version_mismatch";
            return false;
        }
        if (!in.field(next_order) || !in.rows(rows, procurement_state_fields) ||
            !in.rows(updates, procurement_update_fields) ||
            !in.rows(trades, pair_fields) ||
            !in.rows(research, checkpoint_scalar) || in.cursor != in.size) {
            error = "economy_procurement_checkpoint_corrupt";
            return false;
        }
    }
    bool names_present = false;
    const auto names_block = persistence_codec::publication_block(
        state.domain_blobs.at(ECP2_DOMAIN_OWNED_STATE),
        persistence_codec::OWNED_SETTLEMENT_NAME_BLOCK, &names_present);
    if (names_present) {
        uint64_t order = 1;
        std::vector<SettlementNameWire> names;
        std::vector<SettlementRenameWire> renames;
        if (!parse_settlement_name_block(names_block, order, names, renames, error))
            return false;
    }
    return true;
}
bool EconomyAuthorityTransfer::restore_continuations(
        NativeEconomyRuntime &runtime, const RuntimeEconomyEcp2State &state,
        std::string &error) {
    if (!restore_resource_continuation(runtime, state, error) ||
        !restore_owner_mobility_continuation(runtime, state, error) ||
        !restore_cadence_continuation(runtime, state, error) ||
        !restore_population_continuation(runtime, state, error) ||
        !restore_climate_continuation(runtime, state, error)) return false;
    bool structure_present = false;
    const auto wire = persistence_codec::publication_block(
        state.domain_blobs.at(ECP2_DOMAIN_OWNED_STATE),
        persistence_codec::OWNED_PENDING_STRUCTURE_BLOCK, &structure_present);
    CheckpointReader in{wire.data(), wire.size()};
    std::vector<NativeEconomyRuntime::StructuralCommand> pending;
    if (structure_present && (!in.rows(pending, structural_fields) || in.cursor != in.size)) {
        error = "economy_pending_structure_checkpoint_corrupt";
        return false;
    }
    runtime._structural_commands.swap(pending);
    const auto population = persistence_codec::publication_block(
        state.domain_blobs.at(ECP2_DOMAIN_OWNED_STATE),
        persistence_codec::OWNED_POPULATION_RECONCILE_BLOCK);
    CheckpointReader population_in{population.data(), population.size()};
    std::vector<int32_t> cells;
    if (!population_in.rows(cells, checkpoint_scalar) || population_in.cursor != population_in.size)
        cells.clear();
    runtime._deferred_population_reconcile_cells.swap(cells);
    bool procurement_present = false;
    const auto procurement = persistence_codec::publication_block(
        state.domain_blobs.at(ECP2_DOMAIN_OWNED_STATE),
        persistence_codec::OWNED_PROCUREMENT_BLOCK, &procurement_present);
    if (procurement_present) {
        CheckpointReader procurement_in{procurement.data(), procurement.size()};
        uint32_t version = 0;
        uint64_t next_order = 1;
        std::vector<decltype(runtime._country_procurement)::mapped_type> rows;
        std::vector<NativeEconomyRuntime::PendingProcurementUpdate> updates;
        std::vector<std::pair<uint64_t, int64_t>> trades;
        std::vector<int64_t> research;
        if (!procurement_in.field(version) || version != PROCUREMENT_CONTINUATION_VERSION ||
            !procurement_in.field(next_order) ||
            !procurement_in.rows(rows, procurement_state_fields) ||
            !procurement_in.rows(updates, procurement_update_fields) ||
            !procurement_in.rows(trades, pair_fields) ||
            !procurement_in.rows(research, checkpoint_scalar) ||
            procurement_in.cursor != procurement_in.size) {
            error = "economy_procurement_checkpoint_corrupt";
            return false;
        }
        std::map<uint64_t, NativeEconomyRuntime::EconomyProcurementState> next_map;
        for (auto &row : rows)
            next_map.emplace(row.country_handle, std::move(row));
        runtime._country_procurement.swap(next_map);
        runtime._country_trade_orders_by_slot = std::move(trades);
        runtime._epoch_research_daily = std::move(research);
        auto &inbox = *runtime._procurement_inbox;
        std::lock_guard<std::mutex> lock(inbox.mutex);
        inbox.updates = std::move(updates);
        inbox.next_order = next_order;
    }
    bool names_present = false;
    const auto names_block = persistence_codec::publication_block(
        state.domain_blobs.at(ECP2_DOMAIN_OWNED_STATE),
        persistence_codec::OWNED_SETTLEMENT_NAME_BLOCK, &names_present);
    if (names_present) {
        uint64_t order = 1;
        std::vector<SettlementNameWire> names;
        std::vector<SettlementRenameWire> renames;
        if (!parse_settlement_name_block(names_block, order, names, renames, error))
            return false;
        std::vector<std::pair<int32_t, std::string>> custom;
        custom.reserve(names.size());
        for (const auto &row : names)
            custom.emplace_back(row.cell, std::string(row.text.begin(), row.text.end()));
        // The settlement records are already restored, so each cell can be
        // checked for a live name and each custom name for a free slot.
        if (!runtime.install_settlement_custom_names(custom, error)) return false;
        auto &rename_inbox = *runtime._settlement_rename_inbox;
        std::lock_guard<std::mutex> lock(rename_inbox.mutex);
        rename_inbox.pending.clear();
        for (const auto &row : renames) {
            NativeEconomyRuntime::PendingSettlementRename pending;
            pending.cell = row.cell;
            pending.country_handle = row.country_handle;
            pending.name.assign(row.text.begin(), row.text.end());
            pending.effective_day = row.effective_day;
            pending.sequence = row.sequence;
            pending.order = row.order;
            rename_inbox.pending.push_back(std::move(pending));
        }
        rename_inbox.next_order = order;
    }
    restore_trade_continuation(runtime, persistence_codec::publication_block(
        state.domain_blobs.at(ECP2_DOMAIN_OWNED_STATE),
        persistence_codec::OWNED_TRADE_PLAN_BLOCK));
    auto &living_cost = runtime._cell_living_cost_per_capita;
    for (size_t cell = 0; cell < living_cost.size(); ++cell)
        living_cost[cell] = archived_living_cost(runtime._labor_signals, cell);
    const auto exceptions = persistence_codec::publication_block(
        state.domain_blobs.at(ECP2_DOMAIN_OWNED_STATE), persistence_codec::OWNED_LIVING_COST_EXCEPTIONS_BLOCK);
    CheckpointReader costs_in{exceptions.data(), exceptions.size()};
    std::vector<std::pair<uint32_t, int64_t>> costs;
    if (costs_in.rows(costs, pair_fields) && costs_in.cursor == costs_in.size) {
        for (const auto &[cell, cost] : costs)
            if (cell < living_cost.size() && cost >= 0) living_cost[cell] = cost;
    }
    return true;
}
} // namespace pk
