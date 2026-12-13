// military_core_path.cpp - terrain step cost, A*, bounded Dijkstra, movement,
// ZOC and the intrusive cell -> army index (owner: A1).
//
// Hex convention: cells are row-major offset ids on an "odd-r" layout with the
// map wrapping east-west (Project/.../scripts/geography/hex_utils.gd). The six
// neighbours arrive in HexUtils.CUBE_DIRECTIONS order (0=E,1=NE,2=NW,3=W,4=SW,
// 5=SE) and already carry the wrap, so every graph walk here is wrap-aware.
// This file keeps its own per-cell scratch in function-local static arrays
// (keyed by the current cell count) so it never needs header fields.
//
// Naval transport (army-personnel contract 2 §2.1, design §7.4 "v1 简化"):
// water is impassable until the country's unlock bits carry the water tier a
// cell belongs to. The tier comes from the landform (lake / shallow / far /
// deep, see water_tier.h), never from the length of a crossing: an army may
// enter a water cell whose tier is at or below the best tier the country has
// unlocked, and a higher tier also covers the lower ones. A sea step costs 1.5x
// a land step, an army standing on water is forced to EMBARKED (and gets its
// previous stance back on landing), and it takes kSeaAttritionBp of daily
// attrition at sea instead of the land environment loss.

#include "military_core.h"
#include "military_core_internal.h"
#include "terrain_movement_cost.h"
#include "water_tier.h"

#include <algorithm>
#include <cstdlib>
#include <vector>

namespace pk {

namespace {

using namespace mil;

constexpr int32_t kOne = MILITARY_Q16;
constexpr int32_t kMaxPathNodes = 4096;
constexpr int32_t kDijExpansionsDefault = 512;
constexpr int32_t kSupplyPathMaxExpansions = 64;
// Realistic long-cycle military pace: 10 terrain cost points (1 plain hex)
// costs 3.0 Q16 move points (~3 days for infantry speed 1.0, ~1.5 days for
// cavalry speed 2.0, ~6.6 days on hills/forests, ~13.5+ days on mountains).
constexpr int32_t kMilitaryPaceNumer = 3;

// ---- naval transport (contract §2.1)
constexpr int32_t kSeaCostNumer = 3;          // sea step = 1.5x the land step
constexpr int32_t kSeaCostDenom = 2;
constexpr int32_t kSeaAttritionBp = 20;       // 0.2% per day while at sea
constexpr int64_t kBp100PerBp = 100;          // bp100 unit = 1e-6 (100 == 0.01%)
constexpr int64_t kBp100Scale = 1000000;
constexpr uint64_t kSeaAttritionKey = 0x53454141ull;   // 'SEAA'

int32_t abs_i32(int32_t v) {
    return v < 0 ? -v : v;
}

struct HeapEntry {
    int32_t priority;
    int32_t node;
};

inline bool heap_less(const HeapEntry &a, const HeapEntry &b) {
    if (a.priority != b.priority) return a.priority < b.priority;
    return a.node < b.node;
}

void heap_push(std::vector<HeapEntry> &heap, HeapEntry e) {
    heap.push_back(e);
    size_t i = heap.size() - 1;
    while (i > 0) {
        const size_t parent = (i - 1) / 4;
        if (!heap_less(heap[i], heap[parent])) break;
        std::swap(heap[i], heap[parent]);
        i = parent;
    }
}

HeapEntry heap_pop(std::vector<HeapEntry> &heap) {
    HeapEntry top = heap.front();
    heap.front() = heap.back();
    heap.pop_back();
    size_t i = 0;
    const size_t n = heap.size();
    for (;;) {
        const size_t first = i * 4 + 1;
        if (first >= n) break;
        size_t best = first;
        for (size_t k = first + 1; k < first + 4 && k < n; ++k) {
            if (heap_less(heap[k], heap[best])) best = k;
        }
        if (!heap_less(heap[best], heap[i])) break;
        std::swap(heap[i], heap[best]);
        i = best;
    }
    return top;
}

// Per-state scratch shared by every call in this TU (single-threaded stage).
// A state is `cell * run_states + run`, where `run` counts the consecutive
// water cells entered so far (always 0 when the ocean technology collapses the
// dimension or when no transport is unlocked).
struct PathScratch {
    std::vector<int32_t> dist;
    std::vector<int32_t> parent;
    std::vector<uint32_t> stamp;
    std::vector<uint8_t> closed;
    std::vector<HeapEntry> heap;
    std::vector<int32_t> queue;      // BFS order (preview_path)
    uint32_t gen = 1;

    void ensure(size_t states) {
        if (dist.size() < states) {
            dist.resize(states, 0);
            parent.assign(states, -1);
            stamp.assign(states, 0);
            closed.assign(states, 0);
        }
        // Shrink only when the map really got smaller: searches alternate
        // between one state per cell (no transport / ocean) and the coastal
        // run dimension, and reallocating every call would cost more than the
        // high-water mark.
        if (dist.size() > states && states * 8 < dist.size()) {
            dist.resize(states);
            parent.resize(states);
            stamp.resize(states);
            closed.resize(states);
        }
        if (++gen == 0) {
            std::fill(stamp.begin(), stamp.end(), 0u);
            gen = 1;
        }
        heap.clear();
        queue.clear();
    }
};

PathScratch &scratch() {
    static thread_local PathScratch s;
    return s;
}

// ------------------------------------------------------------ naval gate

// A command-path search is planned against an empty digest (no committed view);
// it falls back to the last committed day so an unlocked country does not lose
// its naval transport while planning.
inline bool has_unlock_view(const MilitaryWorldDigest &d) {
    return d.unlock_words > 0 && !d.country_unlock_bits.empty();
}

// Unlike `unlocked()`, a negative (unconfigured) slot is never granted: for a
// water gate "-1 = always" would silently make every sea passable.
inline bool sea_bit_set(const MilitaryWorldDigest &d, int32_t slot, int32_t bit) {
    if (bit < 0) return false;
    if (slot < 0 || slot >= d.country_capacity) return false;
    if (d.unlock_words <= 0) return false;
    if (bit >= d.unlock_words * 64) return false;
    const size_t idx = (size_t)slot * (size_t)d.unlock_words + (size_t)(bit >> 6);
    if (idx >= d.country_unlock_bits.size()) return false;
    return ((d.country_unlock_bits[idx] >> (uint32_t)(bit & 63)) & 1ull) != 0;
}

// 0 = no water transport, 1 = lake, 2 = shallow sea, 3 = far sea, 4 = deep sea.
// Tiers nest: a country that can enter the far sea can also enter lakes.
inline int32_t water_crossing_level(const MilitaryCatalog &catalog,
                                    const MilitaryWorldDigest &digest, int32_t country_slot) {
    if (country_slot < 0) return 0;
    if (sea_bit_set(digest, country_slot, catalog.water_deep_bit)) return 4;
    if (sea_bit_set(digest, country_slot, catalog.water_far_bit)) return 3;
    if (sea_bit_set(digest, country_slot, catalog.water_shallow_bit)) return 2;
    if (sea_bit_set(digest, country_slot, catalog.water_lake_bit)) return 1;
    return 0;
}

inline bool cell_is_water(const MilitaryTerrainInput &terrain, int32_t cell) {
    return cell >= 0 && (size_t)cell < terrain.is_water.size() &&
           terrain.is_water[(size_t)cell] != 0;
}

// Which kind of water this cell is. Landforms other than the four water ids
// answer NONE, so a malformed fixture can never make a PLAIN cell crossable.
inline uint8_t cell_water_tier(const MilitaryTerrainInput &terrain, int32_t cell) {
    if (!cell_is_water(terrain, cell)) return WATER_TIER_NONE;
    const size_t index = (size_t)cell;
    const uint8_t landform = index < terrain.landform.size()
        ? terrain.landform[index] : (uint8_t)0xFF;
    return water_tier_from_landform(landform);
}

// The single water gate: tier of the cell <= best tier the country unlocked.
inline bool water_passable(const MilitaryCatalog &catalog, const MilitaryWorldDigest &digest,
                           int32_t country_slot, const MilitaryTerrainInput &terrain,
                           int32_t cell) {
    const uint8_t tier = cell_water_tier(terrain, cell);
    if (tier == WATER_TIER_NONE) return false;
    return (int32_t)tier <= water_crossing_level(catalog, digest, country_slot);
}

// Estimate marching days along `cells` starting from `start_cell` using actual
// terrain step costs and the army's daily move budget.
constexpr int64_t kMovePointCap = int64_t(kOne) * 32;

int64_t daily_move_budget(const MilitaryArmyStore &a, size_t s, const MilitaryWorldDigest &view) {
    const auto speed = stat_q16(view, a.owner_slot[s], MSTAT_SPEED);
    int64_t budget = mul_div(a.cached_speed_q16[s], speed, kOne);
    if (a.supply_ratio_q16[s] < kOne / 2) budget = mul_div(budget, 4, 5);
    if (a.organization_q16[s] < kOne * 3 / 10) budget = mul_div(budget, 7, 10);
    return budget;
}

// Forecast under the published conditions; never compound penalties on
// already accrued movement. A new movement phase is required even with credit.
int32_t preview_route_days(const MilitaryCore &core, int32_t start_cell,
                           const std::vector<int32_t> &cells, int32_t owner,
                           int64_t speed, int64_t credit, const MilitaryWorldDigest &view) {
    if (cells.empty()) return 0;
    if (speed <= 0) return -1;
    int64_t days = 1, points = std::min(kMovePointCap, credit + speed);
    int32_t prev = start_cell;
    for (const int32_t cell : cells) {
        const int32_t step = core.step_cost_q16(prev, cell, owner, view);
        if (step < 0 || step > kMovePointCap) return -1;
        if (points < step) {
            const auto more = (step - points + speed - 1) / speed;
            days += more;
            points = std::min(kMovePointCap, points + more * speed);
        }
        points -= step;
        prev = cell;
    }
    return int32_t(std::min<int64_t>(days, INT32_MAX));
}

// Stance an army had before it was forced to EMBARKED. Derived only: it mirrors
// a documented invariant of the stance store, is never saved or hashed, and a
// restore in the middle of a crossing simply lands on HOLD. Guarded by the army
// generation so a recycled slot never inherits the previous formation's row.
struct SeaStanceCache {
    std::vector<uint32_t> generation;
    std::vector<int32_t> stance;

    void ensure(size_t n) {
        if (generation.size() < n) {
            generation.resize(n, 0);
            stance.resize(n, -1);
        }
    }
};

SeaStanceCache &sea_stance_cache() {
    static thread_local SeaStanceCache cache;
    return cache;
}

} // namespace

// ============================================================== coordinates

int32_t MilitaryCore::cell_distance(int32_t a, int32_t b) const {
    if (a < 0 || b < 0 || a >= _terrain.cell_count || b >= _terrain.cell_count) return 0x0FFFFFFF;
    if (a == b) return 0;
    if (_terrain.width <= 0 || _terrain.height <= 0) return 0x0FFFFFFF;
    const int32_t w = _terrain.width;
    const int32_t ac = a % w, ar = a / w;
    const int32_t bc = b % w, br = b / w;
    const int32_t aq = ac - (ar - (ar & 1)) / 2;   // odd-r -> cube q
    const int32_t bq = bc - (br - (br & 1)) / 2;
    const int32_t dq = bq - aq;
    const int32_t dr = br - ar;
    const int32_t adq = abs_i32(dq);
    const int32_t adx = abs_i32(dq + dr);
    int32_t dx = adq < adx ? adq : adx;
    if (w > 0 && dx > w / 2) dx = w - dx;
    const int32_t dy = abs_i32(dr);
    const int32_t rest = dx - dy;
    return dy + (rest > 0 ? rest : 0);
}

// ============================================================== passability

bool MilitaryCore::passable_for(int32_t cell, int32_t country_slot, const MilitaryWorldDigest &digest) const {
    if (cell < 0 || cell >= _terrain.cell_count) return false;
    if (_terrain.is_water[(size_t)cell]) {
        // Design 7.4 / contract §2.1: water only opens for the tiers the
        // country unlocked today. The landing itself is not required to be
        // land — a crossing may end mid-sea and continue next day — so the gate
        // is purely "what kind of water is this cell".
        const MilitaryWorldDigest &view = has_unlock_view(digest) ? digest : _last_digest;
        return water_passable(_catalog, view, country_slot, _terrain, cell);
    }
    const uint8_t lf = _terrain.landform[(size_t)cell];
    const uint8_t passable = (size_t)lf < _catalog.landform_passable.size()
                                 ? _catalog.landform_passable[(size_t)lf]
                                 : (uint8_t)((lf == 7 || lf == 8 || lf == 12 || lf <= 3) ? 0 : 1);
    if (!passable) return false;
    if ((size_t)cell < _terrain.cover.size()) {
        const uint8_t cv = _terrain.cover[(size_t)cell];
        // CoverType.CV: GLACIER (2) and FLOODING (5) are impassable on land.
        if (cv == 2 || cv == 5) return false;
    }
    if (country_slot < 0) return true;
    const int32_t owner = (size_t)cell < digest.cell_owner_slot.size() ? digest.cell_owner_slot[(size_t)cell] : -1;
    const int32_t ctrl = controller_of(cell);
    const int32_t effective = ctrl >= 0 ? ctrl : owner;
    if (effective < 0) return true;              // unowned land is walkable
    if (effective == country_slot) return true;
    return at_war(country_slot, effective);      // enemy land only while at war
}

// Player auto-exploration never crosses a foreign controller, even while at
// war. Water keeps the ordinary naval gate; the source-cell exception is
// implicit because a search never re-checks its start cell.
bool MilitaryCore::exploration_passable_for(int32_t cell, int32_t country_slot,
                                            const MilitaryWorldDigest &digest) const {
    if (cell < 0 || cell >= _terrain.cell_count) return false;
    if (_terrain.is_water[(size_t)cell]) return passable_for(cell, country_slot, digest);
    const uint8_t lf = _terrain.landform[(size_t)cell];
    const uint8_t passable = (size_t)lf < _catalog.landform_passable.size()
                                 ? _catalog.landform_passable[(size_t)lf]
                                 : (uint8_t)((lf == 7 || lf == 8 || lf == 12 || lf <= 3) ? 0 : 1);
    if (!passable) return false;
    if ((size_t)cell < _terrain.cover.size()) {
        const uint8_t cv = _terrain.cover[(size_t)cell];
        if (cv == 2 || cv == 5) return false;
    }
    if (country_slot < 0) return true;
    const int32_t owner = (size_t)cell < digest.cell_owner_slot.size()
                              ? digest.cell_owner_slot[(size_t)cell]
                              : -1;
    const int32_t ctrl = controller_of(cell);
    const int32_t effective = ctrl >= 0 ? ctrl : owner;
    return effective < 0 || effective == country_slot;
}

int32_t MilitaryCore::step_cost_q16(int32_t from, int32_t to, int32_t country_slot,
                                    const MilitaryWorldDigest &digest) const {
    if (from < 0 || to < 0 || from >= _terrain.cell_count || to >= _terrain.cell_count) return -1;
    if (!passable_for(to, country_slot, digest)) return -1;
    const bool to_water = _terrain.is_water[(size_t)to] != 0;
    const uint8_t lf = _terrain.landform[(size_t)to];
    const uint8_t veg = _terrain.vegetation[(size_t)to];
    const uint8_t cv = _terrain.cover[(size_t)to];
    int32_t cost = 0;
    cost += lf < _catalog.landform_flat.size() ? _catalog.landform_flat[(size_t)lf] : kTerrainCostScale;
    cost += lf < _catalog.landform_rough.size() ? _catalog.landform_rough[(size_t)lf] : 0;
    cost += veg < _catalog.vegetation_rough.size() ? _catalog.vegetation_rough[(size_t)veg] : 0;
    cost += cv < _catalog.cover_flat.size() ? _catalog.cover_flat[(size_t)cv] : 0;
    // River crossing into a dry cell from a dry land cell.
    if (_terrain.has_river[(size_t)to] && !_terrain.has_river[(size_t)from] &&
        !_terrain.is_water[(size_t)from] && !_terrain.is_water[(size_t)to]) {
        cost += kTerrainRiverCrossingCost;
    }
    if (cost < kTerrainCostScale) cost = kTerrainCostScale;
    int32_t out = (int32_t)std::min<int64_t>(
        mul_div((int64_t)cost * kOne, kMilitaryPaceNumer, kTerrainCostScale), 0x07FFFFFF);
    if (to_water) {
        // Sea steps cost 1.5x a plain land step, divided by the naval-transport stat
        // ("海运运力", registered 0..8 with 1.0 neutral): more capacity buys a
        // cheaper crossing, never a free one and never cheaper than plain land.
        int64_t sea = mul_div(out, kSeaCostNumer, kSeaCostDenom);
        if (country_slot >= 0) {
            int32_t transport = stat_q16(digest, country_slot, MSTAT_NAVAL_TRANSPORT);
            if (transport < MILITARY_Q16 / 8) transport = MILITARY_Q16 / 8;
            if (transport > MILITARY_Q16 * 8) transport = MILITARY_Q16 * 8;
            sea = mul_div(sea, MILITARY_Q16, transport);
            if (sea < out) sea = out;
        }
        return (int32_t)std::min<int64_t>(sea, 0x07FFFFFF);
    }
    // Own territory movement divided by the logistics-move stat (roads/rail).
    if (country_slot >= 0) {
        const int32_t owner = (size_t)to < digest.cell_owner_slot.size() ? digest.cell_owner_slot[(size_t)to] : -1;
        const int32_t ctrl = controller_of(to);
        const int32_t effective = ctrl >= 0 ? ctrl : owner;
        if (effective == country_slot) {
            const int64_t stat = stat_q16(digest, country_slot, MSTAT_LOGISTICS_MOVE);
            out = (int32_t)std::max<int64_t>(kOne, mul_div(out, MILITARY_Q16, stat));
        }
    }
    return out;
}

int32_t MilitaryCore::supply_route_cost_q16(int32_t from, int32_t to, int32_t country_slot,
                                            const MilitaryWorldDigest &digest) const {
    if (from < 0 || to < 0 || from >= _terrain.cell_count || to >= _terrain.cell_count) {
        return kOne * kMilitaryPaceNumer;
    }
    if (from == to) return kOne;
    // Per-holder bounded reverse Dijkstra cache: procurement and maintenance
    // query many markets for the same destination cell in a row, so one small
    // 64-node search from `to` answers every market in the supply ring in O(1).
    struct SupplyRouteCache {
        const MilitaryCore *owner_core = nullptr;
        int64_t day = -1;
        int32_t dest = -1;
        int32_t country = -2;
        int32_t cell_count = 0;
        std::vector<int32_t> dist;
        std::vector<uint32_t> stamp;
        std::vector<uint8_t> closed;
        std::vector<HeapEntry> heap;
        uint32_t gen = 1;
    };
    static thread_local SupplyRouteCache sc;
    const bool hit = sc.owner_core == this && sc.day == _last_day &&
                     sc.dest == to && sc.country == country_slot &&
                     sc.cell_count == _terrain.cell_count;
    if (!hit) {
        if ((int32_t)sc.dist.size() < _terrain.cell_count) {
            sc.dist.resize((size_t)_terrain.cell_count, 0);
            sc.stamp.assign((size_t)_terrain.cell_count, 0);
            sc.closed.assign((size_t)_terrain.cell_count, 0);
        }
        if (++sc.gen == 0) {
            std::fill(sc.stamp.begin(), sc.stamp.end(), 0u);
            sc.gen = 1;
        }
        sc.heap.clear();
        sc.owner_core = this;
        sc.day = _last_day;
        sc.dest = to;
        sc.country = country_slot;
        sc.cell_count = _terrain.cell_count;
        sc.dist[(size_t)to] = 0;
        sc.stamp[(size_t)to] = sc.gen;
        sc.closed[(size_t)to] = 0;
        heap_push(sc.heap, HeapEntry{0, to});
        int32_t expansions = 0;
        while (!sc.heap.empty() && expansions < kSupplyPathMaxExpansions) {
            const HeapEntry e = heap_pop(sc.heap);
            if (sc.closed[(size_t)e.node]) continue;
            sc.closed[(size_t)e.node] = 1;
            ++expansions;
            const int32_t base = e.node * 6;
            for (int32_t d = 0; d < 6; ++d) {
                const int32_t nb = _terrain.neighbors[(size_t)(base + d)];
                if (nb < 0) continue;
                const int32_t cost = step_cost_q16(nb, e.node, country_slot, digest);
                if (cost < 0) continue;
                if (sc.stamp[(size_t)nb] == sc.gen && sc.closed[(size_t)nb]) continue;
                const int32_t cand = sc.dist[(size_t)e.node] + cost;
                if (sc.stamp[(size_t)nb] == sc.gen && sc.dist[(size_t)nb] <= cand) continue;
                if (sc.stamp[(size_t)nb] != sc.gen) sc.closed[(size_t)nb] = 0;
                sc.stamp[(size_t)nb] = sc.gen;
                sc.dist[(size_t)nb] = cand;
                heap_push(sc.heap, HeapEntry{cand, nb});
            }
        }
    }
    if (sc.stamp[(size_t)from] == sc.gen) return std::max(kOne, sc.dist[(size_t)from]);
    const int32_t fallback_dist = std::max(1, cell_distance(from, to));
    return (int32_t)std::min<int64_t>((int64_t)fallback_dist * kMilitaryPaceNumer * 2 * kOne, 0x07FFFFFF);
}

// ============================================================== Dijkstra

void MilitaryCore::bounded_dijkstra(int32_t source, int32_t country_slot, int32_t max_expansions,
                                    const MilitaryWorldDigest &digest) {
    const int32_t n = _terrain.cell_count;
    if (_dij_dist.size() < (size_t)n) {
        _dij_dist.resize((size_t)n, 0);
        _dij_parent.resize((size_t)n, -1);
        _dij_stamp.assign((size_t)n, 0);
    }
    if (++_dij_gen == 0) {
        std::fill(_dij_stamp.begin(), _dij_stamp.end(), 0u);
        _dij_gen = 1;
    }
    static thread_local std::vector<HeapEntry> heap;
    heap.clear();
    if (source < 0 || source >= n) return;
    if (max_expansions <= 0) max_expansions = kDijExpansionsDefault;
    _dij_dist[(size_t)source] = 0;
    _dij_parent[(size_t)source] = -1;
    _dij_stamp[(size_t)source] = _dij_gen;
    heap_push(heap, HeapEntry{0, source});
    int32_t expansions = 0;
    while (!heap.empty() && expansions < max_expansions) {
        const HeapEntry e = heap_pop(heap);
        if (_dij_stamp[(size_t)e.node] != _dij_gen) continue;
        if (e.priority != _dij_dist[(size_t)e.node]) continue;   // stale heap row
        ++expansions;
        const int32_t base = e.node * 6;
        for (int32_t d = 0; d < 6; ++d) {
            const int32_t nb = _terrain.neighbors[(size_t)(base + d)];
            if (nb < 0) continue;
            const int32_t cost = step_cost_q16(e.node, nb, country_slot, digest);
            if (cost < 0) continue;
            const int32_t cand = e.priority + cost;
            if (_dij_stamp[(size_t)nb] == _dij_gen && _dij_dist[(size_t)nb] <= cand) continue;
            _dij_stamp[(size_t)nb] = _dij_gen;
            _dij_dist[(size_t)nb] = cand;
            _dij_parent[(size_t)nb] = e.node;
            heap_push(heap, HeapEntry{cand, nb});
        }
    }
    _report.astar_expansions += expansions;
    _heap.clear();
}

// ============================================================== A*

#include "military_core_path_withdrawal.inc"

bool MilitaryCore::find_path(int32_t army_slot, int32_t target, const MilitaryWorldDigest &digest,
                             std::vector<int32_t> &out, bool transit_only,
                             const std::vector<int32_t> *sorted_goals, int32_t *quote_budget) {
    out.clear();
    if (!army_alive(_armies, army_slot)) return false;
    if (target < 0 || target >= _terrain.cell_count) return false;
    const int32_t owner = _armies.owner_slot[(size_t)army_slot];
    if (owner < 0) return false;
    const int32_t src = _armies.cell[(size_t)army_slot];
    if (src < 0 || src >= _terrain.cell_count) return false;
    // Multi-goal transit uses one bounded search and a stable cell-ID tie
    // break. A blocked near endpoint cannot consume the entire request budget.
    const auto reached = [&](int32_t cell) {
        return sorted_goals ? std::binary_search(sorted_goals->begin(), sorted_goals->end(), cell) : cell == target;
    };
    if (reached(src)) return true;
    // A per-country daily request budget (design 21.3): extra requests are
    // deferred, which the UI shows as "planning".
    const size_t slot_index = (size_t)owner;
    if (quote_budget) {
        if (*quote_budget <= 0) return false;
    } else {
        if (_path_daily_requests.size() <= slot_index) _path_daily_requests.resize(slot_index + 1, 0);
        if (_path_daily_requests[slot_index] >= MILITARY_PATH_REQUESTS_PER_COUNTRY_DAY) return false;
    }
    if (!sorted_goals && !passable_for(target, owner, digest)) return false;
    // A new deployment cancels recall, including its special transit right.
    const auto exit = transit_only && !quote_budget ? withdrawal_partner(*this, army_slot, target, digest) : -1;
    if (quote_budget) --*quote_budget;
    else ++_path_daily_requests[slot_index];

    const int32_t n = _terrain.cell_count;
    // Water tiers are a per-cell property, so the search keeps one state per
    // cell; enterability is decided inside step_cost_q16/passable_for.
    PathScratch &s = scratch();
    s.ensure((size_t)n);
    auto heuristic = [this, target, sorted_goals](int32_t cell) -> int32_t {
        if (sorted_goals) return 0;
        const int32_t dist = cell_distance(cell, target);
        return dist > kMaxPathNodes ? 0x07FFFFF0 : dist * kOne;
    };
    const int32_t src_state = src;
    s.dist[(size_t)src_state] = 0;
    s.parent[(size_t)src_state] = -1;
    s.stamp[(size_t)src_state] = s.gen;
    s.closed[(size_t)src_state] = 0;
    heap_push(s.heap, HeapEntry{heuristic(src), src_state});
    int32_t expansions = 0;
    bool found = false;
    int32_t target_state = -1;
    while (!s.heap.empty() && expansions < kMaxPathNodes) {
        const HeapEntry e = heap_pop(s.heap);
        if (s.closed[(size_t)e.node]) continue;
        s.closed[(size_t)e.node] = 1;
        ++expansions;
        const int32_t cell = e.node;
        if (reached(cell)) {
            found = true;
            target_state = e.node;
            break;
        }
        const int32_t base = cell * 6;
        for (int32_t d = 0; d < 6; ++d) {
            const int32_t nb = _terrain.neighbors[(size_t)(base + d)];
            if (nb < 0) continue;
            const bool leaving = withdrawal_step(*this, cell, nb, exit, digest);
            if (transit_only && !leaving && !exploration_passable_for(nb, owner, digest)) continue;
            const int32_t cost = step_cost_q16(cell, nb, leaving ? -1 : owner, digest);
            if (cost < 0) continue;
            const int32_t nb_state = nb;
            // closed[] is only valid for states stamped this generation (A3 fix).
            if (s.stamp[(size_t)nb_state] == s.gen && s.closed[(size_t)nb_state]) continue;
            const int32_t cand = s.dist[(size_t)e.node] + cost;
            if (s.stamp[(size_t)nb_state] == s.gen && s.dist[(size_t)nb_state] <= cand) continue;
            if (s.stamp[(size_t)nb_state] != s.gen) s.closed[(size_t)nb_state] = 0;
            s.stamp[(size_t)nb_state] = s.gen;
            s.dist[(size_t)nb_state] = cand;
            s.parent[(size_t)nb_state] = e.node;
            heap_push(s.heap, HeapEntry{cand + heuristic(nb), nb_state});
        }
    }
    if (!quote_budget) _report.astar_expansions += expansions;
    if (!found) return false;
    int32_t cursor = target_state;
    while (cursor >= 0 && cursor != src_state) {
        out.push_back(cursor);
        cursor = s.parent[(size_t)cursor];
        if (out.size() > (size_t)kMaxPathNodes) {
            out.clear();
            return false;
        }
    }
    std::reverse(out.begin(), out.end());
    return true;
}

MilitaryExplorationPathResult MilitaryCore::find_exploration_path(
        int32_t army_slot, int32_t target, const MilitaryWorldDigest &digest,
        std::vector<int32_t> &out) {
    out.clear();
    if (!army_alive(_armies, army_slot)) return MILITARY_EXPLORATION_PATH_INVALID;
    if (target < 0 || target >= _terrain.cell_count)
        return MILITARY_EXPLORATION_PATH_INVALID;
    const int32_t owner = _armies.owner_slot[(size_t)army_slot];
    if (owner < 0) return MILITARY_EXPLORATION_PATH_INVALID;
    const int32_t src = _armies.cell[(size_t)army_slot];
    if (src < 0 || src >= _terrain.cell_count)
        return MILITARY_EXPLORATION_PATH_INVALID;
    if (src == target) return MILITARY_EXPLORATION_PATH_OK;

    const size_t slot_index = (size_t)owner;
    if (_path_daily_requests.size() <= slot_index)
        _path_daily_requests.resize(slot_index + 1, 0);
    if (_exploration_daily_path_requests.size() <= slot_index)
        _exploration_daily_path_requests.resize(slot_index + 1, 0);
    // Exploration is planned before area control. Never spend the last 16
    // shared requests: those remain available for the 5-day area evaluation.
    if (_exploration_daily_path_requests[slot_index] >=
            MILITARY_EXPLORATION_PATH_REQUESTS_PER_COUNTRY_DAY ||
        _path_daily_requests[slot_index] >=
            MILITARY_PATH_REQUESTS_PER_COUNTRY_DAY - 16) {
        return MILITARY_EXPLORATION_PATH_DAILY_BUDGET_EXHAUSTED;
    }
    if (!exploration_passable_for(target, owner, digest))
        return MILITARY_EXPLORATION_PATH_UNREACHABLE;
    ++_path_daily_requests[slot_index];
    ++_exploration_daily_path_requests[slot_index];

    const int32_t n = _terrain.cell_count;
    // Water tiers are per cell (see water_tier.h), so one search state per cell.
    PathScratch &s = scratch();
    s.ensure((size_t)n);
    auto heuristic = [this, target](int32_t cell) -> int32_t {
        const int32_t dist = cell_distance(cell, target);
        return dist > kMaxPathNodes ? 0x07FFFFF0 : dist * kOne;
    };
    const int32_t src_state = src;
    s.dist[(size_t)src_state] = 0;
    s.parent[(size_t)src_state] = -1;
    s.stamp[(size_t)src_state] = s.gen;
    s.closed[(size_t)src_state] = 0;
    heap_push(s.heap, HeapEntry{heuristic(src), src_state});
    int32_t expansions = 0;
    bool found = false;
    int32_t target_state = -1;
    while (!s.heap.empty()) {
        if (expansions >= kMaxPathNodes) {
            _report.astar_expansions += expansions;
            // Expansion exhaustion is a temporary budget failure, not a proof
            // that no observer can ever be reached.
            return MILITARY_EXPLORATION_PATH_DAILY_BUDGET_EXHAUSTED;
        }
        const HeapEntry e = heap_pop(s.heap);
        if (s.closed[(size_t)e.node]) continue;
        s.closed[(size_t)e.node] = 1;
        ++expansions;
        const int32_t cell = e.node;
        if (cell == target) {
            found = true;
            target_state = e.node;
            break;
        }
        const int32_t base = cell * 6;
        for (int32_t d = 0; d < 6; ++d) {
            const int32_t nb = _terrain.neighbors[(size_t)(base + d)];
            if (nb < 0) continue;
            if (!exploration_passable_for(nb, owner, digest)) continue;
            const int32_t cost = step_cost_q16(cell, nb, owner, digest);
            if (cost < 0) continue;
            const int32_t nb_state = nb;
            if (s.stamp[(size_t)nb_state] == s.gen && s.closed[(size_t)nb_state]) continue;
            const int32_t cand = s.dist[(size_t)e.node] + cost;
            if (s.stamp[(size_t)nb_state] == s.gen && s.dist[(size_t)nb_state] <= cand)
                continue;
            if (s.stamp[(size_t)nb_state] != s.gen) s.closed[(size_t)nb_state] = 0;
            s.stamp[(size_t)nb_state] = s.gen;
            s.dist[(size_t)nb_state] = cand;
            s.parent[(size_t)nb_state] = e.node;
            heap_push(s.heap, HeapEntry{cand + heuristic(nb), nb_state});
        }
    }
    _report.astar_expansions += expansions;
    if (!found) return MILITARY_EXPLORATION_PATH_UNREACHABLE;
    int32_t cursor = target_state;
    while (cursor >= 0 && cursor != src_state) {
        out.push_back(cursor);
        cursor = s.parent[(size_t)cursor];
        if (out.size() > (size_t)kMaxPathNodes) {
            out.clear();
            return MILITARY_EXPLORATION_PATH_DAILY_BUDGET_EXHAUSTED;
        }
    }
    std::reverse(out.begin(), out.end());
    return MILITARY_EXPLORATION_PATH_OK;
}

int32_t MilitaryCore::path_cell_at(int32_t army_slot, int32_t cursor) const {
    if (army_slot < 0 || (size_t)army_slot >= _armies.active.size()) return -1;
    const size_t s = (size_t)army_slot;
    if (cursor < 0 || cursor >= _armies.path_len[s]) return -1;
    const int64_t at = (int64_t)_armies.path_offset[s] + cursor;
    if (at < 0 || (size_t)at >= _path_cells.size()) return -1;
    return _path_cells[(size_t)at];
}

int32_t MilitaryCore::route_days(int32_t army, const std::vector<int32_t> &path) const {
    return preview_route_days(*this, _armies.cell[army], path, _armies.owner_slot[army],
        daily_move_budget(_armies, army, _last_digest), _armies.move_points_q16[army], _last_digest);
}

bool MilitaryCore::preview_path(uint64_t army, int32_t target_cell, std::vector<int32_t> &out_cells,
                                int32_t &out_days) const {
    out_cells.clear();
    out_days = 0;
    int32_t slot = -1;
    if (!resolve_army(army, slot)) return false;
    const MilitaryArmyStore &a = _armies;
    const int32_t src = a.cell[(size_t)slot];
    const int32_t owner = a.owner_slot[(size_t)slot];
    if (target_cell < 0 || target_cell >= _terrain.cell_count) return false;
    if (src == target_cell) return true;
    // A pre-planned route to this target is authoritative (design 7.1: a
    // planned route is not recomputed when the season changes), so a preview
    // always matches what the army will actually walk.
    // Naval transport capacity (海运运力) scales the sea leg of the day count the
    // same way it scales the A* step cost.
    const int32_t off = a.path_offset[(size_t)slot];
    const int32_t len = a.path_len[(size_t)slot];
    const int32_t cursor = a.path_cursor[(size_t)slot];
    if (cursor < len && off >= 0 && (size_t)(off + len - 1) < _path_cells.size() &&
        _path_cells[(size_t)(off + len - 1)] == target_cell) {
        for (int32_t k = cursor; k < len; ++k) out_cells.push_back(_path_cells[(size_t)(off + k)]);
        out_days = route_days(slot, out_cells);
        return out_days >= 0;
    }
    // Terrain-weighted A* over the walkable graph using the full last committed
    // world view (including borders, controllers, unlocks, and stats).
    const MilitaryWorldDigest &view = _last_digest;
    const int32_t n = _terrain.cell_count;
    PathScratch &s = scratch();
    s.ensure((size_t)n);
    if (!passable_for(src, owner, view)) return false;
    if (!passable_for(target_cell, owner, view)) return false;
    auto heuristic = [this, target_cell](int32_t cell) -> int32_t {
        const int32_t dist = cell_distance(cell, target_cell);
        return dist > kMaxPathNodes ? 0x07FFFFF0 : dist * kOne;
    };
    s.dist[(size_t)src] = 0;
    s.parent[(size_t)src] = -1;
    s.stamp[(size_t)src] = s.gen;
    s.closed[(size_t)src] = 0;
    heap_push(s.heap, HeapEntry{heuristic(src), src});
    bool found = false;
    int32_t expansions = 0;
    while (!s.heap.empty() && expansions < kMaxPathNodes) {
        const HeapEntry e = heap_pop(s.heap);
        if (s.closed[(size_t)e.node]) continue;
        s.closed[(size_t)e.node] = 1;
        ++expansions;
        if (e.node == target_cell) {
            found = true;
            break;
        }
        const int32_t base = e.node * 6;
        for (int32_t d = 0; d < 6; ++d) {
            const int32_t nb = _terrain.neighbors[(size_t)(base + d)];
            if (nb < 0) continue;
            const int32_t cost = step_cost_q16(e.node, nb, owner, view);
            if (cost < 0) continue;
            if (s.stamp[(size_t)nb] == s.gen && s.closed[(size_t)nb]) continue;
            const int32_t cand = s.dist[(size_t)e.node] + cost;
            if (s.stamp[(size_t)nb] == s.gen && s.dist[(size_t)nb] <= cand) continue;
            if (s.stamp[(size_t)nb] != s.gen) s.closed[(size_t)nb] = 0;
            s.stamp[(size_t)nb] = s.gen;
            s.dist[(size_t)nb] = cand;
            s.parent[(size_t)nb] = e.node;
            heap_push(s.heap, HeapEntry{cand + heuristic(nb), nb});
        }
    }
    if (!found) return false;
    int32_t cursor2 = target_cell;
    while (cursor2 >= 0 && cursor2 != src) {
        out_cells.push_back(cursor2);
        cursor2 = s.parent[(size_t)cursor2];
    }
    std::reverse(out_cells.begin(), out_cells.end());
    out_days = route_days(slot, out_cells);
    return out_days >= 0;
}

// ============================================================== cell index

#include "military_core_path_section_movement.inc"

} // namespace pk
