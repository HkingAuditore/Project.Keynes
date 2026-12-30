#pragma once

// Public peer surface; each free function forwards to one runtime member.
#include <array>
#include <cstddef>
#include <cstdint>
#include <limits>
#include <memory>
#include <string>
#include <vector>

#include "country_read_view.h"
#include "country_fiscal_return_intent.h"
#include "country_procurement_intent.h"

namespace godot { class Dictionary; class PackedInt32Array; }

namespace pk {
class NativeCountryRuntime;
struct RuntimeCountryPodSnapshot;

// Published from the sealed research procurement pass. Quantity fields use
// goods units; the offer EMA is daily, demand and settlement are epoch totals.
struct CountryAiResearchMarket {
    uint8_t observed = 0;
    int32_t markets = 0;
    int64_t offered_daily = 0, stock = 0, requested = 0, delivered = 0, demand = 0;
    bool valid() const {
        if (!observed) return !markets && !offered_daily && !stock && !requested && !delivered && !demand;
        return observed==1 && markets>=0 && offered_daily>=0 && stock>=0 &&
            delivered>=0 && requested>=delivered && demand>=0 && (markets || (!stock && !requested));
    }
};

// Committed Economy facts, published once per Economy commit. Money flows are
// per day: an Economy batch spans a variable number of days.
struct CountryAiEconomyRow {
    uint64_t country_handle = 0;
    int64_t population = 0;
    int32_t satisfaction_q16 = 0;
    int32_t essentials_q16 = 0;
    int64_t tax_paid = 0;
    int64_t subsidy_received = 0;
    int64_t income = 0;
    int64_t expense = 0;
    int32_t family_count = 0;
    int32_t expeditions_active = 0;
    uint32_t ai_colonization_failures = 0;
    uint32_t ai_colonization_started = 0;
    // Food-flow carrying capacity over owned cells, in persons. Births slow
    // once a cell's population passes ~90% of its K_eff, so the load is
    // population-weighted: a one-person colony must not dominate it.
    int64_t carrying_k_eff = 0;
    int64_t carrying_k_geo = 0;
    int32_t carrying_load_q16 = 0;
    // Population share below COUNTRY_AI_HUNGRY_ESSENTIALS_Q16; the mean
    // essentials value hides one starving cell.
    int32_t hungry_share_q16 = 0;
    CountryAiResearchMarket research_market;
};

struct CountryAiTreasuryBuildCandidate {
    uint64_t country_handle = 0;
    int32_t cell = -1;
    int32_t type_id = -1;
    int64_t cash_required = 0;
    int64_t score = 0;
    uint8_t is_food = 0;
    bool valid() const {
        return country_handle != 0 && cell >= 0 && type_id >= 0 &&
            cash_required >= 0 && score > 0 && is_food <= 1;
    }
};

struct CountryAiEconomyDigest {
    uint64_t revision = 0;
    int64_t commit_day = -1;
    std::vector<CountryAiEconomyRow> rows; // sorted by country_handle
    // Indexed like the Country business-tax items: 1 when the building type
    // has a survival-food output.
    std::vector<uint8_t> food_building_types;
    // Per-map-cell living population at digest publish (0 for empty/unowned).
    // Used by colonize reinforce to find thin own-territory outposts.
    std::vector<int64_t> cell_population;
    // Settlement facts for evaluating a new seat, not authority to create a family.
    enum DistrictFacts : uint8_t { SECTORS = 31, MILESTONE = 32, FAMILY_ROOM = 64, REGIONAL = 128 };
    std::vector<uint8_t> district_facts;
    // Top treasury-sponsored civil construction candidates for countries whose
    // regime grants CAP_TREASURY_CONSTRUCTION and blocks private investment.
    // Sorted by (country_handle asc, score desc, is_food desc, cash_required asc, cell asc, type_id asc).
    std::vector<CountryAiTreasuryBuildCandidate> treasury_build_candidates;
    const CountryAiEconomyRow *find(uint64_t handle) const;
};

// EffectRuntime's country adapter uses this POD ABI.  `payload` is
// precompiled by the Effect catalog: [cell|aux], [domain|position], four
// packed int16 research weights, and tax kind/item/rate respectively.
struct CountryEffectCommand {
    int32_t opcode = 0;
    int64_t effective_day = 0;
    int64_t sequence = 0;
    uint64_t target_handle = 0;
    uint32_t target_generation = 0;
    int64_t value = 0;
    std::array<int64_t, 4> payload{};
    uint64_t idempotency_key = 0;
    const char *stable_id = nullptr;
    const char *display_name = nullptr;
    // Trigger deliveries keep the request IDs used by the existing Country boundary.
    bool trigger_delivery = false;
};
struct CountryApi {
    // v17: persistent Administrative Districts (center cells + district tax policies).
    // v18: manual cell assignment (locked cells) and the administrative cash spend counter.
    // v19: multi-slot political laws (slot_count + per-country slot law indices) and private investment capability.
    // v20: administrative district macro decrees (population guidance + industry sector priority) gated by CAP_DISTRICT_DECREES.
    // v21: validate and migrate conflicting political-law combinations.
    // v22: manual independent-cell releases and processed district-radius baselines.
    // v23: cumulative goods consumed directly from country treasury.
    static constexpr int32_t SCHEMA_VERSION = 23;
    static constexpr uint32_t CAP_TREASURY_CONSTRUCTION = 1u << 0u;
    static constexpr uint32_t CAP_DOMESTIC_FREE_MIGRATION = 1u << 1u;
    static constexpr uint32_t CAP_PRIVATE_INVESTMENT = 1u << 2u;
    static constexpr uint32_t CAP_DISTRICT_DECREES = 1u << 3u;
    static constexpr int64_t MONEY_SCALE = 10000;
    static constexpr int64_t GOODS_SCALE = 1000;
    // Manual boundary adjustments are free of charge (0 currency units).
    // admin_cash_spent_total is retained in persistence and economy money audit
    // for backward compatibility with older saves.
    static constexpr int64_t ADMIN_DISTRICT_BOUNDARY_CHANGE_COST_UNITS = 0;
    static constexpr int64_t ADMIN_DISTRICT_BOUNDARY_CHANGE_COST =
        ADMIN_DISTRICT_BOUNDARY_CHANGE_COST_UNITS * MONEY_SCALE;
    static constexpr int32_t NEUTRAL_SLOT = -1;
    // Percent mode: signed basis points. Positive taxes are capped at 100%,
    // while subsidies may reach 1000%. Absolute mode: signed currency per
    // countable unit. INT32_MIN is reserved for inheritance on both lanes.
    static constexpr int32_t TAX_RATE_MIN_BP = -100000;
    static constexpr int32_t TAX_RATE_MAX_BP = 10000;
    static constexpr int32_t TAX_ABSOLUTE_MIN = -1000000000;
    static constexpr int32_t TAX_ABSOLUTE_MAX = 1000000000;
    static constexpr int32_t TAX_RATE_INHERIT =
        std::numeric_limits<int32_t>::min();
    static constexpr int32_t TAX_MODE_INHERIT =
        std::numeric_limits<int32_t>::min();

    enum TaxKind : int32_t {
        TAX_INCOME = 0,
        TAX_TRANSACTION = 1,
        TAX_CONSUMPTION = TAX_TRANSACTION, // Compatibility alias.
        TAX_BUSINESS = 2,
        TAX_IMPORT = 3,
        TAX_EXPORT = 4,
        TAX_KIND_COUNT = 5,
    };

    enum TaxAssessmentMode : int32_t {
        TAX_MODE_PERCENT_BP = 0,
        TAX_MODE_ABSOLUTE = 1,
    };

    enum CommandOpcode : int32_t {
        COMMAND_CREATE_COUNTRY = 1,
        COMMAND_RENAME_COUNTRY = 2,
        COMMAND_TRANSFER_TERRITORY = 3,
        COMMAND_GRANT_TECHNOLOGY = 4,
        COMMAND_SET_RESEARCH_WEIGHTS = 5,
        COMMAND_ENQUEUE_RESEARCH = 6,
        COMMAND_REMOVE_RESEARCH = 7,
        COMMAND_MOVE_RESEARCH = 8,
        COMMAND_SET_RESEARCH_AUTO_PURCHASE = 9,
        COMMAND_REVEAL_ALL_TECHNOLOGIES = 10,
        COMMAND_SET_TAX_DEFAULT = 11,
        COMMAND_SET_TAX_OVERRIDE = 12,
        COMMAND_CLEAR_TAX_OVERRIDE = 13,
        // Internal/domain command: static map/event evidence becomes
        // country-owned research knowledge at the country command boundary.
        COMMAND_DISCOVER_COUNTRY_SIGNAL = 14,
        COMMAND_SET_CELL_TAX_DEFAULT = 15,
        COMMAND_CLEAR_CELL_TAX_DEFAULT = 16,
        COMMAND_SET_CELL_TAX_OVERRIDE = 17,
        COMMAND_CLEAR_CELL_TAX_OVERRIDE = 18,
        COMMAND_CLEAR_CELL_TAX_POLICY = 19,
        // Effect-only territorial acquisition used by family expeditions.
        // Unlike TRANSFER_TERRITORY this is compare-and-set: the command is
        // rejected unless the committed/staged owner is still neutral.
        COMMAND_CLAIM_UNOWNED_TERRITORY = 20,
        // Era advancement: aux = good dense id, value = GOODS_SCALE quantity.
        // Validated against the staged treasury (earlier commands in the same
        // batch included); insufficient stock rejects the whole batch. The
        // consumed quantity feeds a transient per-country sink counter that
        // Economy treats like research consumption in the goods audit.
        COMMAND_CONSUME_TREASURY_GOODS = 21,
        // 22/25/26 are reserved (cell controller lives in Military) and are
        // rejected at admission as country_command_opcode_unsupported.
        COMMAND_RESERVED_22 = 22,
        // Military v1 peace/annex commands. Receiver/annexer handle is packed
        // as cell = receiver slot, aux = receiver generation, i.e.
        // ((uint64)aux << 32) | (uint32)cell. Transfers move
        // min(available balance, value) and conserve totals exactly.
        COMMAND_TRANSFER_CASH_BETWEEN_COUNTRIES = 23,   // value = MONEY_SCALE
        COMMAND_TRANSFER_GOODS_BETWEEN_COUNTRIES = 24,  // domain = good, value = GOODS_SCALE
        COMMAND_RESERVED_25 = 25,
        COMMAND_RESERVED_26 = 26,
        // target_handle = victim. Atomic within the batch: all territory,
        // cash and goods move to the annexer; the victim becomes inactive
        // with generation + 1, so later commands holding the old handle are
        // rejected as country_handle_invalid.
        COMMAND_ANNEX_COUNTRY = 27,
        COMMAND_SET_POLITICAL_REGIME = 28,
        // Administrative districts (PKCN v17).
        COMMAND_ADD_ADMIN_DISTRICT = 29,
        COMMAND_REMOVE_ADMIN_DISTRICT = 30,
        COMMAND_SET_DISTRICT_TAX_DEFAULT = 31,
        COMMAND_SET_DISTRICT_TAX_OVERRIDE = 32,
        COMMAND_CLEAR_DISTRICT_TAX_OVERRIDE = 33,
        COMMAND_CLEAR_DISTRICT_TAX_POLICY = 34,
        COMMAND_MOVE_ADMIN_DISTRICT = 35,
        COMMAND_RENAME_ADMIN_DISTRICT = 36,
        COMMAND_CLEAR_DISTRICT_TAX_DEFAULT = 37,
        // Manual cell assignment (PKCN v18). ASSIGN: cell + aux = district_id;
        // CLEAR: cell (removes the cell from its district to become independent).
        COMMAND_ASSIGN_CELL_TO_DISTRICT = 38,
        COMMAND_CLEAR_CELL_DISTRICT_ASSIGNMENT = 39,
        COMMAND_ADMIN_DISTRICT_LAST = COMMAND_CLEAR_CELL_DISTRICT_ASSIGNMENT,
        // Political capital. cell = the new capital. The protected capital
        // district keeps its id, name and tax policy and moves its seat here.
        COMMAND_MOVE_CAPITAL = 40,
        // Administrative district macro decrees (PKCN v20, gated by CAP_DISTRICT_DECREES).
        COMMAND_SET_DISTRICT_POPULATION_DECREE = 41,
        COMMAND_SET_DISTRICT_INDUSTRY_DECREE = 42,
        COMMAND_OPCODE_MAX = COMMAND_SET_DISTRICT_INDUSTRY_DECREE,
    };

    static constexpr bool command_opcode_reserved(int32_t opcode) {
        return opcode == COMMAND_RESERVED_22 || opcode == COMMAND_RESERVED_25 ||
               opcode == COMMAND_RESERVED_26;
    }

    enum AssetOperation : int32_t {
        ECONOMY_ASSET_RESEARCH_PURCHASE = 1,
        ECONOMY_ASSET_FISCAL_RESERVE = 2,
        ECONOMY_ASSET_FISCAL_RETURN = 3,
        ECONOMY_ASSET_FISCAL_COLLECT = 4,
        ECONOMY_ASSET_CASH_TO_COHORT = 5,
        ECONOMY_ASSET_CASH_FROM_COHORT = 6,
        ECONOMY_ASSET_GOOD_TO_MARKET = 7,
        ECONOMY_ASSET_GOOD_FROM_MARKET = 8,
        ECONOMY_ASSET_TREASURY_SPEND = 9,
    };
    enum AssetTransactionStatus : int32_t {
        ECONOMY_ASSET_CREATED = 1,
        ECONOMY_ASSET_COUNTRY_PREPARED = 2,
        ECONOMY_ASSET_PEER_PREPARED = 3,
        ECONOMY_ASSET_COMMIT_DECIDED = 4,
        ECONOMY_ASSET_COUNTRY_APPLIED = 5,
        ECONOMY_ASSET_PEER_APPLIED = 6,
        ECONOMY_ASSET_COMPLETED = 7,
        ECONOMY_ASSET_REJECTED = 8,
        // Explicit asynchronous bridge states.  The legacy values above are
        // retained for compatibility with the synchronous accounting report.
        ECONOMY_ASSET_AWAITING_PEER_PREPARED = 9,
        ECONOMY_ASSET_AWAITING_PEER_APPLIED = 10,
        ECONOMY_ASSET_FAULTED = 11,
    };

    // Minimal cross-section authority for an era reward. The complete frozen
    // alternatives remain in PKEF; PKCN stores only this reference/state so a
    // restore can reject orphaned or contradictory offers.
    struct EraRewardReference {
        int64_t plan_id = 0;
        int64_t offer_generation = 0;
        int32_t milestone_technology = -1;
        int32_t status = 0;
    };
};
using CountryEconomySnapshot = CountryReadView::Snapshot;

namespace country_api {
godot::Dictionary submit_commands(NativeCountryRuntime &country, const godot::Dictionary &batch);
// ---- Military (world_ext_military*.cpp, world_ext_economy_military.cpp)
bool copy_economy_snapshot(const NativeCountryRuntime &country, CountryEconomySnapshot &out);
int64_t cash_for_slot(const NativeCountryRuntime &country, int32_t country_slot);
bool has_technology(const NativeCountryRuntime &country, int32_t country_slot, int32_t technology_id);
bool has_completed_technology(const NativeCountryRuntime &country, int64_t handle, int32_t technology);
godot::Dictionary submit_observation_batch(NativeCountryRuntime &country, int64_t handle,
    const godot::PackedInt32Array &cells, const godot::PackedInt32Array &signals, int64_t effective_day);
uint32_t political_regime_capabilities(const NativeCountryRuntime &country, int32_t country_slot);
int32_t political_regime_id(const NativeCountryRuntime &country, int32_t country_slot);
int32_t country_slot_for_cell(const NativeCountryRuntime &country, int32_t cell);
bool valid_handle(const NativeCountryRuntime &country, int64_t handle);
int64_t last_committed_day(const NativeCountryRuntime &country);
bool sync_store_writes_forbidden(const NativeCountryRuntime &country);

// ---- Economy (economy_runtime.cpp, economy_runtime_annual.cpp, economy_runtime_building_employment.cpp, economy_runtime_building_investment.cpp, economy_runtime_building_production.cpp, economy_runtime_colonization_kit.cpp, economy_runtime_diagnostics.cpp, economy_runtime_fiscal.cpp, economy_runtime_internal_external_types.inc, economy_runtime_market.cpp, economy_runtime_military_view.cpp, economy_runtime_persistence_read.cpp, economy_runtime_persistence_write.cpp, economy_runtime_procurement.cpp, economy_runtime_queries_market_building.cpp, economy_runtime_trade.cpp, runtime_economy_army_personnel.cpp)
CountryReadView read_view(const NativeCountryRuntime &country);
CountryFiscalReturnPort fiscal_return_port(NativeCountryRuntime &country);
CountryProcurementPort procurement_port(NativeCountryRuntime &country);
bool economy_available(const NativeCountryRuntime &country);
int64_t country_handle_for_cell(const NativeCountryRuntime &country, int32_t cell);

// ---- Effect (effect_runtime.cpp)
bool discovers_signal(int32_t opcode, int64_t operand, int32_t signal);
bool submit_effect_commands_pod(NativeCountryRuntime &country, const CountryEffectCommand *commands, size_t count, std::vector<int64_t> &request_ids, std::string &error);
void drain_effect_host_command_receipts(NativeCountryRuntime &country);
bool effect_command_result_pod(const NativeCountryRuntime &country, int64_t request_id, bool &complete, bool &ok, std::string &reason);
bool has_pending_effect_commands(const NativeCountryRuntime &country);
godot::Dictionary country_snapshot(const NativeCountryRuntime &country, int64_t handle);
godot::Dictionary treasury_snapshot(const NativeCountryRuntime &country, int64_t handle);
godot::Dictionary research_snapshot(const NativeCountryRuntime &country, int64_t handle);
godot::Dictionary research_signal_snapshot(const NativeCountryRuntime &country, int64_t handle);
void set_era_reward_reference_pod(NativeCountryRuntime &country, int64_t plan_id, int64_t offer_generation, int32_t milestone_technology, int32_t status);
CountryApi::EraRewardReference era_reward_reference_pod(const NativeCountryRuntime &country);
std::shared_ptr<const NativeCountryRuntime> copy_committed_read_view(
    const NativeCountryRuntime &country, const RuntimeCountryPodSnapshot &snapshot);
int64_t world_seed(const NativeCountryRuntime &country);

// ---- Ideology (ideology_runtime.cpp)
bool has_research_signal(const NativeCountryRuntime &country, int32_t country_slot, int32_t signal_id);

// ---- Modifier (modifier_runtime.cpp)
} // namespace country_api
} // namespace pk
