#include "military_core.h"
#include <algorithm>

namespace pk {
void rebuild_front_topology(std::vector<MilitaryFront> &lines, const MilitaryTerrainInput &terrain) {
    // Six neighbours per cell. Touch only participating cells after the first
    // allocation. Clear every used entry before reusing the worker for another world.
    struct Row { int32_t degree = 0, index = -1; };
    static thread_local std::vector<Row> cells;
    if (lines.empty()) return;
    if (cells.size() < size_t(terrain.cell_count)) cells.resize(terrain.cell_count);
    for (auto &line : lines) {
        auto &top = line.topology;
        top.contacts.resize(line.edges.size());
        for (int s : {0,1}) {
            auto &banks = top.banks[s];
            banks.clear();
            const auto cell = [&](uint32_t k) { return s ? terrain.neighbors[k] : int32_t(k / 6); };
            for (auto key : line.edges) {
                const auto c = cell(key);
                auto &r = cells[c];
                if (r.index < 0) {
                    r.index = int32_t(banks.size());
                    banks.push_back({c,r.degree,0,0});
                }
                ++banks[r.index].count;
                ++r.degree;
            }
            // Keep the same casualty tie order as the old sorted bank walk.
            std::sort(banks.begin(),banks.end(),[](const auto &a,const auto &b){ return a.cell < b.cell; });
            for (size_t i = 0; i < banks.size(); ++i) cells[banks[i].cell].index = int32_t(i);
            for (size_t i = 0; i < line.edges.size(); ++i)
                top.contacts[i].bank[s] = cells[cell(line.edges[i])].index;
            for (const auto &b : banks) cells[b.cell].index = -1;
        }
    }
    for (auto &line : lines) for (auto &banks : line.topology.banks)
        for (auto &b : banks) b.degree = cells[b.cell].degree;
    for (const auto &line : lines) for (const auto &banks : line.topology.banks)
        for (const auto &b : banks) cells[b.cell].degree = 0;
}
} // namespace pk
