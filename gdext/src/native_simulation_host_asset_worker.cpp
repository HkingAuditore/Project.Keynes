#include "economy_authority_transfer.h"
#include "economy_invariant_probe.h"
#if defined(_WIN32)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#endif
#include "native_simulation_host.h"
#include "native_simulation_day_context.h"
#include "runtime_module_descriptor.h"
#include <cassert>
#include "country_core_apply.h"
#include "country_ai_runtime.h"
#include "country_runtime.h"
#include "economy_runtime.h"
#include "economy_hash.h"
#include "effect_magnitude.h"
#include "runtime_economy_ecp2.h"
#include "native_parallel_executor.h"
#include "runtime_climate_parity.h"
#include "runtime_switch_registry.h"
#include "pk_log.h"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cmath>
#include <exception>
#include <limits>
#include <type_traits>
#include <unordered_set>

#if defined(_WIN32)
#include <windows.h>
#endif

#include "native_simulation_host_support.h"

namespace pk {

namespace {

bool economy_asset_operation_debits_country(
        RuntimeEconomyAssetOperation operation) noexcept {
    using Op = RuntimeEconomyAssetOperation;
    return operation == Op::RESEARCH_PURCHASE ||
        operation == Op::FISCAL_RESERVE ||
        operation == Op::CASH_TO_COHORT ||
        operation == Op::GOOD_TO_MARKET ||
        operation == Op::GOOD_FROM_MARKET ||
        operation == Op::TREASURY_SPEND;
}

bool economy_asset_operation_debits_country_goods(
        RuntimeEconomyAssetOperation operation) noexcept {
    using Op = RuntimeEconomyAssetOperation;
    return operation == Op::GOOD_TO_MARKET ||
        operation == Op::TREASURY_SPEND;
}

int32_t find_country_slot_for_asset(
        const RuntimeCountryPodSnapshot &state,
        int32_t hint_slot, uint64_t handle) noexcept {
    if (hint_slot >= 0 &&
        hint_slot < static_cast<int32_t>(state.country_count)) {
        return hint_slot;
    }
    if (handle == 0) return -1;
    const uint32_t raw_slot = static_cast<uint32_t>(handle & 0xffffffffULL);
    const uint32_t generation = static_cast<uint32_t>(handle >> 32u);
    if (raw_slot >= state.country_count ||
        raw_slot >= state.country_active.size() ||
        raw_slot >= state.country_generation.size() ||
        state.country_active[raw_slot] == 0 ||
        state.country_generation[raw_slot] != generation) {
        return -1;
    }
    return static_cast<int32_t>(raw_slot);
}

int64_t reserved_uncommitted_country_cash_locked(
        const std::unordered_map<uint64_t, RuntimeEconomyAssetRequest> &requests,
        const std::unordered_map<uint64_t, RuntimeEconomyAssetResult> &terminals,
        const std::unordered_set<uint64_t> &committed,
        int32_t country_slot, uint64_t exclude_request_id) noexcept {
    if (country_slot < 0) return 0;
    int64_t total = 0;
    for (const auto &entry : requests) {
        if (entry.first == exclude_request_id) continue;
        const RuntimeEconomyAssetRequest &req = entry.second;
        if (req.country_slot != country_slot) continue;
        if (!economy_asset_operation_debits_country(req.operation)) continue;
        if (req.state != RuntimeEconomyAssetState::COUNTRY_PREPARED) continue;
        if (committed.find(entry.first) != committed.end()) continue;
        const auto term = terminals.find(entry.first);
        if (term != terminals.end() &&
            (term->second.code == RuntimeEconomyAssetResultCode::REJECTED ||
             term->second.code == RuntimeEconomyAssetResultCode::FAULTED)) {
            continue;
        }
        const int64_t reserved = std::max<int64_t>(0, req.reserved_cash);
        if (total > std::numeric_limits<int64_t>::max() - reserved) {
            return std::numeric_limits<int64_t>::max();
        }
        total += reserved;
    }
    return total;
}

int64_t reserved_uncommitted_country_good_locked(
        const std::unordered_map<uint64_t, RuntimeEconomyAssetRequest> &requests,
        const std::unordered_map<uint64_t, RuntimeEconomyAssetResult> &terminals,
        const std::unordered_set<uint64_t> &committed,
        int32_t country_slot, uint64_t country_handle, int32_t good_id,
        uint64_t exclude_request_id, bool include_created) noexcept {
    if ((country_slot < 0 && country_handle == 0) || good_id < 0) return 0;
    int64_t total = 0;
    for (const auto &entry : requests) {
        if (entry.first == exclude_request_id) continue;
        const RuntimeEconomyAssetRequest &req = entry.second;
        if (!economy_asset_operation_debits_country_goods(req.operation)) continue;
        if (req.state != RuntimeEconomyAssetState::COUNTRY_PREPARED &&
            !(include_created &&
              req.state == RuntimeEconomyAssetState::CREATED)) {
            continue;
        }
        const bool same_country =
            (country_slot >= 0 && req.country_slot == country_slot) ||
            (req.country_slot < 0 && country_handle != 0 &&
             req.country_handle == country_handle);
        if (!same_country) continue;
        if (committed.find(entry.first) != committed.end()) continue;
        const auto term = terminals.find(entry.first);
        if (term != terminals.end() &&
            (term->second.code == RuntimeEconomyAssetResultCode::REJECTED ||
             term->second.code == RuntimeEconomyAssetResultCode::FAULTED)) {
            continue;
        }
        for (uint32_t i = 0; i < req.good_count &&
             i < RUNTIME_ECONOMY_ASSET_GOOD_CAPACITY; ++i) {
            if (req.good_ids[i] != good_id) continue;
            const int64_t reserved = std::max<int64_t>(0, req.good_quantities[i]);
            if (total > std::numeric_limits<int64_t>::max() - reserved) {
                return std::numeric_limits<int64_t>::max();
            }
            total += reserved;
        }
    }
    return total;
}

} // namespace

uint32_t NativeSimulationHost::prepare_economy_origin_country_assets(
        std::string &error) {
    error.clear();
    if (!_country_pod_configured.load(std::memory_order_acquire)) return 0u;
    if (!domain_is_worker_authoritative(RuntimeDomainId::COUNTRY) &&
        !country_authority_owner_is_worker()) {
        return 0u;
    }

    const auto sort_origin_queue_locked = [this]() {
        std::sort(_economy_origin_asset_queue.begin(),
                  _economy_origin_asset_queue.end(),
                  [this](uint64_t lhs, uint64_t rhs) {
            const auto &a = _country_economy_asset_requests.at(lhs);
            const auto &b = _country_economy_asset_requests.at(rhs);
            if (a.day != b.day) return a.day < b.day;
            if (a.operation_sequence != b.operation_sequence)
                return a.operation_sequence < b.operation_sequence;
            if (a.continuation_index != b.continuation_index)
                return a.continuation_index < b.continuation_index;
            return lhs < rhs;
        });
    };

    // Recover CREATED orphans left after older prepare cleared the origin
    // queue then failed: without this, Economy parks forever, Climate stops
    // consuming, and WorldClock nails climate_input_capacity_day_barrier.
    {
        std::lock_guard<std::mutex> lock(_country_transport_mutex);
        bool recovered = false;
        for (const auto &entry : _country_economy_asset_requests) {
            if (entry.second.origin_domain !=
                    static_cast<uint32_t>(RuntimeDomainId::ECONOMY)) {
                continue;
            }
            if (entry.second.state != RuntimeEconomyAssetState::CREATED)
                continue;
            if (_country_economy_asset_terminal_results.find(entry.first) !=
                    _country_economy_asset_terminal_results.end()) {
                continue;
            }
            if (std::find(_economy_origin_asset_queue.begin(),
                          _economy_origin_asset_queue.end(),
                          entry.first) != _economy_origin_asset_queue.end()) {
                continue;
            }
            _economy_origin_asset_queue.push_back(entry.first);
            recovered = true;
        }
        if (recovered) sort_origin_queue_locked();
    }

    uint32_t prepared = 0u;
    while (true) {
        uint64_t request_id = 0;
        RuntimeEconomyAssetRequest request;
        bool already_prepared = false;
        {
            std::lock_guard<std::mutex> lock(_country_transport_mutex);
            if (_economy_origin_asset_queue.empty()) break;
            request_id = _economy_origin_asset_queue.front();
            _economy_origin_asset_queue.pop_front();
            const auto it = _country_economy_asset_requests.find(request_id);
            if (it == _country_economy_asset_requests.end()) continue;
            request = it->second;
            already_prepared =
                request.state == RuntimeEconomyAssetState::COUNTRY_PREPARED;
        }
        if (!already_prepared) {
            const RuntimeEconomyAssetRequest stored_request = request;
            std::string snap_error;
            // Economy-origin requests can arrive while Country is building
            // its dated plan.  The committed snapshot still represents the
            // previous boundary, while the plan already contains same-day
            // cash credits and debits. Prepare against the live plan, while
            // also respecting authority_state and in-flight uncommitted
            // reservations so commit cannot later fail with cash insufficiency.
            const bool plan_active =
                _country_pod_plan_active.load(std::memory_order_acquire);
            const RuntimeCountryPodSnapshot *authority_state =
                _country_pod_authority.borrow_state();
            const RuntimeCountryPodSnapshot *borrowed =
                plan_active ? &_country_pod_plan.next_state : authority_state;
            if (borrowed == nullptr) {
                snap_error = "country_pod_not_bootstrapped";
            }
            bool prepared_ok = borrowed != nullptr &&
                country_core_apply_economy_asset_prepare(
                    *borrowed, _country_pod_catalog, request, snap_error);
            if (prepared_ok &&
                economy_asset_operation_debits_country(request.operation) &&
                request.reserved_cash > 0) {
                const int32_t slot = request.country_slot;
                int64_t effective_cash =
                    borrowed->country_cash[static_cast<size_t>(slot)];
                if (plan_active && authority_state != nullptr &&
                    slot >= 0 &&
                    slot < static_cast<int32_t>(authority_state->country_count)) {
                    effective_cash = std::min(
                        effective_cash,
                        authority_state->country_cash[static_cast<size_t>(slot)]);
                }
                int64_t in_flight = 0;
                {
                    std::lock_guard<std::mutex> lock(_country_transport_mutex);
                    in_flight = reserved_uncommitted_country_cash_locked(
                        _country_economy_asset_requests,
                        _country_economy_asset_terminal_results,
                        _country_economy_asset_committed,
                        slot, request.request_id);
                }
                const int64_t available =
                    std::max<int64_t>(0, effective_cash - in_flight);
                if (request.operation == RuntimeEconomyAssetOperation::FISCAL_RESERVE) {
                    if (available <= 0) {
                        prepared_ok = false;
                        snap_error = "country_economy_asset_cash_insufficient";
                    } else if (available < request.reserved_cash) {
                        request.reserved_cash = available;
                        request.reserved_goods_total = available;
                        request.prepared_quantity = available;
                    }
                } else if (available < request.reserved_cash) {
                    prepared_ok = false;
                    snap_error = "country_economy_asset_cash_insufficient";
                }
            }
            if (prepared_ok &&
                economy_asset_operation_debits_country_goods(request.operation) &&
                request.good_count > 0) {
                const int32_t slot = request.country_slot;
                const size_t country = static_cast<size_t>(slot);
                for (uint32_t i = 0; i < request.good_count &&
                     i < RUNTIME_ECONOMY_ASSET_GOOD_CAPACITY; ++i) {
                    const int32_t good = request.good_ids[i];
                    const int64_t qty = request.good_quantities[i];
                    if (qty <= 0) continue;
                    if (good < 0 || good >= static_cast<int32_t>(borrowed->good_count)) {
                        prepared_ok = false;
                        snap_error = "country_economy_asset_good_invalid";
                        break;
                    }
                    int64_t req_for_good = qty;
                    for (uint32_t j = i + 1; j < request.good_count &&
                         j < RUNTIME_ECONOMY_ASSET_GOOD_CAPACITY; ++j) {
                        if (request.good_ids[j] == good && request.good_quantities[j] > 0) {
                            req_for_good = req_for_good >
                                std::numeric_limits<int64_t>::max() - request.good_quantities[j]
                                ? std::numeric_limits<int64_t>::max()
                                : req_for_good + request.good_quantities[j];
                        }
                    }
                    const size_t good_idx = country * borrowed->good_count +
                        static_cast<size_t>(good);
                    int64_t effective_stock = borrowed->country_goods[good_idx];
                    if (plan_active && authority_state != nullptr &&
                        slot >= 0 &&
                        slot < static_cast<int32_t>(authority_state->country_count) &&
                        good < static_cast<int32_t>(authority_state->good_count)) {
                        effective_stock = std::min(
                            effective_stock,
                            authority_state->country_goods[
                                country * authority_state->good_count +
                                static_cast<size_t>(good)]);
                    }
                    int64_t in_flight = 0;
                    {
                        std::lock_guard<std::mutex> lock(_country_transport_mutex);
                        in_flight = reserved_uncommitted_country_good_locked(
                            _country_economy_asset_requests,
                            _country_economy_asset_terminal_results,
                            _country_economy_asset_committed,
                            slot, request.country_handle, good,
                            request.request_id, false);
                    }
                    const int64_t available =
                        std::max<int64_t>(0, effective_stock - in_flight);
                    if (available < req_for_good) {
                        prepared_ok = false;
                        snap_error = "country_economy_asset_goods_insufficient";
                        break;
                    }
                }
            }
            if (!prepared_ok) {
                // Soft-reject this wire id so research/fiscal continuations
                // observe a terminal instead of a CREATED orphan. Preserve the
                // canonical stored request identity (country_slot /
                // country_generation) because _country_economy_asset_requests
                // was never transitioned to COUNTRY_PREPARED; using the
                // locally mutated copy would trigger an identity/generation
                // mismatch in submit_country_economy_asset_result.
                RuntimeEconomyAssetResult rejected;
                rejected.code = RuntimeEconomyAssetResultCode::REJECTED;
                rejected.state = RuntimeEconomyAssetState::REJECTED;
                rejected.accepted = 0;
                rejected.session_epoch = stored_request.session_epoch;
                rejected.transaction_id = stored_request.transaction_id;
                rejected.request_id = stored_request.request_id;
                rejected.operation = stored_request.operation;
                rejected.continuation_index = stored_request.continuation_index;
                rejected.day = stored_request.day;
                rejected.country_generation = stored_request.country_generation;
                rejected.peer_generation = stored_request.peer_generation;
                rejected.committed_peer_generation = stored_request.peer_generation;
                rejected.country_slot = stored_request.country_slot;
                rejected.target_slot = stored_request.target_slot;
                const std::string reason = snap_error.empty()
                    ? "country_worker_economy_prepare_failed" : snap_error;
                const size_t n = std::min(reason.size(),
                                          rejected.reason.size() - 1u);
                std::memcpy(rejected.reason.data(), reason.data(), n);
                rejected.reason[n] = '\0';
                std::string submit_error;
                if (!submit_country_economy_asset_result(rejected,
                                                        submit_error)) {
                    std::lock_guard<std::mutex> lock(_country_transport_mutex);
                    _economy_origin_asset_queue.push_front(request_id);
                    sort_origin_queue_locked();
                    error = submit_error.empty() ? reason : submit_error;
                    return prepared;
                }
                continue;
            }
            request.state = RuntimeEconomyAssetState::COUNTRY_PREPARED;
            std::lock_guard<std::mutex> lock(_country_transport_mutex);
            _country_economy_asset_requests[request_id] = request;
        }
        std::string publish_error;
        if (!publish_country_economy_asset_requests({request}, publish_error)) {
            std::lock_guard<std::mutex> lock(_country_transport_mutex);
            _economy_origin_asset_queue.push_front(request_id);
            sort_origin_queue_locked();
            error = publish_error.empty()
                ? "country_worker_economy_request_failed" : publish_error;
            return prepared;
        }
        ++prepared;
    }
    if (prepared > 0u) {
        _country_peer_signal.fetch_add(1, std::memory_order_acq_rel);
        _control_cv.notify_all();
    }
    return prepared;
}

bool NativeSimulationHost::flush_country_economy_asset_commits(
        std::string &error, uint64_t settle_request_id,
        bool skip_audit_snapshot, int64_t shadow_through_day) {
    error.clear();
    struct PendingCommit {
        uint64_t request_id = 0;
        RuntimeEconomyAssetRequest request;
        RuntimeEconomyAssetResult result;
    };
    std::vector<PendingCommit> pending;
    const bool shadow = _mode.load(std::memory_order_acquire) ==
        RuntimeSimulationMode::SHADOW;
    {
        std::lock_guard<std::mutex> lock(_country_transport_mutex);
        pending.reserve(_country_economy_asset_terminal_results.size());
        for (const auto &entry : _country_economy_asset_terminal_results) {
            if (_country_economy_asset_committed.find(entry.first) !=
                    _country_economy_asset_committed.end()) {
                continue;
            }
            const auto request = _country_economy_asset_requests.find(entry.first);
            if (request == _country_economy_asset_requests.end()) continue;
            // The synchronous producer can lead SHADOW by several days. Apply
            // its mirrored treasury results at the same Country boundary as
            // the reference, never all at once on the worker's next pulse.
            if (shadow &&
                (shadow_through_day < 0 ||
                 request->second.day > shadow_through_day)) {
                continue;
            }
            // Country day-start / Economy stage-end flush must not debit
            // treasury for COMPLETED RESEARCH_PURCHASE before Economy phase 4
            // credits merchants in the same conservation window. Early flush
            // left opening cash already reduced while merchant credit landed
            // next epoch → money_conservation_failed / goods_error. The same
            // holds for wire ids whose Economy leg runs in the continuation
            // (colonization market purchase and treasury-to-cargo transfer).
            if (!shadow && (request->second.operation ==
                     RuntimeEconomyAssetOperation::RESEARCH_PURCHASE ||
                 _country_economy_asset_self_settled.count(entry.first) != 0) &&
                entry.second.code ==
                    RuntimeEconomyAssetResultCode::COMPLETED &&
                settle_request_id != entry.first) {
                continue;
            }
            pending.push_back(PendingCommit{
                entry.first, request->second, entry.second});
        }
    }
    // The terminal-result store is keyed by request id and does not preserve
    // admission order.  Applying it in map order lets a same-boundary spend
    // run before an earlier credit, so the replay sees temporary cash
    // insufficiency and escalates a recoverable rejection into a worker fault.
    // Both ACTIVE and SHADOW must replay the sealed operation order.
    std::sort(pending.begin(), pending.end(),
        [](const PendingCommit &a, const PendingCommit &b) {
            if (a.request.day != b.request.day)
                return a.request.day < b.request.day;
            if (a.request.operation_sequence != b.request.operation_sequence)
                return a.request.operation_sequence < b.request.operation_sequence;
            if (a.request.continuation_index != b.request.continuation_index)
                return a.request.continuation_index < b.request.continuation_index;
            return a.request_id < b.request_id;
        });
    const bool plan_active = _country_pod_plan_active.load(std::memory_order_acquire);
    uint32_t applied = 0u;
    for (const PendingCommit &item : pending) {
        const bool research_cash_drift =
            item.request.operation == RuntimeEconomyAssetOperation::RESEARCH_PURCHASE &&
            item.result.code == RuntimeEconomyAssetResultCode::COMPLETED;
        // A deferred goods-only TREASURY_SPEND (colonization phase 5) has no
        // Economy-side mutation yet; if treasury goods changed between prepare
        // and commit (e.g. Country era sink or legacy save state), downgrade to
        // REJECTED just like research_cash_drift instead of faulting the worker.
        const bool treasury_goods_drift =
            item.request.operation == RuntimeEconomyAssetOperation::TREASURY_SPEND &&
            item.request.target_handle == 0 &&
            item.request.requested_cash == 0 &&
            item.result.code == RuntimeEconomyAssetResultCode::COMPLETED;
        if (plan_active) {
            // Check authority_state cash and goods BEFORE mutating next_state so
            // a drift or insufficiency cannot leave next_state debited while
            // authority_state rejects the same commit.
            const RuntimeCountryPodSnapshot *authority_state =
                _country_pod_authority.borrow_state();
            if (economy_asset_operation_debits_country(item.request.operation) &&
                (item.result.code == RuntimeEconomyAssetResultCode::COMPLETED ||
                 item.result.code == RuntimeEconomyAssetResultCode::PEER_APPLIED) &&
                authority_state != nullptr &&
                item.request.country_slot >= 0 &&
                item.request.country_slot <
                    static_cast<int32_t>(authority_state->country_count)) {
                const int64_t commit_cash = item.result.committed_cash != 0
                    ? item.result.committed_cash : item.request.reserved_cash;
                if (commit_cash > 0 &&
                    authority_state->country_cash[static_cast<size_t>(
                        item.request.country_slot)] < commit_cash) {
                    error = "country_economy_asset_cash_insufficient";
                    if (!research_cash_drift) return false;
                    RuntimeEconomyAssetResult rejected = item.result;
                    rejected.code = RuntimeEconomyAssetResultCode::REJECTED;
                    rejected.state = RuntimeEconomyAssetState::REJECTED;
                    rejected.accepted = 0;
                    std::snprintf(rejected.reason.data(), rejected.reason.size(),
                                  "%s", error.c_str());
                    error.clear();
                    if (!country_core_apply_economy_asset_commit(
                            _country_pod_plan.next_state, _country_pod_catalog,
                            item.request, rejected, error))
                        return false;
                    std::lock_guard<std::mutex> lock(_country_transport_mutex);
                    _country_economy_asset_terminal_results[item.request_id] = rejected;
                    _country_economy_asset_committed.insert(item.request_id);
                    continue;
                }
                if (economy_asset_operation_debits_country_goods(item.request.operation) &&
                    item.request.good_count > 0) {
                    const size_t country = static_cast<size_t>(item.request.country_slot);
                    bool authority_goods_short = false;
                    for (uint32_t i = 0; i < item.request.good_count &&
                         i < RUNTIME_ECONOMY_ASSET_GOOD_CAPACITY; ++i) {
                        const int32_t good = item.request.good_ids[i];
                        const int64_t qty = item.request.good_quantities[i];
                        if (qty <= 0 || good < 0 ||
                            good >= static_cast<int32_t>(authority_state->good_count)) {
                            continue;
                        }
                        const size_t idx = country * authority_state->good_count +
                            static_cast<size_t>(good);
                        if (idx < authority_state->country_goods.size() &&
                            authority_state->country_goods[idx] < qty) {
                            authority_goods_short = true;
                            break;
                        }
                    }
                    if (authority_goods_short) {
                        error = "country_economy_asset_goods_insufficient";
                        if (!treasury_goods_drift) return false;
                        RuntimeEconomyAssetResult rejected = item.result;
                        rejected.code = RuntimeEconomyAssetResultCode::REJECTED;
                        rejected.state = RuntimeEconomyAssetState::REJECTED;
                        rejected.accepted = 0;
                        std::snprintf(rejected.reason.data(), rejected.reason.size(),
                                      "%s", error.c_str());
                        error.clear();
                        if (!country_core_apply_economy_asset_commit(
                                _country_pod_plan.next_state, _country_pod_catalog,
                                item.request, rejected, error))
                            return false;
                        std::lock_guard<std::mutex> lock(_country_transport_mutex);
                        _country_economy_asset_terminal_results[item.request_id] = rejected;
                        _country_economy_asset_committed.insert(item.request_id);
                        continue;
                    }
                }
            }
            // Plan next_state must see the debit so commit_day stays consistent.
            if (!country_core_apply_economy_asset_commit(
                    _country_pod_plan.next_state, _country_pod_catalog,
                    item.request, item.result, error)) {
                const bool recoverable_drift =
                    (research_cash_drift &&
                     error == "country_economy_asset_cash_insufficient") ||
                    (treasury_goods_drift &&
                     error == "country_economy_asset_goods_insufficient");
                if (!recoverable_drift) return false;
                RuntimeEconomyAssetResult rejected = item.result;
                rejected.code = RuntimeEconomyAssetResultCode::REJECTED;
                rejected.state = RuntimeEconomyAssetState::REJECTED;
                rejected.accepted = 0;
                std::snprintf(rejected.reason.data(), rejected.reason.size(),
                              "%s", error.c_str());
                error.clear();
                if (!country_core_apply_economy_asset_commit(
                        _country_pod_plan.next_state, _country_pod_catalog,
                        item.request, rejected, error))
                    return false;
                std::lock_guard<std::mutex> lock(_country_transport_mutex);
                _country_economy_asset_terminal_results[item.request_id] = rejected;
                _country_economy_asset_committed.insert(item.request_id);
                continue;
            }
            // Also persist onto authority without bumping generation. Otherwise
            // publish_country_worker_snapshot still serves the pre-debit base,
            // Economy credits merchants against a flat treasury view, and a later
            // discard_plan would resurrect cash after the peer side-effect.
            if (!_country_pod_authority.apply_economy_asset_commit_to_authority_state(
                    item.request, item.result, error)) {
                return false;
            }
            _country_pod_plan.header.dirty_families |= RUNTIME_DIRTY_COUNTRY_STATE;
        } else if (!_country_pod_authority.apply_economy_asset_result(
                       item.request, item.result, error)) {
            const bool recoverable_drift =
                (research_cash_drift &&
                 error == "country_economy_asset_cash_insufficient") ||
                (treasury_goods_drift &&
                 error == "country_economy_asset_goods_insufficient");
            if (!recoverable_drift) return false;
            RuntimeEconomyAssetResult rejected = item.result;
            rejected.code = RuntimeEconomyAssetResultCode::REJECTED;
            rejected.state = RuntimeEconomyAssetState::REJECTED;
            rejected.accepted = 0;
            std::snprintf(rejected.reason.data(), rejected.reason.size(),
                          "%s", error.c_str());
            error.clear();
            if (!_country_pod_authority.apply_economy_asset_result(
                    item.request, rejected, error))
                return false;
            std::lock_guard<std::mutex> lock(_country_transport_mutex);
            _country_economy_asset_terminal_results[item.request_id] = rejected;
            _country_economy_asset_committed.insert(item.request_id);
            continue;
        }
        std::lock_guard<std::mutex> lock(_country_transport_mutex);
        _country_economy_asset_committed.insert(item.request_id);
        ++applied;
    }
    // Authority treasury mutated outside an open plan must refresh the Economy
    // audit pin immediately. Otherwise opening/VERIFY keep reading the last
    // sealed day and report goods_error equal to the settled purchase.
    if (applied > 0u && !plan_active && !skip_audit_snapshot) {
        RuntimeCountryPodSnapshot audit_snap;
        std::string audit_error;
        if (_country_pod_authority.snapshot(audit_snap, audit_error)) {
            auto audit_copy =
                std::make_shared<const RuntimeCountryPodSnapshot>(
                    std::move(audit_snap));
            std::atomic_store_explicit(&_country_economy_audit_snapshot,
                                       audit_copy, std::memory_order_release);
        }
    }
    return true;
}

bool NativeSimulationHost::enqueue_economy_origin_country_asset(
        RuntimeEconomyAssetRequest request, std::string &error) {
    error.clear();
    if (request.request_id == 0)
        request.request_id = allocate_command_request_id();
    if (request.transaction_id == 0)
        request.transaction_id = request.request_id;
    if (request.session_epoch == 0)
        request.session_epoch = _country_worker_session_epoch;
    if (request.operation_sequence == 0)
        request.operation_sequence = request.request_id;
    request.origin_domain = static_cast<uint32_t>(RuntimeDomainId::ECONOMY);
    request.state = RuntimeEconomyAssetState::CREATED;
    std::string shape_error;
    if (!economy_asset_request_shape_valid(request, shape_error)) {
        error = shape_error.empty()
            ? "country_economy_asset_request_invalid" : shape_error;
        return false;
    }
    std::lock_guard<std::mutex> lock(_country_transport_mutex);
    const auto existing = _country_economy_asset_requests.find(request.request_id);
    if (existing != _country_economy_asset_requests.end()) {
        // A continuation retry repeats the original Economy-origin wire
        // request. Country may already have advanced it to COUNTRY_PREPARED;
        // treat that exact logical retry as idempotent rather than allocating
        // a second Country reservation.
        if (economy_asset_request_equal(existing->second, request) ||
            economy_asset_country_prepare_transition_valid(request,
                                                            existing->second)) {
            ++_country_economy_asset_protocol.duplicate_messages;
            return true;
        }
        error = "country_economy_asset_request_duplicate_mismatch";
        return false;
    }
    _country_economy_asset_requests.emplace(request.request_id, request);
    _economy_origin_asset_queue.push_back(request.request_id);
    std::sort(_economy_origin_asset_queue.begin(),
              _economy_origin_asset_queue.end(),
              [this](uint64_t lhs, uint64_t rhs) {
        const auto &a = _country_economy_asset_requests.at(lhs);
        const auto &b = _country_economy_asset_requests.at(rhs);
        if (a.day != b.day) return a.day < b.day;
        if (a.operation_sequence != b.operation_sequence)
            return a.operation_sequence < b.operation_sequence;
        if (a.continuation_index != b.continuation_index)
            return a.continuation_index < b.continuation_index;
        return lhs < rhs;
    });
    ++_country_economy_asset_protocol.pending_requests;
    _country_economy_asset_protocol.last_request_id = request.request_id;
    _country_economy_asset_protocol.last_transaction_id = request.transaction_id;
    // Wake the Country worker so same-day prepare can drain the origin queue
    // without waiting for the next unrelated peer signal.
    _country_peer_signal.fetch_add(1, std::memory_order_acq_rel);
    _control_cv.notify_all();
    return true;
}

bool NativeSimulationHost::prepare_worker_cohort_cash(
        RuntimeEconomyAssetRequest &request, std::string &error) {
    error.clear();
    // Contract violations. Wrong thread, Country not worker-authoritative, or
    // an operation outside the M2 cohort-cash pair are caller bugs: no retry
    // can make them valid.
    const bool gm_treasury_good =
        (request.operation == RuntimeEconomyAssetOperation::GOOD_FROM_MARKET ||
         request.operation == RuntimeEconomyAssetOperation::GOOD_TO_MARKET) &&
        request.target_slot == -1 && request.target_handle == 0 &&
        request.requested_cash == 0 && request.good_count == 1;
    if (!on_worker_thread() ||
        !domain_is_worker_authoritative(RuntimeDomainId::COUNTRY) ||
        (!gm_treasury_good &&
         request.operation != RuntimeEconomyAssetOperation::CASH_TO_COHORT &&
         request.operation != RuntimeEconomyAssetOperation::CASH_FROM_COHORT &&
         // Army pay (opcode 34) uses the same synchronous peer cycle for its
         // treasury debit: prepare -> Economy side effect -> finish, all inside
         // one epoch so the debit and the lane credit share an audit window.
         request.operation != RuntimeEconomyAssetOperation::TREASURY_SPEND)) {
        error = "country_worker_cohort_cash_boundary_invalid";
        return false;
    }
    // Timing window, not a contract violation. Country's plan for this day is
    // still open (its stage parked on a peer/asset terminal), so the POD
    // snapshot this prepare would read is mid-plan. Nothing has been allocated
    // or published yet, so the caller can safely retry on a later pulse once
    // commit_day closes the window.
    if (_country_pod_plan_active.load(std::memory_order_acquire)) {
        error = "country_economy_asset_country_plan_pending";
        return false;
    }
    request.session_epoch = _country_worker_session_epoch;
    request.request_id = allocate_command_request_id();
    request.transaction_id = request.request_id;
    request.operation_sequence = request.request_id;
    request.origin_domain = static_cast<uint32_t>(RuntimeDomainId::ECONOMY);
    const RuntimeCountryPodSnapshot *borrowed =
        _country_pod_authority.borrow_state();
    if (borrowed == nullptr) {
        error = "country_pod_not_bootstrapped";
        return false;
    }
    if (economy_asset_operation_debits_country(request.operation) &&
        request.requested_cash > 0) {
        const int32_t slot = find_country_slot_for_asset(
            *borrowed, request.country_slot, request.country_handle);
        if (slot >= 0) {
            int64_t in_flight = 0;
            {
                std::lock_guard<std::mutex> lock(_country_transport_mutex);
                in_flight = reserved_uncommitted_country_cash_locked(
                    _country_economy_asset_requests,
                    _country_economy_asset_terminal_results,
                    _country_economy_asset_committed,
                    slot, 0);
            }
            const int64_t available = std::max<int64_t>(
                0, borrowed->country_cash[static_cast<size_t>(slot)] - in_flight);
            const bool partial_fill =
                request.operation == RuntimeEconomyAssetOperation::CASH_TO_COHORT ||
                (request.operation == RuntimeEconomyAssetOperation::TREASURY_SPEND &&
                 request.target_handle != 0);
            if (partial_fill) {
                if (available <= 0) {
                    error = "country_economy_asset_cash_insufficient";
                    return false;
                }
                if (request.requested_cash > available) {
                    request.requested_cash = available;
                    request.requested_quantity = available;
                }
            } else if (available < request.requested_cash) {
                error = "country_economy_asset_cash_insufficient";
                return false;
            }
        }
    }
    if (gm_treasury_good) {
        const int32_t slot = find_country_slot_for_asset(
            *borrowed, request.country_slot, request.country_handle);
        const int32_t good = request.good_ids[0];
        if (slot < 0 || good < 0 ||
            good >= static_cast<int32_t>(borrowed->good_count) ||
            request.good_quantities[0] <= 0) {
            error = "country_economy_asset_good_invalid";
            return false;
        }
        const size_t good_idx = static_cast<size_t>(slot) * borrowed->good_count +
            static_cast<size_t>(good);
        if (good_idx >= borrowed->country_goods.size()) {
            error = "country_economy_asset_good_invalid";
            return false;
        }
        const int64_t stock = std::max<int64_t>(0, borrowed->country_goods[good_idx]);
        if (request.operation == RuntimeEconomyAssetOperation::GOOD_TO_MARKET) {
            int64_t in_flight = 0;
            {
                std::lock_guard<std::mutex> lock(_country_transport_mutex);
                in_flight = reserved_uncommitted_country_good_locked(
                    _country_economy_asset_requests,
                    _country_economy_asset_terminal_results,
                    _country_economy_asset_committed,
                    slot, request.country_handle, good, 0, true);
            }
            const int64_t available = std::max<int64_t>(0, stock - in_flight);
            if (available <= 0) {
                error = "country_economy_asset_goods_insufficient";
                return false;
            }
            if (request.good_quantities[0] > available) {
                request.good_quantities[0] = available;
                request.requested_quantity = available;
                request.requested_goods_total = available;
            }
        } else if (stock > INT64_MAX - request.good_quantities[0]) {
            error = "country_economy_asset_goods_overflow";
            return false;
        }
    } else if (economy_asset_operation_debits_country_goods(request.operation) &&
               request.good_count > 0) {
        const int32_t slot = find_country_slot_for_asset(
            *borrowed, request.country_slot, request.country_handle);
        if (slot >= 0) {
            const size_t country = static_cast<size_t>(slot);
            for (uint32_t i = 0; i < request.good_count &&
                 i < RUNTIME_ECONOMY_ASSET_GOOD_CAPACITY; ++i) {
                const int32_t good = request.good_ids[i];
                const int64_t qty = request.good_quantities[i];
                if (qty <= 0) continue;
                if (good < 0 || good >= static_cast<int32_t>(borrowed->good_count)) {
                    error = "country_economy_asset_good_invalid";
                    return false;
                }
                int64_t req_for_good = qty;
                for (uint32_t j = i + 1; j < request.good_count &&
                     j < RUNTIME_ECONOMY_ASSET_GOOD_CAPACITY; ++j) {
                    if (request.good_ids[j] == good && request.good_quantities[j] > 0) {
                        req_for_good = req_for_good >
                            std::numeric_limits<int64_t>::max() - request.good_quantities[j]
                            ? std::numeric_limits<int64_t>::max()
                            : req_for_good + request.good_quantities[j];
                    }
                }
                const size_t good_idx = country * borrowed->good_count +
                    static_cast<size_t>(good);
                if (good_idx >= borrowed->country_goods.size()) {
                    error = "country_economy_asset_good_invalid";
                    return false;
                }
                int64_t in_flight = 0;
                {
                    std::lock_guard<std::mutex> lock(_country_transport_mutex);
                    in_flight = reserved_uncommitted_country_good_locked(
                        _country_economy_asset_requests,
                        _country_economy_asset_terminal_results,
                        _country_economy_asset_committed,
                        slot, request.country_handle, good, 0, true);
                }
                const int64_t available = std::max<int64_t>(
                    0, borrowed->country_goods[good_idx] - in_flight);
                if (available < req_for_good) {
                    error = "country_economy_asset_goods_insufficient";
                    return false;
                }
            }
        }
    }
    if (!country_core_apply_economy_asset_prepare(
            *borrowed, _country_pod_catalog, request, error)) return false;
    if (request.operation == RuntimeEconomyAssetOperation::CASH_FROM_COHORT &&
        borrowed->country_cash[static_cast<size_t>(request.country_slot)] >
            INT64_MAX - request.requested_cash) {
        error = "country_worker_cohort_cash_treasury_overflow";
        return false;
    }
    // Both owners execute on this thread. Publish directly to the existing
    // peer queue; there is no later Country stage to prepare this same day.
    return publish_country_economy_asset_requests({request}, error);
}

bool NativeSimulationHost::finish_worker_country_asset(
        uint64_t request_id, RuntimeEconomyAssetResult &result, std::string &error) {
    error.clear();
    if (!on_worker_thread() ||
        !country_economy_asset_terminal_result(request_id, result)) {
        error = "country_worker_cohort_cash_terminal_missing";
        return false;
    }
    if (result.code != RuntimeEconomyAssetResultCode::COMPLETED) {
        error = result.reason.data();
        if (error.empty()) error = "country_worker_cohort_cash_rejected";
        return false;
    }
    if (!flush_country_economy_asset_commits(error, request_id, true)) return false;
    // A research purchase can be downgraded to a terminal rejection when the
    // Country plan discovers a cash change between prepare and commit. Return
    // that terminal reason to the Economy continuation instead of leaving the
    // caller with the stale COMPLETED copy fetched above.
    RuntimeEconomyAssetResult settled;
    if (country_economy_asset_terminal_result(request_id, settled) &&
        settled.code != RuntimeEconomyAssetResultCode::COMPLETED) {
        result = settled;
        error = result.reason.data();
        if (error.empty()) error = "country_worker_economy_asset_rejected";
        acknowledge_country_economy_asset_consumed(request_id);
        return false;
    }
    if (!publish_country_worker_snapshot(RUNTIME_DIRTY_COUNTRY_STATE, error))
        return false;
    acknowledge_country_economy_asset_consumed(request_id);
    return true;
}

} // namespace pk
