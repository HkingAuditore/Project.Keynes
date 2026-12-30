// Standalone C++17 regression, no engine or project data required.
#include "../src/bake_border_connectivity.h"
#include <cassert>

int main() {
    using namespace pk::border_bake;
    // The low-resolution saddle at world (31, 23.25) connects only one
    // diagonal. The two off-diagonal points belong to separate branches.
    const Grid saddle{2,2,0,28,21,2,1.5,10,6.4};
    const uint8_t samples[] = {118,152, 129,134, 127,132, 101,119};
    assert(diagonal(saddle,samples,0,3));
    assert(!diagonal(saddle,samples,1,2));
    constexpr int w = 40, h = 20;
    const Grid g{w,h,0,0,-10,1,1,22,14.08};
    std::vector<uint8_t> rg(w*h*2,128);
    std::vector<int32_t> scratch(w*h);
    auto repair = [](const Grid &grid, uint8_t *bytes, int32_t *indices) {
        const int mid = grid.height / 2;
        scan_rows(grid, bytes, indices, mid, grid.height);
        scan_rows(grid, bytes, indices, 0, mid);
        return repair_runs(grid, bytes, indices);
    };
    // Detached 3x3 patch of the western hex inside the eastern one.
    // Keep a one-pixel-wide connected peninsula further north.
    for (int y=9; y<12; ++y)
        for (int x=23; x<26; ++x) rg[2*(y*w+x)] = 48;
    for (int x=18; x<26; ++x) rg[2*(5*w+x)] = 48;
    const auto original = rg;
    auto result = repair(g,rg.data(),scratch.data());
    assert(result.repaired == 9 && result.remaining == 0);
    for (int i=0; i<w*h; ++i) {
        const int x = i%w, y = i/w;
        if (x>=23 && x<26 && y>=9 && y<12) {
            assert(g.owner(rg.data(),i).q == 1);
        } else {
            assert(rg[i*2] == original[i*2] && rg[i*2+1] == original[i*2+1]);
        }
    }
    const auto fixed = rg;
    result = repair(g,rg.data(),scratch.data());
    assert(result.repaired == 0 && result.remaining == 0 && fixed == rg);
    // Opposite ends of one longitude interval are a single connected cell.
    const Grid wrapped{w,h,2,0,-10,std::sqrt(3.0)*44/w,1,22,14.08};
    std::fill(rg.begin(),rg.end(),128);
    result = repair(wrapped,rg.data(),scratch.data());
    assert(result.repaired == 0 && result.remaining == 0);
}
