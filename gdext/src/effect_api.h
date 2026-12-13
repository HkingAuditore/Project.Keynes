#pragma once
#include <cstdint>

namespace pk {
class EffectRuntime;
class EffectInstanceForwarder;

// Owner-side observation at a committed read barrier. An accepted upsert or
// a historical fire is not evidence of an applied, reversible modifier.
namespace effect_api {
bool applied(const EffectRuntime *legacy, const EffectInstanceForwarder *route,
             int64_t instance_id, uint32_t generation) noexcept;
}
} // namespace pk
