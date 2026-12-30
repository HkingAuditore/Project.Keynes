#pragma once

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/variant.hpp>
#include <cstdint>

namespace pk {

// Stateless daily advisor projection owned by the executor.
// Produces at most 3 prioritized actionable hints plus lightweight panel-access
// and in-place recommendation signals from the committed day's facts.
class AdvisoryCouncil {
    godot::Dictionary publication;
public:
    static godot::Dictionary evaluate(int64_t owner, int64_t date, int64_t year_days,
                                      const godot::Dictionary &facts);
    void commit(int64_t owner, int64_t date, int64_t year_days,
                const godot::Dictionary &facts);
    godot::Dictionary snapshot() const { return publication.duplicate(true); }
    godot::Dictionary published_frame() const { return publication; }
};

godot::Dictionary run_council_tests();

} // namespace pk
