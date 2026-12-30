#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <unordered_map>
#include <vector>

namespace pk::border_bake {

struct Cube {
    int q, r;
    bool operator==(Cube b) const { return q == b.q && r == b.r; }
};

inline Cube cube_at(double x, double y, double size) {
    const double q = (std::sqrt(3.0) * x - y) / (3.0 * size);
    const double r = (2.0 * y) / (3.0 * size);
    const double s = -q - r;
    double a = std::round(q), b = std::round(r), c = std::round(s);
    const double da = std::abs(a-q), db = std::abs(b-r), dc = std::abs(c-s);
    if (da > db && da > dc) a = -b-c;
    else if (db > dc) b = -a-c;
    return {int(a), int(b)};
}

struct Grid {
    int width, height, wrap_columns;
    double x0, y0, dx, dy, size, amplitude;
    double x(int i) const { return x0 + (i % width + 0.5) * dx; }
    double y(int i) const { return y0 + (i / width + 0.5) * dy; }
    double decode(uint8_t v) const { return (2.0 * v / 255.0 - 1.0) * amplitude; }
    Cube owner(const uint8_t *rg, int i) const {
        Cube c = cube_at(x(i) + decode(rg[2*i]), y(i) + decode(rg[2*i+1]), size);
        if (wrap_columns) c.q = (c.q % wrap_columns + wrap_columns) % wrap_columns;
        return c;
    }
};

// Ambiguous marching-squares case: diagonally opposite samples can be
// connected through the bilinear saddle. For two hexes the separator is
// linear in warped coordinates, so the asymptotic decider is exact.
inline bool diagonal(const Grid &g, const uint8_t *rg, int a, int b) {
    const int c = b-g.width, d = a+g.width;
    const Cube u = g.owner(rg,a), v = g.owner(rg,c);
    if (u == v || !(g.owner(rg,d) == v) || !(g.owner(rg,b) == u)) return false;
    const double period = g.wrap_columns * std::sqrt(3.0) * g.size;
    auto gap = [&](int i) {
        const double x = g.x(i) + g.decode(rg[2*i]);
        const double y = g.y(i) + g.decode(rg[2*i+1]);
        auto dist = [&](Cube cell) {
            double dx = x - std::sqrt(3.0)*g.size*(cell.q+0.5*cell.r);
            if (g.wrap_columns) dx = std::remainder(dx,period);
            const double dy = y - 1.5*g.size*cell.r;
            return dx*dx + dy*dy;
        };
        return dist(v)-dist(u);
    };
    return gap(a)*gap(b) > gap(c)*gap(d);
}

struct Run {
    Cube cell;
    int begin, end, parent, area;
    bool clipped, keep = false;
};

inline int root(std::vector<Run> &runs, int i) {
    while (runs[i].parent != i) {
        runs[i].parent = runs[runs[i].parent].parent;
        i = runs[i].parent;
    }
    return i;
}

inline void join(std::vector<Run> &runs, int a, int b) {
    if (!(runs[a].cell == runs[b].cell)) return;
    a = root(runs, a);
    b = root(runs, b);
    if (a == b) return;
    if (runs[a].area < runs[b].area) std::swap(a,b);
    runs[b].parent = a;
    runs[a].area += runs[b].area;
    runs[a].clipped |= runs[b].clipped;
}

// Pull only the detached texel toward a connected neighbour's hex. Test the
// actual quantized RG8 result before accepting it, including the cylinder seam.
inline bool attach(const Grid &g, uint8_t *rg, int i, Cube target) {
    const double x = g.x(i), y = g.y(i);
    double tx = std::sqrt(3.0) * g.size * (target.q + target.r * 0.5) - x;
    if (g.wrap_columns) tx = std::remainder(tx, std::sqrt(3.0)*g.size*g.wrap_columns);
    const double ty = 1.5 * g.size * target.r - y;
    const double ux = g.decode(rg[2*i]), uy = g.decode(rg[2*i+1]);
    const double ax = std::abs(tx-ux), ay = std::abs(ty-uy);
    const double distance = std::max(ax, 0.5*ax + std::sqrt(0.75)*ay);
    const double inset = std::min(0.16*g.size, 0.55*std::min(g.dx,g.dy));
    const double fraction = std::clamp(1.0 - (std::sqrt(0.75)*g.size-inset) /
            std::max(distance, 1e-12), 0.0, 1.0);
    auto pack = [&](double v) {
        return uint8_t(std::round(127.5 * (1.0 + std::clamp(v/g.amplitude, -1.0, 1.0))));
    };
    for (double t : {fraction, 1.0}) {
        const uint8_t a = pack(ux + t*(tx-ux)), b = pack(uy + t*(ty-uy));
        Cube c = cube_at(x+g.decode(a), y+g.decode(b), g.size);
        if (g.wrap_columns) c.q = (c.q % g.wrap_columns + g.wrap_columns) % g.wrap_columns;
        if (c == target) {
            rg[2*i] = a;
            rg[2*i+1] = b;
            return true;
        }
    }
    return false;
}

struct Result { int repaired = 0, remaining = 0; };

// 主格缓存暂存每段的右开端点，每行独立。合并时只需解码段首的归属。
inline void scan_rows(const Grid &g, const uint8_t *rg, int32_t *scratch, int begin, int end) {
    for (int y = begin; y < end; ++y) {
        int start = y * g.width;
        const int stop = start + g.width;
        Cube cell = g.owner(rg, start);
        for (int i = start + 1; i < stop; ++i) {
            const Cube next = g.owner(rg, i);
            if (cell == next) continue;
            scratch[start] = i;
            start = i;
            cell = next;
        }
        scratch[start] = stop;
    }
}

// 工作区包含分块外沿。接触工作区边界的分量可能在区外相连。
inline Result repair_runs(const Grid &g, uint8_t *rg, int32_t *scratch) {
    const int w = g.width, h = g.height;
    std::vector<Run> runs;
    runs.reserve(w*h/8);
    int prev = 0;
    for (int y = 0; y < h; ++y) {
        const int first = int(runs.size());
        int p = prev;
        const int stop = (y+1)*w;
        for (int i = y*w; i < stop;) {
            const Cube cell = g.owner(rg,i);
            const int end = scratch[i];
            const int id = int(runs.size());
            const bool clipped = !y || y == h-1 || (!g.wrap_columns && (i == y*w || end == stop));
            runs.push_back({cell,i,end,id,end-i,clipped});
            while (p < first && runs[p].end < i-w) ++p;
            for (int j=p; j < first && runs[j].begin <= end-w; ++j) {
                if (!(runs[j].cell == cell)) continue;
                if (runs[j].end == i-w && !diagonal(g,rg,i-w-1,i)) continue;
                if (runs[j].begin == end-w && !diagonal(g,rg,end-w,end-1)) continue;
                join(runs,id,j);
            }
            i = end;
        }
        if (g.wrap_columns) {
            const int last = int(runs.size())-1;
            join(runs,first,last);
            if (y && runs[first].cell == runs[first-1].cell && diagonal(g,rg,y*w-1,y*w))
                join(runs,first,first-1);
            if (y && runs[last].cell == runs[prev].cell && diagonal(g,rg,(y-1)*w,stop-1))
                join(runs,last,prev);
        }
        prev = first;
    }
    // Use unwrapped axial coordinates for halo crops. Two periodic copies in
    // one tile must not compete for the same main component.
    std::unordered_map<uint64_t,int> best;
    auto key = [](Cube c) { return uint64_t(uint32_t(c.q)) << 32 | uint32_t(c.r); };
    for (int i=0; i<int(runs.size()); ++i) {
        // Path halving can leave i pointing at an intermediate node.
        runs[i].parent = root(runs,i);
        if (runs[i].parent != i) continue;
        auto entry = best.emplace(key(runs[i].cell),i);
        int &k = entry.first->second;
        if (runs[i].area > runs[k].area) k = i;
    }
    for (const auto &entry : best) runs[entry.second].keep = true;
    std::vector<int> pending;
    for (const Run &r : runs) {
        const int k = r.parent;
        if (runs[k].clipped || runs[k].keep) {
            std::fill(scratch+r.begin,scratch+r.end,k);
        } else {
            for (int i=r.begin; i<r.end; ++i) {
                scratch[i] = -1;
                pending.push_back(i);
            }
        }
    }
    Result result;
    // Simultaneous four-neighbour fronts avoid dependence on scan direction.
    std::vector<int> added;
    while (!pending.empty()) {
        added.clear();
        size_t left = 0;
        for (int i : pending) {
            const int x = i%w;
            const int neighbours[] = {i-w, i+w, x ? i-1 : i+w-1, x==w-1 ? i-w+1 : i+1};
            for (int n : neighbours) {
                const int k = scratch[n];
                if (k >= 0 && attach(g,rg,i,runs[k].cell)) {
                    scratch[i] = -2-k;
                    added.push_back(i);
                    break;
                }
            }
            if (scratch[i] == -1) pending[left++] = i;
        }
        if (added.empty()) break;
        result.repaired += int(added.size());
        for (int i : added) scratch[i] = -2-scratch[i];
        pending.resize(left);
    }
    result.remaining = int(pending.size());
    return result;
}

} // namespace pk::border_bake
