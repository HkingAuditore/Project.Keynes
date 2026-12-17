#pragma once
#include <cstdint>
#include <string>

namespace pk {
class MetricMask;
class EffectRuntime;
class EffectInstanceForwarder;

// Owner-side observation at a committed read barrier. An accepted upsert or
// a historical fire is not evidence of an applied, reversible modifier.
namespace effect_api {
uint64_t era_reward_hash(const EffectRuntime *runtime) noexcept;
// Catalog-only query. A dormant subscription need not have a live instance.
bool independent_family_event(const EffectRuntime *runtime, const std::string &key,
                              MetricMask *mask = nullptr);
bool applied(const EffectRuntime *legacy, const EffectInstanceForwarder *route,
             int64_t instance_id, uint32_t generation) noexcept;
}
} // namespace pk
