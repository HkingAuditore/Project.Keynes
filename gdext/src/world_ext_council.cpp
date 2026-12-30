#include "world_ext.h"
#include "native_simulation_host.h"
#include "advisory_council.h"

namespace pk {
godot::Dictionary DCWorldExt::get_council_snapshot() const {
    return _runtime_host ? _runtime_host->council_snapshot() : godot::Dictionary();
}
godot::Dictionary DCWorldExt::council_self_test() const { return run_council_tests(); }
} // namespace pk
