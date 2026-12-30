#include "runtime_checkpoint_wire.h"
#include "native_simulation_day_context.h"
#include "native_simulation_host_military.h"
#include "world_ext_military_council.h"
#include "runtime_narrative.h"
#include "pk_log.h"
#include "economy_api.h"
#include "runtime_vision.h"
#include "world_ext.h"

#include <algorithm>
#include <atomic>
#include <utility>

namespace pk {

namespace {
godot::Dictionary invalid_military_event_checkpoint() {
    godot::Dictionary out;
    out["ok"] = false;
    out["reason"] = "military_forwarder_invalid";
    return out;
}
} // namespace

std::vector<uint8_t> NativeMilitaryRuntime::encode_checkpoint() const {
    CheckpointWriter out;
    out.bytes = encode();
    out.field(uint32_t{0x314a444d}); // MDJ1
    out.field(event_cursor);
    out.field(event_tick);
    out.field(events_forwarded);
    return std::move(out.bytes);
}

godot::Dictionary NativeMilitaryRuntime::restore_checkpoint(const godot::PackedByteArray &bytes) {
    constexpr int64_t tail_size = 28;
    const int64_t tail_at = bytes.size() - tail_size;
    if (tail_at < 0 || bytes.decode_u32(tail_at) != 0x314a444d) {
        return restore(bytes);
    }
    const int64_t cursor = bytes.decode_s64(tail_at + 4);
    const int64_t tick = bytes.decode_s64(tail_at + 12);
    const int64_t forwarded = bytes.decode_s64(tail_at + 20);
    if (cursor < 0 || tick < -1 || forwarded < 0)
        return invalid_military_event_checkpoint();
    auto result = restore(bytes.slice(0, tail_at));
    if (bool(result.get("ok", false))) {
        event_cursor = cursor;
        event_tick = tick;
        events_forwarded = forwarded;
    }
    return result;
}


void NativeSimulationHost::sample_narrative_military(NarrativeCountryView &out) const {
    if (!_executor_military) return;
    sample_narrative_military_country(_executor_military->core(), out);
    if (const auto *country = _country_pod_authority.borrow_state())
        out.diplomacy.names = country->country_display_names;
    sample_narrative_diplomacy(_executor_military->core(), out);
}

bool NativeSimulationHost::submit_narrative_diplomacy(const NarrativeDiplomacyReply &reply, int64_t day) {
    if (!_executor_military) return false;
    return _executor_military->submit_diplomacy_reply(_executor_narrative->player(), reply, day);
}

void NativeSimulationHost::attach_military(std::shared_ptr<NativeMilitaryRuntime> military) {
    _initial_military_frame.reset();
    _executor_military = std::move(military);
    if (_executor_military) {
        _executor_military->_runtime_host = this;
        if (_has_pending_restore &&
                (_pending_restore_bundle.section_mask & RUNTIME_SAVE_SECTION_MILITARY_TERRAIN) != 0) {
            std::string error;
            if (!_executor_military->restore_terrain(_pending_restore_bundle.military_terrain_bytes, error))
                log_error("military terrain restore: %s", error.c_str());
        }
        if (_executor_vision && _executor_vision->frame) {
            const auto &frame = *_executor_vision->frame;
            _executor_military->prepare_exploration(_executor_vision->player_slot, frame.explored, frame.day, frame.revision, &frame.visible);
        }
        _executor_military->country_state = _country_pod_authority.borrow_state();
        _executor_military->sync_unlock_view();
        _initial_military_frame = _executor_military->prepare_frame(_executor_military->last_result);
    }
}

bool NativeSimulationHost::military_executor_active() const noexcept {
    return _executor_military && _state.load(std::memory_order_acquire) != RuntimeWorkerState::STOPPED &&
        _mode.load(std::memory_order_acquire) == RuntimeSimulationMode::ACTIVE &&
        _requested_authority_mask.load(std::memory_order_acquire) == RUNTIME_ALL_DOMAIN_MASK;
}

bool NativeSimulationHost::submit_military_commands(std::shared_ptr<MilitaryCommandBatch> batch) {
    {
        int64_t day = 0;
        auto admission = admit_command(day);
        if (!admission.accepted() || !military_executor_active()) return false;
        batch->committed_at_admission = committed_day_value();
        batch->frozen_at_admission = frozen_command_day();
        batch->day = std::max({day, batch->committed_at_admission + 1, batch->frozen_at_admission + 1});
        if (!_executor_military->stamp_commands(*batch)) return true;
        std::lock_guard<std::mutex> control(_control_mutex);
        if (_military_commands.size() == RUNTIME_COMMAND_QUEUE_CAPACITY) return false;
        _military_commands.push_back(std::make_shared<MilitaryCommandBatch>(*batch));
    }
    if (inline_daily_mode()) service_military_commands();
    else _control_cv.notify_one();
    return true;
}

bool NativeSimulationHost::service_military_commands() {
    {
        std::lock_guard<std::mutex> control(_control_mutex);
        if (_military_commands.empty()) return false;
    }
    std::lock_guard<std::mutex> boundary(_economy_authority_boundary_mutex);
    std::deque<std::shared_ptr<MilitaryCommandBatch>> pending;
    {
        std::lock_guard<std::mutex> control(_control_mutex);
        pending.swap(_military_commands);
    }
    if (pending.empty()) return false;
    auto &military = *_executor_military;
    military.country_state = _country_pod_authority.borrow_state();
    for (const auto &batch : pending) {
        // submit() consumes variable-length payloads. Preserve only the player's
        // targets before admission, including every member of an atomic batch.
        std::vector<godot::Dictionary> targets;
        for (const auto &row : batch->rows) {
            if (row.caller_sequence > 0 && row.command.country == confirmation_country() && row.error.empty() &&
                    row.command_name != "military.state.build" && row.command_name != "military.state.demolish")
                targets.push_back(council_military_order(military, row.command));
            else targets.emplace_back();
        }
        military.admit(*batch);
        size_t index = 0;
        for (const auto &row : batch->rows) {
            auto &order = targets[index++];
            if (!order.is_empty() && row.effective_day >= 0) {
                order["command"] = godot::String::utf8(row.command_name.c_str());
                order["sequence"] = row.caller_sequence;
                order["due"] = row.effective_day;
                order["admission"] = true;
                order["ok"] = true;
                const godot::Array subjects = order["subjects"];
                order.erase("subjects");
                for (int i = 0; i < subjects.size(); ++i) {
                    order["subject"] = subjects[i];
                    observe_council_result(order);
                }
            }
            if (row.effective_day < 0 || row.error.empty()) continue;
            godot::Dictionary result;
            result["ok"] = false;
            result["code"] = godot::String(row.error.c_str());
            publish_boundary_command_result(row.command_name.c_str(), row.caller_sequence, std::move(result));
        }
    }
    // Boundary admissions refresh the current day without advancing its generation.
    // As in publish_day, the executor is the sole writer of the commit.
    if (const auto current = std::atomic_load(&_latest_commit)) {
        auto updated = std::make_shared<RuntimeCommit>(*current);
        updated->military = military.prepare_frame(military.last_result, static_cast<int64_t>(pending.size()));
        std::atomic_store(&_latest_commit, std::shared_ptr<const RuntimeCommit>(std::move(updated)));
    }
    return true;
}

const char *NativeSimulationHost::preflight_military_construction(
        uint64_t country, int32_t cell, int32_t type, bool demolishing,
        int64_t day, int32_t &building, int32_t &slot) const {
    const auto *state = _country_pod_authority.borrow_state();
    if (!_executor_military || state == nullptr || !on_worker_thread())
        return "military_executor_unavailable";
    return _executor_military->preflight_construction(
        *state, country, cell, type, demolishing, day, building, slot);
}

void NativeSimulationHost::commit_military_construction(
        int32_t cell, int32_t building, int32_t slot, int64_t day, int64_t ready_day) {
    _executor_military->commit_construction(cell, building, slot, day, ready_day);
}

const char *NativeSimulationHost::stage_military(DayExecution &day) {
    if (!_executor_military || day.commit.completed_domain_mask != RUNTIME_ALL_DOMAIN_MASK ||
        _requested_authority_mask.load(std::memory_order_acquire) != RUNTIME_ALL_DOMAIN_MASK) return nullptr;
    auto &military = *_executor_military;
    military.country_state = _country_pod_authority.borrow_state();
    if (military._economy_runtime && military.country_state) {
        economy_api::retire_military_forecasts(*military._economy_runtime,
            military.country_state->country_active, military.country_state->country_generation);
    }
    military._modifier_runtime = _economy_modifier_view;
    const auto index = day.plan.context.day;
    if (day.environment != nullptr) {
        if (const char *error = military.prepare_day(*day.environment)) return error;
    }
    if (_executor_vision) {
        const auto &vision = *_executor_vision->frame;
        military.prepare_exploration(_executor_vision->player_slot, vision.explored, index, vision.revision, &vision.visible);
    }
    if (military.should_run(index)) {
        military.last_result = military.run_day(index);
        for (const auto &rejection : military.take_player_rejections()) {
            godot::Dictionary result;
            result["ok"] = rejection.ok;
            result["code"] = rejection.reason;
            result["settled_day"] = index;
            publish_boundary_command_result(rejection.command, rejection.caller_sequence, std::move(result));
        }
        if (!static_cast<bool>(military.last_result.get("ok", false)) &&
            godot::String(military.last_result.get("reason", "")) != "military_intent_submit_failed")
            return "military_stage_failed";
    } else {
        military.record_idle_tax(index);
        military.last_result = godot::Dictionary();
        military.last_result["ok"] = true;
        military.last_result["path"] = "native_military_skip";
        military.last_result["day_index"] = index;
    }
    return military.forward_events(index) ? nullptr : "military_events_submission_failed";
}

std::shared_ptr<const RuntimeMilitaryFrame> NativeSimulationHost::latest_military_frame() const {
    const auto commit = std::atomic_load_explicit(&_latest_commit, std::memory_order_acquire);
    return commit ? commit->military : nullptr;
}

std::shared_ptr<const RuntimeMilitaryFrame> NativeSimulationHost::prepare_military_day() {
    if (!military_executor_active()) return nullptr;
    auto &military = *_executor_military;
    // Vision is solved after movement. Publish today's explored claims and
    // use this exact frame for admission before the next military step.
    if (_executor_vision && _executor_vision->frame) {
        const auto &frame = *_executor_vision->frame;
        military.prepare_exploration(_executor_vision->player_slot, frame.explored, frame.day, frame.revision, &frame.visible);
    }
    return military.prepare_frame(military.last_result);
}

} // namespace pk
