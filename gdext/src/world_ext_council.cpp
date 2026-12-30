#include "world_ext.h"
#include "native_simulation_host.h"
#include "advisory_council.h"

namespace pk {
godot::Dictionary DCWorldExt::get_council_snapshot() const {
    return _runtime_host ? _runtime_host->council_snapshot() : godot::Dictionary();
}
godot::Dictionary DCWorldExt::capture_council_state() const {
    return _runtime_host ? _runtime_host->capture_council() : godot::Dictionary();
}
bool DCWorldExt::restore_council_state(const godot::Dictionary &state) {
    return _runtime_host && _runtime_host->restore_council(state);
}
bool DCWorldExt::keep_council_record(int64_t id) {
    return _runtime_host && _runtime_host->keep_council_record(id);
}
godot::Dictionary DCWorldExt::council_self_test() const { return run_council_tests(); }
} // namespace pk
