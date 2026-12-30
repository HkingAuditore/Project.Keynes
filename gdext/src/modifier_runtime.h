#pragma once

#include <array>
#include <cstdint>
#include <deque>
#include <queue>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/variant.hpp>

#include "modifier_api.h"
#include "runtime_modifier_pod.h"
#include "effect_magnitude.h"
// ADR02: the derived cell layer is a SEPARATE member, never part of `_stores`,
// because `apply_pod_snapshot` rebuilds every store from scratch.
#include "derived_cell_layer.h"

namespace pk {

class NativeCountryRuntime;
class NativeEconomyRuntime;

// Shared native implementation. Each authority domain owns an independent Store;
// catalog strings are resolved only at the Godot/save boundary.
class ModifierRuntime : public ModifierApi {
public:
    static constexpr int32_t PROTOCOL_VERSION = 2;
    static constexpr int32_t SAVE_SCHEMA_VERSION = 3;
    static constexpr int64_t PERMANENT_EXPIRY = -1;
    static constexpr int32_t Q16_ONE = ModifierApi::Q16_ONE;
    // Shared with the EFFECT worker's plan path via effect_magnitude.h: the two
    // sides multiply the same per-instance scale and must clamp identically.
    static constexpr int32_t MAX_MAGNITUDE_Q16 = ModifierApi::MAX_MAGNITUDE_Q16;
    static_assert(MAX_MAGNITUDE_Q16 == EFFECT_MAX_MAGNITUDE_Q16,
                  "ModifierApi magnitude ceiling must match effect_magnitude.h");

    using Domain = ModifierApi::Domain;
    using Scope = ModifierApi::Scope;
    using Operation = ModifierApi::Operation;
    using CommandOpcode = ModifierApi::CommandOpcode;
    using NativeCommand = ModifierApi::NativeCommand;
    using ResolvedTerm = ModifierApi::ResolvedTerm;
    enum StackPolicy : int32_t { INDEPENDENT = 0, UNIQUE_SOURCE = 1, STACK_REFRESH = 2 };
    enum EventKind : int32_t {
        EVENT_APPLY = 1, EVENT_REPLACE = 2, EVENT_STACK = 3, EVENT_REFRESH = 4,
        EVENT_REMOVE = 5, EVENT_EXPIRE = 6, EVENT_TARGET_CLEANUP = 7,
        EVENT_REJECT = 8, EVENT_MAGNITUDE = 9,
    };

    godot::Dictionary configure(const godot::Dictionary &catalog, int32_t cell_count);
    godot::Dictionary submit_commands(const godot::Dictionary &packed_batch);
    bool submit_commands_pod(const NativeCommand *commands, size_t count,
                             std::vector<int64_t> &request_ids,
                             std::string &error);
    godot::Dictionary run_daily(int64_t day_index);
    bool should_run(int64_t day_index) const;

    godot::Dictionary command_result(int64_t request_id) const;
    bool command_result_pod(int64_t request_id, bool &complete, bool &ok,
                            std::string &reason) const;
    godot::Dictionary list_modifiers(int32_t domain, uint64_t entity_handle,
                                     const godot::String &stat_key) const;
    godot::Dictionary explain(int32_t domain, uint64_t entity_handle,
                              uint64_t group_handle, const godot::String &stat_key,
                              double base_value) const;
    godot::Dictionary report() const;
    godot::Dictionary poll_events(int64_t after_event_id, int32_t limit) const;

    double effective_value(int32_t domain, int32_t stat_id, uint64_t entity_handle,
                           uint64_t group_handle, double base_value) const;
    double effective_value_with_front(int32_t domain, int32_t stat_id,
        uint64_t entity_handle, uint64_t group_handle, double base_value,
        const DerivedCellFront *front) const;
    const char *display_stat_key(uint32_t id) const {
        return id < _stats.size() ? _stats[id].key.c_str() : "";
    }
    int32_t stat_id_for_key(const std::string &key) const { return stat_id(key); }
    void effective_values(int32_t domain, const int32_t *stat_ids,
                          uint64_t entity_handle, const int32_t *base_values,
                          int32_t *out_values, size_t count) const;
    double effective_value(int32_t domain, const char *stat_key, uint64_t entity_handle,
                           uint64_t group_handle, double base_value) const;
    // Catalog clamp ceiling for a configured stat key; `fallback` when missing.
    double stat_clamp_max(const char *key, double fallback) const;
    // Ascending, de-duplicated scope ids that currently hold a bucket in
    // `domain` for `scope` and any of `stat_ids`. Any scope id absent from the
    // result provably contributes nothing, so callers building dense per-entity
    // tables can fill the rest with one precomputed default instead of probing
    // every entity.
    void collect_scope_ids(int32_t domain, int32_t scope, const int32_t *stat_ids,
                           size_t stat_count,
                           std::vector<uint64_t> &out_scope_ids) const;
    // Ascending `(scope_id, stat_id)` bucket keys for the requested stat set.
    // This lets domain caches materialize only real sparse overrides instead
    // of probing every scope against every catalog stat.
    void collect_scope_stat_entries(int32_t domain, int32_t scope,
                                    const int32_t *stat_ids, size_t stat_count,
                                    std::vector<uint64_t> &out_scope_ids,
                                    std::vector<int32_t> &out_stat_ids) const;
    // Combined bucket revision of the given stats. Unlike domain_snapshot_version
    // this ignores mutations to unrelated stats, so a cache over a stat subset is
    // not invalidated by every modifier applied elsewhere in the domain.
    uint64_t stat_bucket_version(int32_t domain, const int32_t *stat_ids,
                                 size_t stat_count) const;

    // ── Derived cell layer (plan 22 ADR01/ADR02, M1) ────────────────────────
    //
    // Install an already-validated front. Only the Economy freeze coordinator
    // may call this (plan §4.2); it does NOT touch the instance Store, Effect
    // ACKs, or any Modifier instance handle, so it cannot be a second command
    // channel.
    //
    // `expected_generation` guards plan §9.6: a candidate built against an older
    // front must be discarded, never installed over a newer one. Pass 0 to
    // accept any generation (used only by first install and by tests).
    //
    // Returns true when the front was installed; false when it was rejected
    // (`ok=false` with `reason`) or skipped as identical (`skipped=true`).
    bool install_derived_cell_layer(DerivedCellFront front,
                                    uint64_t expected_generation,
                                    bool &skipped, std::string &error);
    // Publish the completed main-thread layer to its Economy read replica.
    // Caller holds the Economy input boundary; this never installs new terms.
    void copy_derived_cell_layer_from(const ModifierRuntime &source);
    void restore_derived_cell_layer(DerivedCellFront front);
    // Read access. Returns nullptr when no front is installed, which readers must
    // treat as "no derived term", never as a zero contribution.
    const DerivedCellFront *derived_cell_front() const {
        return _derived_cell_front.rows.empty() ? nullptr : &_derived_cell_front;
    }
    uint64_t derived_cell_layer_generation() const {
        return _derived_cell_front.generation;
    }
    // Combined layer revision for a stat subset, kept INDEPENDENT of
    // `stat_bucket_version` because `apply_pod_snapshot` bumps the legacy store
    // versions unconditionally (`modifier_runtime.cpp:463-464`). A cache keyed
    // on the legacy version alone would rebuild every day even when the derived
    // content did not change (plan §7.4).
    uint64_t derived_cell_stat_version(const int32_t *stat_ids,
                                       size_t stat_count) const;
    float climate_radiative_target(int32_t cell, float base_value) const;
    void climate_radiative_terms(int32_t cell, double &add,
                                 double &factor) const;
    void climate_radiative_terms_fill(uint32_t cell_count, float *out_add,
                                      float *out_factor) const;
    double country_economy_output_factor(uint64_t country_handle) const;
    double country_sector_output_factor(uint64_t country_handle,
                                        int32_t economic_sector) const;
    double country_research_institution_output_factor(uint64_t country_handle) const;
    double country_trade_capacity_factor(uint64_t country_handle) const;
    double country_trade_speed_factor(uint64_t country_handle) const;
    double country_construction_cost_factor(uint64_t country_handle) const;
    double country_construction_time_factor(uint64_t country_handle) const;
    double country_admin_district_limit_bonus(uint64_t country_handle) const;
    double country_admin_district_radius_bonus(uint64_t country_handle) const;
    double economy_building_output_factor(uint64_t building_handle,
                                           uint64_t settlement_cell,
                                           int32_t economic_sector) const;
    // Combined bucket revision of every stat economy_building_output_factor
    // reads, for callers caching one factor per building.
    uint64_t building_output_stat_version() const;
    bool apply_technology_effect(uint64_t country_handle,
                                 const std::string &definition_key,
                                 int32_t technology_id, int64_t day_index,
                                 std::string &error);
    bool has_technology_effect(uint64_t country_handle,
                               const std::string &definition_key,
                               int32_t technology_id) const;
    // Read-only resolution of one authored definition into its (stat, op, value)
    // rows. Nothing else in the runtime ever asks a definition what it *does* --
    // every other entry point only asks whether a handle exists -- but the
    // coefficient plane has to turn "card -> modifier definition" into a per-cell
    // stat delta, and it must not re-parse the catalog to do it.
    //
    // DIVIDE is normalised to MULTIPLY(1/value) at parse time, so only ADD and
    // MULTIPLY are ever reported. A term that adds 0 and multiplies by 1 is
    // skipped: it contributes nothing.
    bool resolve_definition_terms(const std::string &definition_key,
                                  std::vector<ResolvedTerm> &out) const;
    // Active non-INDEPENDENT ENTITY entry keyed by exactly this source.
    bool has_unique_source_entry(int32_t domain, const std::string &definition_key,
                                 uint64_t entity_handle, uint64_t source_type,
                                 uint64_t source_id) const;
    int64_t committed_day() const { return _current_day; }
    bool queue_family_group_effect(const std::string &definition_key,
                                   int32_t settlement_cell,
                                   uint64_t branch_stable_id,
                                   int32_t magnitude_q16,
                                   int64_t day_index,
                                   std::string &error);
    bool queue_family_group_effect_remove(const std::string &definition_key,
                                          int32_t settlement_cell,
                                          uint64_t branch_stable_id,
                                          int64_t day_index,
                                          std::string &error);
    int32_t family_group_effect_magnitude(const std::string &definition_key,
                                          int32_t settlement_cell,
                                          uint64_t branch_stable_id) const;

    uint64_t register_gameplay_object(const std::string &archetype);
    bool unregister_gameplay_object(uint64_t handle, int64_t day_index);
    bool set_gameplay_base(uint64_t handle, const std::string &stat_key, double value,
                           std::string &error);
    bool gameplay_effective(uint64_t handle, uint64_t group_handle,
                            const std::string &stat_key, double &out,
                            std::string &error) const;

    uint64_t ensure_building_identity(int32_t cell, int32_t type_id,
                                      int32_t owner_signature_id);
    bool retire_building_identity(int32_t cell, int32_t type_id,
                                  int32_t owner_signature_id, int64_t day_index);
    void register_person_target(uint64_t handle);
    void unregister_person_target(uint64_t handle);

    void attach_country_runtime(NativeCountryRuntime *runtime) { _country_runtime = runtime; }
    void attach_economy_runtime(NativeEconomyRuntime *runtime) { _economy_runtime = runtime; }
    bool serialize_domain(int32_t domain, std::vector<uint8_t> &out,
                          std::string &error) const;
    bool restore_domain(int32_t domain, const std::vector<uint8_t> &bytes,
                        std::string &error,
                        bool allow_tax_catalog_extension = false);
    void clear_domain(int32_t domain);
    // Retain definitions, but discard the previous world's stores and cursors.
    void reset_runtime_state(int32_t cell_count);
    uint64_t catalog_hash() const { return _catalog_hash; }
    int32_t definition_id_for_key(const std::string &key) const {
        return definition_id(key);
    }
    bool export_pod_catalog(RuntimeModifierPodCatalog &out,
                            std::string &error) const;
    // Dense (definition_id, FNV key hash) pairs for Effect→Modifier POD handoff.
    // Order matches `_definitions` / export_pod_catalog indices.
    void export_definition_key_hashes(
            std::vector<std::pair<uint64_t, int32_t>> &out) const;
    // E8 ACTIVE write-back: replace stores from a worker-committed POD
    // snapshot so evaluate_modifier_stat / hot-path consumers observe
    // the submitted state. Generation must be monotonic; failures leave
    // the previous stores untouched.
    bool apply_pod_snapshot(const RuntimeModifierPodSnapshot &snapshot,
                            std::string &error);
    uint64_t pod_snapshot_generation() const {
        return _pod_snapshot_generation;
    }
    // A copy that follows a new worker lifetime restarts its generation count.
    void reset_pod_snapshot_generation() {
        _pod_snapshot_generation = 0;
        _pod_snapshot_catalog_hash = 0;
        _pod_applied_store_versions.fill(0);
    }
    // Bumps on every apply/remove/expire/set-stacks mutation of the domain
    // store. Callers may use it as an exact invalidation token for caches keyed
    // on that domain's effective values.
    uint64_t domain_snapshot_version(int32_t domain) const {
        return domain >= 0 && domain < DOMAIN_COUNT
            ? _stores[domain].snapshot_version : 0;
    }
    bool configured() const { return _configured; }
    // Plan 8: remove every row whose identity is this source, across all domains.
    //
    // Exists because a rejected Effect batch leaves rows behind that no lifecycle step
    // ever revisits: `run_modifier_daily` applies each row in submission order and only
    // then does the ACK reach the failing row, so rows that committed before it are never
    // reversed by `apply_rejected_instance_transition` (which only reschedules). Measured:
    // a rejected equip left the card's own cost row live while the card was INACTIVE with
    // zero cell contributions -- an unambiguous orphan.
    //
    // Each removal is journalled as EVENT_REJECT, so a rollback is visible in the event
    // stream rather than an unexplained disappearance.
    //
    // Returns the number of rows removed.
    int32_t remove_rows_for_source(uint64_t source_type, uint64_t source_id, int64_t day);

private:
    // How the additive part of a bucket is folded when one stat is contributed
    // to from several sources.
    //
    // The bucket already keeps a `members` list, so the policy is evaluated at
    // rebuild time from the rows it needs anyway -- no per-source map has to be
    // stored, and a mutation on a non-SUM stat simply forces a rebuild instead of
    // maintaining an aggregate that would be wrong for one frame.
    enum AggregatePolicy : int32_t {
        AGGREGATE_SUM = 0,          // every row adds (the pre-L1-6 behaviour)
        AGGREGATE_MAX_SOURCE = 1,   // sum within a source, then the largest source
        AGGREGATE_TOP_N_SOURCES = 2 // sum of the N largest sources
    };
    struct StatDefinition {
        std::string key;
        int32_t domain = CLIMATE;
        double min_value = 0.0;
        double max_value = 1.0;
        bool persistable = true;
        int32_t aggregate_policy = AGGREGATE_SUM;
        // Only read by TOP_N_SOURCES. 0 means "no cap", which is why AGGREGATE_SUM
        // can leave it alone.
        int32_t source_cap = 0;
        bool diminishing_technology = false;
    };
    struct TermDefinition { int32_t stat_id = -1; double add = 0.0; double factor = 1.0; };
    struct Definition {
        std::string key;
        int32_t version = 1;
        int32_t domain = CLIMATE;
        int32_t policy = INDEPENDENT;
        int32_t max_stacks = 1;
        int32_t default_duration = -1;
        uint32_t term_begin = 0;
        uint32_t term_count = 0;
    };
    struct BucketKey {
        int32_t stat_id = -1;
        int32_t scope = GLOBAL;
        uint64_t scope_id = 0;
        bool operator==(const BucketKey &other) const {
            return stat_id == other.stat_id && scope == other.scope && scope_id == other.scope_id;
        }
    };
    struct BucketKeyHash {
        size_t operator()(const BucketKey &key) const noexcept;
    };
    struct Contribution { uint32_t instance = 0; uint16_t term = 0; };
    struct Bucket {
        double sum_add = 0.0;
        double product_nonzero = 1.0;
        int32_t zero_factor_count = 0;
        uint32_t mutations_since_rebuild = 0;
        std::vector<Contribution> members;
    };
    struct UniqueKey {
        int32_t definition_id = -1;
        int32_t scope = GLOBAL;
        uint64_t scope_id = 0;
        uint64_t source_type = 0;
        uint64_t source_id = 0;
        bool operator==(const UniqueKey &other) const;
    };
    struct UniqueKeyHash { size_t operator()(const UniqueKey &key) const noexcept; };
    struct ExpiryNode {
        int64_t day = 0;
        uint32_t index = 0;
        uint32_t generation = 0;
        uint32_t revision = 0;
        bool operator>(const ExpiryNode &other) const;
    };
    struct Store {
        std::vector<uint8_t> active;
        std::vector<uint32_t> generation;
        std::vector<int32_t> definition_id;
        std::vector<uint64_t> entity_handle;
        std::vector<uint64_t> group_handle;
        std::vector<uint64_t> source_type;
        std::vector<uint64_t> source_id;
        std::vector<int32_t> scope;
        std::vector<int32_t> stacks;
        std::vector<int32_t> magnitude_q16;
        std::vector<int64_t> applied_day;
        std::vector<int64_t> expiry_day;
        std::vector<uint32_t> expiry_revision;
        std::vector<uint32_t> free_list;
        std::unordered_map<BucketKey, Bucket, BucketKeyHash> buckets;
        std::unordered_map<UniqueKey, uint32_t, UniqueKeyHash> unique_instances;
        std::priority_queue<ExpiryNode, std::vector<ExpiryNode>, std::greater<ExpiryNode>> expiry_heap;
        // Per-stat bucket revisions, indexed by stat id. Grown lazily because a
        // cleared store outlives the catalog it was sized for. structure_epoch
        // covers wholesale replacements (clear/restore) that per-stat counters
        // cannot express, so a stat with no buckets before and after still
        // invalidates caches.
        std::vector<uint64_t> stat_versions;
        std::vector<uint64_t> stat_digests;
        uint64_t structure_epoch = 0;
        uint64_t snapshot_version = 0;
        uint64_t peak_instances = 0;
        uint64_t active_instances = 0;
        mutable uint64_t query_count = 0;
        mutable uint64_t bucket_reads = 0;
        uint64_t bucket_rebuilds = 0;
        uint64_t apply_events = 0;
        uint64_t remove_events = 0;
        uint64_t expire_events = 0;
        uint64_t reject_events = 0;
        uint64_t target_cleanup_events = 0;
    };
    struct Command {
        int32_t opcode = 0;
        int32_t producer = 0;
        int64_t sequence = 0;
        int64_t effective_day = 0;
        int64_t request_id = 0;
        int32_t definition_id = -1;
        int32_t domain = CLIMATE;
        int32_t scope = ENTITY;
        uint64_t entity_handle = 0;
        uint64_t group_handle = 0;
        uint64_t source_type = 0;
        uint64_t source_id = 0;
        int32_t duration_days = -1;
        int32_t stacks = 1;
        int32_t magnitude_q16 = Q16_ONE;
        uint64_t modifier_handle = 0;
        uint64_t submit_order = 0;
    };
    struct Result {
        bool ok = false;
        std::string reason;
        uint64_t handle = 0;
        int64_t day = -1;
    };
    struct Event {
        int64_t id = 0;
        int64_t day = -1;
        int32_t kind = 0;
        int32_t domain = CLIMATE;
        uint64_t handle = 0;
        int32_t definition_id = -1;
        uint64_t entity_handle = 0;
        uint64_t group_handle = 0;
        int32_t scope = GLOBAL;
        uint64_t source_type = 0;
        uint64_t source_id = 0;
        int32_t old_stacks = 0;
        int32_t new_stacks = 0;
        int64_t request_id = 0;
        std::string reason;
        int32_t old_magnitude_q16 = Q16_ONE;
        int32_t new_magnitude_q16 = Q16_ONE;
    };
    struct IdentityStore {
        std::vector<uint8_t> active;
        std::vector<uint32_t> generation;
        std::vector<std::string> labels;
        std::vector<uint32_t> free_list;
    };
    struct BuildingKey {
        int32_t cell = -1;
        int32_t type = -1;
        int32_t owner = -1;
        bool operator==(const BuildingKey &other) const {
            return cell == other.cell && type == other.type && owner == other.owner;
        }
    };
    struct BuildingKeyHash { size_t operator()(const BuildingKey &key) const noexcept; };

    bool compile_catalog(const godot::Dictionary &catalog, std::string &error);
    bool validate_target(const Command &command, std::string &error) const;
    uint64_t apply_command(const Command &command, int64_t day, Result &result);
    bool remove_handle(int32_t domain, uint64_t handle, int64_t day, int32_t event_kind,
                       int64_t request_id, const std::string &reason, Result *result = nullptr);
    bool remove_unique_command(const Command &command, int64_t day, Result &result);
    bool refresh_handle(const Command &command, int64_t day, Result &result);
    bool set_stacks(const Command &command, int64_t day, Result &result);
    bool set_magnitude(const Command &command, int64_t day, Result &result);
    static void bump_stat_version(Store &store, int32_t stat_id);
    void add_instance_to_buckets(int32_t domain, uint32_t index);
    void remove_instance_from_buckets(int32_t domain, uint32_t index);
    void rebuild_bucket(int32_t domain, const BucketKey &key, Bucket &bucket);
    double bucket_factor(const Bucket &bucket) const;
    double scaled_add(const TermDefinition &term, int32_t stacks,
                      int32_t magnitude_q16) const;
    double scaled_factor(const TermDefinition &term, int32_t stacks,
                         int32_t magnitude_q16) const;
    uint64_t make_handle(const Store &store, uint32_t index) const;
    bool resolve_handle(const Store &store, uint64_t handle, uint32_t &index) const;
    uint64_t scope_id_for(const Command &command) const;
    void push_event(Event event);
    void reject_command(const Command &command, int64_t day, const std::string &reason);
    int32_t stat_id(const std::string &key) const;
    int32_t definition_id(const std::string &key) const;
    uint64_t allocate_identity(IdentityStore &store, const std::string &label);
    bool valid_identity(const IdentityStore &store, uint64_t handle) const;
    bool retire_identity(IdentityStore &store, uint64_t handle);
    uint64_t estimated_store_bytes(int32_t domain) const;
    void record_error(const std::string &reason) const;

    bool _configured = false;
    int32_t _cell_count = 0;
    uint64_t _catalog_hash = 0;
    uint64_t _legacy_catalog_hash_without_tax = 0;
    uint64_t _legacy_investment_catalog_hash = 0;
    static constexpr size_t BUILDING_OUTPUT_STAT_COUNT = 7;
    int32_t _building_output_stat_ids[BUILDING_OUTPUT_STAT_COUNT] = {
        -1, -1, -1, -1, -1, -1, -1};
    int64_t _current_day = -1;
    int64_t _next_request_id = 1;
    int64_t _next_event_id = 1;
    // E8 ACTIVE write-back：最近一次 apply_pod_snapshot 的代次。apply 侧用它做
    // 单调性检查，host 侧用 pod_snapshot_generation() 做失效令牌。
    uint64_t _pod_snapshot_generation = 0;
    uint64_t _pod_snapshot_catalog_hash = 0;
    std::array<uint64_t, DOMAIN_COUNT> _pod_domain_versions{};
    std::array<uint64_t, DOMAIN_COUNT> _pod_applied_store_versions{};
    uint64_t _submit_order = 0;
    uint64_t _journal_overflow = 0;
    uint64_t _commands_applied = 0;
    uint64_t _commands_rejected = 0;
    uint64_t _expired = 0;
    double _last_command_ms = 0.0;
    double _last_expiry_ms = 0.0;
    double _last_publish_ms = 0.0;
    double _last_bucket_update_ms = 0.0;
    double _last_bucket_rebuild_ms = 0.0;
    double _bucket_update_ms_total = 0.0;
    double _bucket_rebuild_ms_total = 0.0;
    std::vector<StatDefinition> _stats;
    std::vector<Definition> _definitions;
    std::vector<TermDefinition> _terms;
    std::unordered_map<std::string, int32_t> _stat_ids;
    std::unordered_map<std::string, int32_t> _definition_ids;
    std::array<Store, DOMAIN_COUNT> _stores;
    // ADR02: derived cell contributions live HERE, not in `_stores`.
    //
    // `apply_pod_snapshot` rebuilds `_stores` from a fresh array and swaps it in
    // (`modifier_runtime.cpp:459-557`), and clears `_pending_commands` (`:558`).
    // Anything housed in a Store is therefore wiped on every worker snapshot.
    // This member is deliberately outside that array.
    //
    // Read-only after install: readers take a reference for the duration of one
    // frozen compute segment (plan §8.4) and never see a half-built front.
    DerivedCellFront _derived_cell_front;
    std::vector<uint64_t> _derived_stat_monotonic_versions;
    void bump_derived_stat_monotonic_versions(const DerivedCellFront &prev,
                                              const DerivedCellFront &next);
    // Counters for plan §12.4. Task-local accumulation happens in the caller;
    // these are the published totals.
    uint64_t _derived_layer_installs = 0;
    uint64_t _derived_layer_install_skips = 0;
    uint64_t _derived_layer_generation = 0;
    double _derived_layer_int8_bytes = 0.0;
    static constexpr size_t RESULT_CAPACITY = 4096;
    void record_completed_result(int64_t request_id, Result result) {
        _results[request_id] = std::move(result);
        _completed_result_order.push_back(request_id);
        while (_completed_result_order.size() > RESULT_CAPACITY) {
            const int64_t oldest = _completed_result_order.front();
            _completed_result_order.pop_front();
            const auto it = _results.find(oldest);
            if (it != _results.end() && it->second.reason != "pending")
                _results.erase(it);
        }
    }
    std::vector<Command> _pending_commands;
    std::unordered_map<int64_t, Result> _results;
    std::deque<int64_t> _completed_result_order;
    std::deque<Event> _events;
    mutable std::unordered_map<std::string, uint64_t> _error_counts;
    IdentityStore _gameplay_identities;
    std::vector<std::vector<double>> _gameplay_base_by_stat;
    IdentityStore _building_identities;
    std::unordered_map<BuildingKey, uint64_t, BuildingKeyHash> _building_handles;
    std::unordered_set<uint64_t> _person_targets;
    NativeCountryRuntime *_country_runtime = nullptr;
    NativeEconomyRuntime *_economy_runtime = nullptr;
};

} // namespace pk
