#pragma once
#include <godot_cpp/variant/dictionary.hpp>
#include <cstdint>

namespace pk {
struct RuntimeMilitaryFrame;
struct MilitaryCommand;
class NativeMilitaryRuntime;
godot::Dictionary council_military_order(const NativeMilitaryRuntime &, const MilitaryCommand &);
// Own unit positions, aggregate supplies and confirmed wars only. No enemy roster.
godot::Dictionary council_military_facts(const RuntimeMilitaryFrame &, uint64_t, int64_t);
}
