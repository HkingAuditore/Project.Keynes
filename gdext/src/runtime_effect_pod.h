#pragma once

#include "runtime_pod_protocol.h"
#include "runtime_committed_view_version.h"

#include <array>
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <string>
#include <type_traits>
#include <unordered_map>
#include <vector>

namespace pk {

// F2-F6 Effect worker ABI.  This header intentionally contains no Godot type,
// allocator, callback, or object reference.  The main thread compiles the
// catalog once and the worker only sees the immutable numeric projection.
// 2: instances carry the per-instance magnitude scale and the latch. Both are
// decided by this authority under worker ownership, so they have to travel on
// the wire or a write-back silently reverts them to 1.0 / 0.
// 3: the latch is now actually carried end to end. ABI 2 declared the field on
// both structs and serialized it, but the forwarder never READ a `latched` column
// and no producer ever wrote one, so the value was always 0 across an authority
// flip while the comment above claimed otherwise. The snapshot layout is
// unchanged (the byte was already there); the version moves because the MEANING of
// that byte changed from "always 0" to "the evaluating side's latch", and an ABI-2
// payload must not be trusted to mean the latter.
// 4: managed instances carry their ACKed lifecycle state (`effect_applied` and
// `applied_input_revision`) in EFP1 and the snapshot wire. Without those fields
// an authority flip either re-applies a live Modifier row or forgets to retire
// one, so older payloads must fail closed rather than infer the state.
constexpr uint32_t RUNTIME_EFFECT_POD_ABI_VERSION = 4u;
constexpr uint32_t RUNTIME_EFFECT_POD_CATALOG_VERSION = 1u;
constexpr uint32_t RUNTIME_EFFECT_POD_MAX_DEFINITIONS = 65536u;
constexpr uint32_t RUNTIME_EFFECT_POD_MAX_METRICS = 65536u;
constexpr uint32_t RUNTIME_EFFECT_POD_MAX_CONDITIONS = 1048576u;
constexpr uint32_t RUNTIME_EFFECT_POD_MAX_INSTRUCTIONS = 1048576u;
constexpr uint32_t RUNTIME_EFFECT_POD_MAX_COMMAND_DEFINITIONS = 1048576u;
constexpr uint32_t RUNTIME_EFFECT_POD_MAX_INSTANCES = 16000000u;
constexpr uint32_t RUNTIME_EFFECT_POD_MAX_TRANSACTIONS = 8192u;
constexpr uint32_t RUNTIME_EFFECT_POD_MAX_COMMANDS = 1048576u;
constexpr uint32_t RUNTIME_EFFECT_POD_MAX_COMMAND_ARENA = 1048576u;
constexpr uint32_t RUNTIME_EFFECT_POD_MAX_BEHAVIOR_OUTPUT = 4096u;

enum class RuntimeEffectPodAction : uint8_t {
    MODIFIER_COMMAND = 1,
    COUNTRY_COMMAND = 2,
    ECONOMY_COMMAND = 3,
    GAMEPLAY_COMMAND = 4,
    PUBLISH_EVENT = 5,
    CUSTOM_DOMAIN_COMMAND = 6,
};

enum class RuntimeEffectPodConditionOp : uint8_t {
    CONDITION_TRUE = 1,
    METRIC_GTE = 2,
    METRIC_LTE = 3,
    METRIC_EQ = 4,
    STATE_GTE = 5,
    BOOL_AND = 6,
    BOOL_OR = 7,
    BOOL_NOT = 8,
};

enum class RuntimeEffectPodInstructionOp : uint8_t {
    CONST = 1,
    READ_METRIC = 2,
    READ_STATE = 3,
    ADD = 4,
    SUB = 5,
    MUL_Q16 = 6,
    DIV_FLOOR = 7,
    MIN = 8,
    MAX = 9,
    CLAMP = 10,
    EMIT_COMMAND = 11,
    END = 12,
};

enum class RuntimeEffectPodTargetResolver : uint8_t {
    STATIC = 0,
    INSTANCE = 1,
    SOURCE = 2,
};

enum class RuntimeEffectPodValueMode : uint8_t {
    CONSTANT = 0,
    STACK_TOP = 1,
};

enum class RuntimeEffectPodTransactionStatus : uint8_t {
    PLANNED = 1,
    PREFLIGHTED = 2,
    COMMITTED = 3,
    ACKED = 4,
    REJECTED = 5,
    RESYNC_REQUIRED = 6,
};

enum class RuntimeEffectPodLifecycle : uint8_t {
    NONE = 0,
    DURATION = 1,
    EVENT = 2,
};

enum class RuntimeEffectPodStackPolicy : uint8_t {
    INDEPENDENT = 0,
    REPLACE = 1,
    ADD = 2,
    CAP = 3,
    REFRESH = 4,
};

struct RuntimeEffectPodCondition {
    RuntimeEffectPodConditionOp op = RuntimeEffectPodConditionOp::CONDITION_TRUE;
    int32_t arg0 = 0;
    int64_t value = 0;
};

struct RuntimeEffectPodInstruction {
    RuntimeEffectPodInstructionOp op = RuntimeEffectPodInstructionOp::END;
    int32_t arg0 = 0;
    int32_t arg1 = 0;
    int64_t value = 0;
};

struct RuntimeEffectPodCommandDefinition {
    RuntimeEffectPodAction action = RuntimeEffectPodAction::CUSTOM_DOMAIN_COMMAND;
    int32_t domain = -1;
    int32_t opcode = 0;
    RuntimeEffectPodTargetResolver target_resolver =
        RuntimeEffectPodTargetResolver::INSTANCE;
    uint64_t static_target = 0;
    RuntimeEffectPodValueMode value_mode = RuntimeEffectPodValueMode::STACK_TOP;
    int64_t value = 0;
    int32_t duration_days = -1;
    int32_t stacks = 1;
    uint64_t command_key_hash = 0;
    uint64_t definition_key_hash = 0;
    std::array<int64_t, 4> payload{};
};

// Behavior functions are registered during cold bootstrap.  The function
// pointer is never serialized; the save stores only behavior metadata and the
// catalog hash.  A missing implementation is a hard plan failure, never a
// reference-only fallback.
struct RuntimeEffectPodBehaviorInput {
    int64_t instance_id = 0;
    uint32_t instance_generation = 0;
    int32_t level = 0;
    int64_t day = 0;
    uint64_t source_handle = 0;
    uint64_t target_handle = 0;
    const int64_t *metrics = nullptr;
    uint32_t metric_count = 0;
};

struct RuntimeEffectPodBehaviorCommand {
    RuntimeEffectPodAction action = RuntimeEffectPodAction::CUSTOM_DOMAIN_COMMAND;
    int32_t domain = -1;
    int32_t opcode = 0;
    uint64_t target_handle = 0;
    uint32_t target_generation = 0;
    int64_t value = 0;
    int32_t duration_days = -1;
    int32_t stacks = 1;
    std::array<int64_t, 4> payload{};
};

struct RuntimeEffectPodBehaviorOutput {
    RuntimeEffectPodBehaviorCommand *commands = nullptr;
    uint32_t capacity = 0;
    uint32_t count = 0;
    bool overflowed = false;

    bool emit(const RuntimeEffectPodBehaviorCommand &command) noexcept {
        if (commands == nullptr || count >= capacity) {
            overflowed = true;
            return false;
        }
        commands[count++] = command;
        return true;
    }
};

using RuntimeEffectPodBehaviorFn = bool (*)(
    const RuntimeEffectPodBehaviorInput &, RuntimeEffectPodBehaviorOutput &,
    std::string &error);

// F8: Host installs a resolver so open-ended EffectRuntime behaviors can run
// inside the POD plan without linking Godot types into this translation unit.
using RuntimeEffectPodBehaviorResolver = bool (*)(
    uint64_t behavior_id_hash, const RuntimeEffectPodBehaviorInput &,
    RuntimeEffectPodBehaviorOutput &, std::string &error);
void runtime_effect_pod_set_behavior_resolver(
    RuntimeEffectPodBehaviorResolver resolver);
RuntimeEffectPodBehaviorResolver runtime_effect_pod_behavior_resolver();

struct RuntimeEffectPodBehaviorMetadata {
    uint64_t behavior_id_hash = 0;
    uint32_t version = 1;
    uint32_t max_output = 0;
    uint8_t thread_safe = 1;
    uint8_t implemented = 0;
    uint16_t reserved = 0;
    RuntimeEffectPodBehaviorFn function = nullptr;
};

struct RuntimeEffectPodDefinition {
    uint64_t key_hash = 0;
    int32_t version = 1;
    int32_t cadence_days = 1;
    int32_t max_work = 1024;
    uint8_t enabled = 1;
    // Catalog-declared managed lifecycle. Mirrors EffectRuntime's
    // uses_managed_lifecycle(): lifecycle != 0 || managed_flags entry.
    uint8_t managed = 0;
    uint8_t reserved[2]{};
    uint32_t condition_begin = 0;
    uint32_t condition_count = 0;
    uint32_t instruction_begin = 0;
    uint32_t instruction_count = 0;
    uint32_t command_begin = 0;
    uint32_t command_count = 0;
    uint64_t behavior_id_hash = 0;
    int32_t source_kind = 0;
    int32_t target_domain = 0;
    int32_t operation = 0;
    RuntimeEffectPodLifecycle lifecycle = RuntimeEffectPodLifecycle::NONE;
    int32_t duration_days = -1;
    RuntimeEffectPodStackPolicy stack_policy = RuntimeEffectPodStackPolicy::INDEPENDENT;
    uint64_t stack_key_hash = 0;
    int32_t max_stacks = 1;
    int32_t priority = 0;
    int32_t target_selector_kind = 0;
    uint64_t target_selector_hash = 0;
    int32_t min_magnitude_scale_q16 = 65536 / 4;
    std::array<int32_t, 6> magnitude_by_prestige_q16{
        {65536, 65536, 65536, 65536, 65536, 65536}};
};

// Native Modifier adapter kinds. Mirrors EffectRuntime's private
// NativeModifierAdapterKind (effect_runtime.h). Duplicated here because the
// worker Modifier stage must read them without pulling in effect_runtime.h;
// effect_runtime.cpp carries static_asserts pinning the two enumerations
// together so they cannot drift.
enum RuntimeEffectModifierAdapter : int32_t {
    EFFECT_MODIFIER_GENERIC = 0,
    EFFECT_MODIFIER_TECHNOLOGY = 1,
    EFFECT_MODIFIER_FAMILY = 2,
    EFFECT_MODIFIER_PERSON = 3,
    EFFECT_MODIFIER_TRIGGER = 4,
    EFFECT_MODIFIER_FAMILY_EFFECT = 5,
    EFFECT_MODIFIER_IDEOLOGY = 6,
};

struct RuntimeEffectPodCatalog {
    uint32_t abi_version = RUNTIME_EFFECT_POD_ABI_VERSION;
    uint32_t catalog_version = RUNTIME_EFFECT_POD_CATALOG_VERSION;
    uint64_t catalog_hash = 0;
    uint32_t max_instances = 4096;
    uint32_t max_transactions = 8192;
    uint32_t max_work_per_slice = 1024;
    uint32_t max_commands_per_transaction = 4096;
    std::vector<uint64_t> metric_key_hashes;
    std::vector<RuntimeEffectPodBehaviorMetadata> behaviors;
    std::vector<RuntimeEffectPodDefinition> definitions;
    std::vector<RuntimeEffectPodCondition> conditions;
    std::vector<RuntimeEffectPodInstruction> instructions;
    std::vector<RuntimeEffectPodCommandDefinition> commands;
    // Transport-only metadata: one entry per `commands` row, carrying the
    // EffectRuntime native Modifier adapter the command was compiled with.
    // Deliberately NOT part of catalog_hash() and NOT serialized, so the POD
    // ABI, the catalog hash and existing PKEF saves are all unaffected.
    // Empty means "not supplied"; build_intents then leaves the adapter at
    // GENERIC and the Modifier stage falls back to its domain heuristic.
    std::vector<int32_t> command_native_adapters;
};

struct RuntimeEffectPodInstanceInput {
    int64_t instance_id = 0;
    uint32_t generation = 1;
    int32_t program_id = -1;
    int32_t source_type = 0;
    int64_t source_id = 0;
    uint64_t source_handle = 0;
    uint64_t target_handle = 0;
    uint32_t target_generation = 0;
    int32_t level = 0;
    int64_t next_due_day = 0;
    // Absolute last live day. -1 means "no scheduled expiry", which is both the
    // pre-existing default and what a caller that does not care about lifecycles
    // should pass. A managed-duration instance has to carry this from creation:
    // the pod only derives it inside evaluate(), so an instance whose trigger
    // never fires would otherwise stay alive forever.
    int64_t expires_day = -1;
    // L3-9: per-instance multiplier, Q16. Absent column means 1.0, which is what
    // every pre-existing caller passes.
    int32_t magnitude_scale_q16 = 65536;
    // Carried only across an authority flip; the evaluating side owns it.
    uint8_t latched = 0;
    bool active = true;
};

struct RuntimeEffectPodInstance {
    int64_t instance_id = 0;
    uint32_t generation = 1;
    int32_t program_id = -1;
    int32_t source_type = 0;
    int64_t source_id = 0;
    uint64_t source_handle = 0;
    uint64_t target_handle = 0;
    uint32_t target_generation = 0;
    int32_t level = 0;
    int32_t magnitude_scale_q16 = 65536;
    uint32_t metric_base = 0;
    int64_t input_revision = 0;
    int64_t last_evaluated_input_revision = 0;
    int64_t next_due_day = 0;
    int32_t cadence_days = 1;
    RuntimeEffectPodLifecycle lifecycle = RuntimeEffectPodLifecycle::NONE;
    RuntimeEffectPodStackPolicy stack_policy = RuntimeEffectPodStackPolicy::INDEPENDENT;
    int32_t stack_count = 1;
    int32_t applied_stack_count = 0;
    int32_t max_stacks = 1;
    int64_t expires_day = -1;
    uint64_t stack_key_hash = 0;
    uint64_t fire_sequence = 0;
    // ACKed lifecycle state. Set only when the full transaction ACKs OK; an
    // APPLY/UPDATE stores the emitted depth and input revision, while a
    // retirement clears both. This is wire state, not observation state.
    uint8_t effect_applied = 0;
    uint8_t reserved_wire = 0;
    int64_t applied_input_revision = 0;
    int64_t pending_transaction_id = 0;
    uint64_t pending_idempotency_key = 0;
    uint64_t last_acked_fire_sequence = 0;
    uint8_t active = 1;
    uint8_t retire_requested = 0;
    uint8_t needs_resync = 0;
    // Last evaluation's raw condition result, mirroring
    // EffectRuntime::Instance::latched. Not part of any wire format: the worker
    // owns its own latch and a resync simply resets it, which costs one cadence
    // of "must re-cross the upper threshold".
    uint8_t latched = 0;
    uint8_t reserved = 0;
};

struct RuntimeEffectPodCommand {
    RuntimeEffectPodAction action = RuntimeEffectPodAction::CUSTOM_DOMAIN_COMMAND;
    int32_t domain = -1;
    int32_t opcode = 0;
    uint64_t source_instance_id = 0;
    uint32_t source_generation = 0;
    uint64_t source_handle = 0;
    uint64_t target_handle = 0;
    uint32_t target_generation = 0;
    int64_t value = 0;
    int32_t duration_days = -1;
    int32_t stacks = 1;
    uint32_t command_definition_id = 0;
    uint64_t command_key_hash = 0;
    uint64_t definition_key_hash = 0;
    uint64_t idempotency_key = 0;
    int64_t effective_day = 0;
    std::array<int64_t, 4> payload{};
};

struct RuntimeEffectPodTransaction {
    int64_t transaction_id = 0;
    int64_t source_instance_id = 0;
    uint32_t source_generation = 0;
    int64_t effective_day = 0;
    uint64_t plan_hash = 0;
    uint32_t command_begin = 0;
    uint32_t command_count = 0;
    uint32_t required_ack_mask = 0;
    uint32_t received_ack_mask = 0;
    RuntimeEffectPodTransactionStatus status = RuntimeEffectPodTransactionStatus::PLANNED;
    uint8_t retry_count = 0;
    uint8_t duplicate_ack_count = 0;
    uint16_t last_ack_code = 0;
    uint64_t fire_sequence = 0;
    int64_t input_revision = 0;
    int32_t transition_stack_count = 0;
};

struct RuntimeEffectPodSnapshot {
    uint32_t abi_version = RUNTIME_EFFECT_POD_ABI_VERSION;
    uint32_t catalog_version = RUNTIME_EFFECT_POD_CATALOG_VERSION;
    uint64_t catalog_hash = 0;
    uint64_t catalog_revision = 0;
    uint64_t generation = 0;
    uint64_t deterministic_state_hash = 0;
    uint64_t metrics_version = 0;
    uint64_t content_version = 0;
    int64_t committed_day = -1;
    std::vector<int64_t> metric_values;
    std::vector<int64_t> metric_revisions;
    std::vector<RuntimeEffectPodInstance> instances;
    std::vector<RuntimeEffectPodCommand> command_arena;
    std::vector<RuntimeEffectPodTransaction> transactions;
};

struct RuntimeEffectPodPlan {
    RuntimeEffectPodSnapshot next_snapshot;
    std::vector<RuntimeDomainIntent> intents;
    uint64_t base_generation = 0;
    uint64_t input_generation = 0;
    uint64_t deterministic_plan_hash = 0;
    uint32_t required_ack_mask = 0;
    uint32_t received_ack_mask = 0;
    uint32_t emitted_command_count = 0;
    uint32_t retried_transaction_count = 0;
    uint8_t preflight_ok = 0;
    uint8_t committed = 0;
    char error[64]{};
};

struct RuntimeEffectCommittedView {
    uint64_t generation = 0;
    int64_t day = -1;
    bool committed = false;
    RuntimeEffectPodInstance instance{};
    bool found = false;
};

struct RuntimeEffectPodReport {
    uint64_t catalog_hash = 0;
    uint64_t generation = 0;
    uint64_t deterministic_state_hash = 0;
    uint64_t deterministic_plan_hash = 0;
    int64_t committed_day = -1;
    uint32_t instance_count = 0;
    uint32_t transaction_count = 0;
    uint32_t pending_transaction_count = 0;
    uint32_t emitted_command_count = 0;
    uint32_t acked_transaction_count = 0;
    uint32_t rejected_transaction_count = 0;
    uint32_t resync_required_count = 0;
    uint32_t retry_count = 0;
    uint32_t duplicate_ack_count = 0;
    uint8_t configured = 0;
    uint8_t plan_ready = 0;
    char blocker[64]{};
};

class RuntimeEffectPodAuthority {
public:
    static uint64_t calculate_plan_hash(int64_t source_id, uint32_t generation,
        int64_t day, uint64_t fire_sequence,
        const std::vector<RuntimeEffectPodCommand> &commands) noexcept;
    RuntimeEffectPodAuthority();

    void reset(uint32_t instance_capacity = 4096u,
               uint32_t transaction_capacity = RUNTIME_EFFECT_POD_MAX_TRANSACTIONS,
               uint32_t command_capacity = RUNTIME_EFFECT_POD_MAX_COMMAND_ARENA);
    bool configure(const RuntimeEffectPodCatalog &catalog, std::string &error);
    bool configured() const noexcept { return _configured; }
    uint64_t catalog_hash() const noexcept { return _catalog.catalog_hash; }
    uint64_t catalog_revision() const noexcept { return _catalog_revision; }
    bool definition_is_managed(int32_t program_id) const noexcept;
    int32_t instance_index_for_id(int64_t instance_id) const noexcept;
    int32_t program_id_for_instance(
        int64_t instance_id, uint32_t generation) const noexcept;

    bool upsert_instance(const RuntimeEffectPodInstanceInput &input,
                         std::string &error);
    bool remove_instance(int64_t instance_id, uint32_t generation,
                         std::string &error);
    bool set_metric(int64_t instance_id, uint32_t generation, int32_t metric_id,
                    int64_t revision, int64_t value, std::string &error);
    // Soft-skip / late ENSURE recovery: never-fired instances (fire_sequence==0)
    // are forced onto committed_day+1 whether they still sit on the closed day
    // or were parked far ahead by a cadence-days failure backoff.
    uint32_t reschedule_unfired_due_instances(int64_t committed_day);
    // Soft-skip catch-up: after drain installs a never-fired technology instance
    // onto committed+1, fire it into intents WITHOUT advancing committed_day so
    // the same-day Modifier stage can ACK before the next Effect plan lane.
    // Returns how many instances emitted at least one intent (or empty-fire ACK).
    uint32_t catchup_fire_never_fired_instances(
            int64_t fire_day, std::vector<RuntimeDomainIntent> &out_intents,
            std::string &error);

    bool plan_day(int64_t day, uint64_t input_generation,
                  RuntimeEffectPodPlan &plan, std::string &error,
                  bool populate_snapshot = true);
    bool commit_day(RuntimeEffectPodPlan &plan, std::string &error);
    void discard_plan();

    // ACKs are accepted only from the typed downstream protocol.  No method
    // in this class manufactures an OK ACK.  Repeated ACKs are idempotent.
    bool apply_ack(const RuntimeDomainAck &ack, std::string &error);
    bool apply_acks(const std::vector<RuntimeDomainAck> &acks,
                    std::string &error);

    bool snapshot(RuntimeEffectPodSnapshot &out, std::string &error) const;
    const RuntimeEffectPodSnapshot &snapshot() const noexcept { return _snapshot; }
    RuntimeEffectCommittedView copy_committed_view(uint64_t instance_id) const;
    bool observe_committed_view(const RuntimeEffectCommittedView &view) const {
        return _view_cursor.observe(view.generation, view.day, view.committed);
    }
    static bool committed_view_self_test(std::string &error);
    const RuntimeEffectPodReport &report() const noexcept { return _report; }

    void serialize(std::vector<uint8_t> &out) const;
    bool restore(const uint8_t *data, size_t size, std::string &error);

    static uint64_t hash_text(const char *text) noexcept;
    static uint32_t adapter_ack_bit(RuntimeEffectPodAction action) noexcept;
    static uint16_t adapter_domain(RuntimeEffectPodAction action) noexcept;
    static bool self_test(std::string &error);
    static bool magnitude_scale_self_test(std::string &error);
    // Cell 0 is a real target: a cell-domain program addresses a raw cell index,
    // and the main thread has always accepted handle 0 there. Guards the
    // instance validation, the EFP1 restore and compile_command against drifting
    // back to "handle 0 means unset" for those three domains.
    static bool cell_target_self_test(std::string &error);
    // STATE_LATCHED is derived state with no wire representation, so nothing
    // else would notice if the write-back went missing and the id fell through
    // to the `default: return 0` arm -- the card would simply never leave the
    // hysteresis band it entered. This fixture is an oscillator:
    //   condition = NOT(STATE_GTE(LATCHED, Q16_ONE))
    // which must alternate pass/fail/pass across three days. It needs no metric
    // table at all, which is why it can be a static self check.
    static bool latch_self_test(std::string &error);
    static bool slot_reclamation_self_test(std::string &error);

    // ── Cross-thread capability ceiling ─────────────────────────────────────
    // Not policy knobs. The POD never resolves a target selector (the main
    // thread resolves cells and hands over a target_handle) and reads state
    // through one shared switch, so its ceiling must track the main thread's.
    // When these numbers sat below main thread (7 / 3), one advanced card made
    // the whole catalog fail validation, which left the EFFECT bit of the
    // completed-mask unset and stopped the entire twelve-domain authority graph
    // from ever being granted. scripts/effect/effect_catalog.gd mirrors both.
    static constexpr int32_t MAX_SELECTOR_KIND = 20;  // SAME_DISTRICT_HINTERLAND
    static constexpr int32_t MAX_STATE_ID = 5;        // STATE_LATCHED

    // ── Cross-thread value contract ─────────────────────────────────────────
    // state_value and scaled_command_stacks are the only two places the worker
    // derives a number the main thread also derives. They are free-standing so
    // EffectRuntime::pod_state_parity_self_test can diff them against the main
    // thread's own formulas. Two hand-written copies of the state switch is
    // exactly how they drifted: the worker answered 0=level(raw) 1=fire(raw)
    // 2=stack 3=revision while the main thread answered 0=level*Q16
    // 1=fire*Q16 2=revision 3=remaining*Q16 4=stack*Q16, so every Q16-authored
    // state threshold was permanently false on the worker and true on the main
    // thread.
    static int64_t state_value(const RuntimeEffectPodInstance &instance,
                               int32_t state_id, int64_t day) noexcept;
    static int32_t scaled_command_stacks(int32_t base_stacks,
                                         int32_t stack_count,
                                         int32_t max_stacks) noexcept;

    void begin_mutation_batch() noexcept { ++_mutation_batch_depth; }
    void end_mutation_batch();
    struct MutationBatchGuard {
        RuntimeEffectPodAuthority &authority;
        explicit MutationBatchGuard(RuntimeEffectPodAuthority &a) noexcept
            : authority(a) {
            authority.begin_mutation_batch();
        }
        ~MutationBatchGuard() { authority.end_mutation_batch(); }
        MutationBatchGuard(const MutationBatchGuard &) = delete;
        MutationBatchGuard &operator=(const MutationBatchGuard &) = delete;
    };

private:
    enum class ManagedLifecycleDecision {
        FIRE,
        IDLE,
        RETIRE,
    };

    struct State {
        uint64_t generation = 0;
        uint64_t deterministic_state_hash = 1469598103934665603ull;
        int64_t committed_day = -1;
        std::vector<int64_t> metric_values;
        std::vector<int64_t> metric_revisions;
        std::vector<RuntimeEffectPodInstance> instances;
        std::vector<RuntimeEffectPodCommand> command_arena;
        std::vector<RuntimeEffectPodTransaction> transactions;
    };

    static uint64_t hash_mix(uint64_t hash, const void *data, size_t size) noexcept;
    template <typename T>
    static uint64_t hash_value(uint64_t hash, const T &value) noexcept {
        return hash_mix(hash, &value, sizeof(value));
    }
    static uint64_t catalog_hash(const RuntimeEffectPodCatalog &catalog) noexcept;
    static uint64_t state_hash(const State &state) noexcept;
    static uint64_t state_hash(const State &state,
                               const std::vector<int64_t> &metric_values,
                               const std::vector<int64_t> &metric_revisions) noexcept;
    static uint64_t command_hash(uint64_t hash,
                                 const RuntimeEffectPodCommand &command) noexcept;
    static uint64_t transaction_hash(uint64_t hash,
                                     const RuntimeEffectPodTransaction &transaction) noexcept;
    static bool command_less(const RuntimeEffectPodCommand &a,
                             const RuntimeEffectPodCommand &b) noexcept;
    static bool ack_matches(const RuntimeDomainAck &ack,
                            const RuntimeEffectPodCommand &command) noexcept;
    static bool finite_or_zero(int64_t value) noexcept;
    static void copy_error(char (&destination)[64], const char *source) noexcept;
    void set_blocker(const char *reason) noexcept;
    bool validate_catalog(const RuntimeEffectPodCatalog &catalog,
                          std::string &error) const;
    bool validate_instance(const RuntimeEffectPodInstanceInput &input,
                           std::string &error) const;
    bool evaluate_conditions(const RuntimeEffectPodDefinition &definition,
                             const RuntimeEffectPodInstance &instance,
                             const State &state, int64_t day) const;
    ManagedLifecycleDecision evaluate_managed_lifecycle(
        const RuntimeEffectPodDefinition &definition,
        RuntimeEffectPodInstance &instance, const State &state, int64_t day) const;
    bool execute_program(const RuntimeEffectPodDefinition &definition,
                         const RuntimeEffectPodInstance &instance,
                         const State &state, int64_t day,
                         std::vector<RuntimeEffectPodCommand> &commands,
                         std::string &error) const;
    bool compile_command(const RuntimeEffectPodCommandDefinition &definition,
                         const RuntimeEffectPodInstance &instance,
                         int64_t value, int64_t day, uint64_t fire_sequence,
                         uint32_t command_index,
                         RuntimeEffectPodCommand &out) const;
    bool invoke_behavior(const RuntimeEffectPodDefinition &definition,
                         const RuntimeEffectPodInstance &instance,
                         const State &state, int64_t day,
                         std::vector<RuntimeEffectPodCommand> &commands,
                         std::string &error) const;
    bool build_retirement_commands(
        const RuntimeEffectPodDefinition &definition,
        const RuntimeEffectPodInstance &instance, int64_t day,
        std::vector<RuntimeEffectPodCommand> &commands,
        std::string &error) const;
    int32_t instance_index(int64_t instance_id, uint32_t generation) const;
    int32_t transaction_index(int64_t transaction_id) const;
    bool append_transaction(State &state, const RuntimeEffectPodInstance &instance,
                            int64_t day,
                            const std::vector<RuntimeEffectPodCommand> &commands,
                            bool retirement,
                            RuntimeEffectPodTransaction &transaction,
                            std::string &error);
    bool append_retirement_transaction(
        State &state, const RuntimeEffectPodDefinition &definition,
        RuntimeEffectPodInstance &instance, int64_t day,
        std::vector<RuntimeEffectPodCommand> &commands,
        RuntimeEffectPodTransaction &transaction, std::string &error,
        bool retire_instance = false);
    void append_transaction_intents(
        const State &state, const RuntimeEffectPodDefinition &definition,
        const RuntimeEffectPodInstance &instance,
        const RuntimeEffectPodTransaction &transaction,
        std::vector<RuntimeDomainIntent> &out_intents,
        uint64_t *plan_hash = nullptr) const;
    bool schedule_application(
        State &state, const RuntimeEffectPodDefinition &definition,
        RuntimeEffectPodInstance &instance, int64_t day,
        std::vector<RuntimeEffectPodCommand> &commands,
        RuntimeEffectPodTransaction &transaction, std::string &error);
    bool compact_acked_transactions(State &state) const;
    void build_snapshot(const State &state, RuntimeEffectPodSnapshot &out,
                        const std::vector<int64_t> *metric_values_override = nullptr,
                        const std::vector<int64_t> *metric_revisions_override = nullptr) const;
    void rebuild_report(const RuntimeEffectPodPlan *plan = nullptr);
    void publish_current_state_or_defer();
    void rebuild_instance_id_index();
    void ensure_nonzero_metric_indices() const;
    uint64_t compute_state_hash(const State &state) const noexcept;

    RuntimeEffectPodCatalog _catalog;
    uint64_t _catalog_revision = 0;
    uint32_t _instance_capacity = 4096u;
    uint32_t _transaction_capacity = RUNTIME_EFFECT_POD_MAX_TRANSACTIONS;
    uint32_t _command_capacity = RUNTIME_EFFECT_POD_MAX_COMMAND_ARENA;
    int64_t _next_transaction_id = 1;
    State _current;
    State _next;
    std::unordered_map<int64_t, int32_t> _instance_id_index;
    RuntimeEffectPodSnapshot _snapshot;
    RuntimeEffectPodPlan *_active_plan = nullptr;
    RuntimeEffectPodReport _report{};
    uint32_t _mutation_batch_depth = 0;
    bool _mutation_batch_dirty = false;
    uint64_t _metrics_version = 1;
    uint64_t _content_version = 1;
    mutable uint64_t _nonzero_metrics_cache_version = 0;
    mutable std::vector<uint32_t> _nonzero_metric_value_indices;
    mutable std::vector<uint32_t> _nonzero_metric_revision_indices;
    bool _configured = false;
    bool _plan_ready = false;
    bool _plan_populate_snapshot = true;
    bool _plan_content_changed = false;
    mutable RuntimeCommittedViewVersion _view_cursor;
};

static_assert(std::is_trivially_copyable_v<RuntimeEffectPodCondition>);
static_assert(std::is_trivially_copyable_v<RuntimeEffectPodInstruction>);
static_assert(std::is_trivially_copyable_v<RuntimeEffectPodCommandDefinition>);
static_assert(std::is_trivially_copyable_v<RuntimeEffectPodDefinition>);
static_assert(std::is_trivially_copyable_v<RuntimeEffectPodInstance>);
static_assert(std::is_trivially_copyable_v<RuntimeEffectPodCommand>);
static_assert(std::is_trivially_copyable_v<RuntimeEffectPodTransaction>);

// F8: immutable Effect POD snapshot ring (mirrors RuntimeModifierSnapshotRing).
class RuntimeEffectSnapshotRing {
public:
    RuntimeEffectSnapshotRing();
    bool try_begin_write(uint32_t &index);
    RuntimeEffectPodSnapshot &write_buffer(uint32_t index) {
        return _slots[index].snapshot;
    }
    const RuntimeEffectPodSnapshot &read_buffer(uint32_t index) const {
        return _slots[index].snapshot;
    }
    void publish(uint32_t index);
    bool try_acquire_latest(uint64_t after_generation, uint32_t &index);
    void release(uint32_t index);
    void reset();
    uint64_t publish_drop_count() const {
        return _publish_drop_count.load(std::memory_order_relaxed);
    }
    static bool self_test();

private:
    enum : uint8_t { FREE = 0, WRITING = 1, READY = 2, READING = 3 };
    struct Slot {
        std::atomic<uint8_t> state{FREE};
        RuntimeEffectPodSnapshot snapshot{};
    };
    std::array<Slot, RUNTIME_SNAPSHOT_RING_SIZE> _slots{};
    std::atomic<uint64_t> _published_generation{0};
    std::atomic<uint64_t> _publish_drop_count{0};
};

} // namespace pk
