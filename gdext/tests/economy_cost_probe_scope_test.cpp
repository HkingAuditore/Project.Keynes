// Standalone: link runtime_switch_registry.cpp and set PK_ECONOMY_COST_CSV
// to a scratch file, PK_ECONOMY_COST_CSV_FULL=1. No wall-time threshold:
// the measured interval must be contained in the enclosing interval.
#include "economy_cost_probe.h"
#include <fstream>
#include <sstream>

int main() {
    using Clock = std::chrono::steady_clock;
    const auto *path = pk::runtime_switch_value(pk::RuntimeSwitch::PK_ECONOMY_COST_CSV);
    if (!path || !*path) return 2;
    const std::string filename(path);
    const auto start = Clock::now();
    { pk::EconomyCostProbe sample("save.bundle", 34, 23); }
    const double outer = std::chrono::duration<double, std::milli>(Clock::now() - start).count();
    std::fflush(nullptr);
    std::ifstream file(filename);
    std::string header, row;
    if (!std::getline(file, header) || !std::getline(file, row) || header != "day,phase,work,ms") return 3;
    const std::string prefix = "34,save.bundle,23,";
    if (row.compare(0, prefix.size(), prefix) != 0) return 4;
    double measured = -1;
    std::istringstream value(row.substr(prefix.size()));
    if (!(value >> measured)) return 5;
    std::printf("inner=%.6f ms outer=%.6f ms\n", measured, outer);
    return measured >= 0 && measured <= outer + 0.0000005 ? 0 : 1; // CSV rounds to six decimals.
}
