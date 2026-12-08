// Standalone test for manual cell assignment (locked cells) in the admin
// district solver. Build with the same flags as the other gdext/tests/*.cpp
// plus gdext/src/country_admin_district_solver.cpp.
#include "country_admin_district_solver.h"
#include "terrain_movement_cost.h"

#include <cstdio>
#include <cstdlib>
#include <string>

using namespace pk;

namespace {

int g_failures = 0;

#define CHECK(cond)                                                          \
    do {                                                                     \
        if (!(cond)) {                                                       \
            std::fprintf(stderr, "CHECK failed %s:%d: %s\n", __FILE__,       \
                         __LINE__, #cond);                                   \
            ++g_failures;                                                    \
        }                                                                    \
    } while (0)

// A straight line of `n` land cells. Neighbors: [0] = i-1, [1] = i+1.
AdminDistrictTopology line_topology(int32_t n) {
    AdminDistrictTopology topo;
    topo.cell_count = n;
    topo.neighbors.assign(static_cast<size_t>(n) * 6u, -1);
    topo.is_land.assign(static_cast<size_t>(n), 1u);
    topo.static_land_enter_cost.assign(static_cast<size_t>(n), kTerrainCostScale);
    topo.has_river.assign(static_cast<size_t>(n), 0u);
    topo.water_class.assign(static_cast<size_t>(n), 0u);
    topo.canal_edge_mask.assign(static_cast<size_t>(n), 0u);
    for (int32_t i = 0; i < n; ++i) {
        if (i > 0) topo.neighbors[static_cast<size_t>(i) * 6u + 0u] = i - 1;
        if (i + 1 < n) topo.neighbors[static_cast<size_t>(i) * 6u + 1u] = i + 1;
    }
    return topo;
}

struct Fixture {
    int32_t n = 12;
    AdminDistrictTopology topo = line_topology(12);
    std::vector<int32_t> owners = std::vector<int32_t>(12, 0);
    std::vector<AdminDistrictSpec> districts = {{1, 0}, {2, 11}};
    std::vector<int32_t> cell_district = std::vector<int32_t>(12, -1);
    AdminDistrictOverrideMap overrides;
    AdminDistrictSolveResult result;

    void solve(int32_t radius) {
        solve_country_admin_districts_with_overrides(
            topo, owners, 0, ADMIN_WATER_NONE, radius, districts, overrides,
            cell_district, &result);
    }
    AdminAssignmentVerdict check(int32_t cell, int32_t did) const {
        return admin_district_check_assignment(
            topo, owners, 0, districts, result.in_range, cell_district, cell, did);
    }
};

void test_baseline_and_range() {
    Fixture f;
    f.solve(45);  // 4 steps: d1 covers 0..4, d2 covers 7..11
    for (int32_t c = 0; c <= 4; ++c) CHECK(f.cell_district[c] == 1);
    CHECK(f.cell_district[5] == -1);
    CHECK(f.cell_district[6] == -1);
    for (int32_t c = 7; c <= 11; ++c) CHECK(f.cell_district[c] == 2);
    CHECK(f.result.in_range[4] == 1u);
    CHECK(f.result.in_range[5] == 0u);
    // Cells outside the governance range are refused.
    CHECK(f.check(5, 1) == AdminAssignmentVerdict::OUT_OF_RANGE);
    CHECK(f.check(6, 2) == AdminAssignmentVerdict::OUT_OF_RANGE);
}

void test_refusals() {
    Fixture f;
    f.solve(65);  // d1: 0..5, d2: 6..11
    CHECK(f.cell_district[5] == 1);
    CHECK(f.cell_district[6] == 2);
    CHECK(f.check(-1, 1) == AdminAssignmentVerdict::CELL_INVALID);
    CHECK(f.check(12, 1) == AdminAssignmentVerdict::CELL_INVALID);
    CHECK(f.check(3, 99) == AdminAssignmentVerdict::DISTRICT_NOT_FOUND);
    CHECK(f.check(3, 0) == AdminAssignmentVerdict::DISTRICT_NOT_FOUND);
    CHECK(f.check(0, 2) == AdminAssignmentVerdict::CENTER_PROTECTED);
    CHECK(f.check(11, 1) == AdminAssignmentVerdict::CENTER_PROTECTED);
    CHECK(f.check(3, 1) == AdminAssignmentVerdict::NOOP);   // already in district 1
    CHECK(f.check(3, 2) == AdminAssignmentVerdict::NOT_ADJACENT);
    CHECK(f.check(9, 1) == AdminAssignmentVerdict::NOT_ADJACENT);
    CHECK(f.check(6, 1) == AdminAssignmentVerdict::OK);     // next to cell 5
    CHECK(f.check(5, 2) == AdminAssignmentVerdict::OK);     // next to cell 6
    // Foreign and neutral cells.
    f.owners[6] = 7;
    CHECK(f.check(6, 1) == AdminAssignmentVerdict::CELL_INVALID);
    f.owners[6] = -1;
    CHECK(f.check(6, 1) == AdminAssignmentVerdict::CELL_INVALID);
    // Water / impassable cell.
    Fixture g;
    g.solve(65);
    g.topo.is_land[6] = 0u;
    CHECK(g.check(6, 1) == AdminAssignmentVerdict::CELL_INVALID);
    // Without a captured topology nothing but seats is in range.
    Fixture h;
    h.topo.clear();
    h.solve(65);
    CHECK(h.check(3, 1) == AdminAssignmentVerdict::OUT_OF_RANGE);
}

void test_override_applied_and_anchored() {
    Fixture f;
    f.solve(65);
    f.overrides[6] = 1;
    f.overrides[7] = 1;
    f.solve(65);
    CHECK(f.overrides.size() == 2);
    CHECK(f.cell_district[6] == 1);
    CHECK(f.cell_district[7] == 1);
    CHECK(f.cell_district[8] == 2);
    CHECK(f.result.baseline_district[6] == 2);  // baseline is override free
    // Cell 7 is only reachable through the locked cell 6. Dropping the lock on
    // cell 6 must release 7 as well.
    f.overrides.erase(6);
    f.solve(65);
    CHECK(f.overrides.empty());
    CHECK(f.cell_district[6] == 2);
    CHECK(f.cell_district[7] == 2);
    CHECK(f.result.pruned_overrides == 1);
}

void test_stale_overrides_are_pruned() {
    {  // The seat can never be taken away.
        Fixture f;
        f.overrides[0] = 2;
        f.solve(65);
        CHECK(f.overrides.empty());
        CHECK(f.cell_district[0] == 1);
    }
    {  // Locks outside the governance range disappear.
        Fixture f;
        f.overrides[5] = 1;
        f.solve(45);
        CHECK(f.overrides.empty());
        CHECK(f.cell_district[5] == -1);
    }
    {  // A cell that changed hands loses its lock.
        Fixture f;
        f.overrides[6] = 1;
        f.solve(65);
        CHECK(f.cell_district[6] == 1);
        f.owners[6] = 3;
        f.solve(65);
        CHECK(f.overrides.empty());
    }
    {  // A lock pointing at a vanished district disappears.
        Fixture f;
        f.overrides[6] = 1;
        f.solve(65);
        f.districts = {{2, 11}};
        f.solve(65);
        CHECK(f.overrides.empty());
    }
    {  // Entries that belong to another country are left alone.
        Fixture f;
        f.owners[6] = 3;
        f.overrides[6] = 40;  // district 40 belongs to country 3
        f.solve(65);
        CHECK(f.overrides.size() == 1);
    }
    {  // Out of bounds entries for this country's districts are dropped.
        Fixture f;
        f.overrides[99] = 1;
        f.solve(65);
        CHECK(f.overrides.empty());
    }
}

void test_release_check() {
    Fixture f;
    f.solve(65);
    f.overrides[6] = 1;
    f.solve(65);
    CHECK(admin_district_check_release(f.overrides, f.owners, 0, f.districts, 6) ==
          AdminAssignmentVerdict::OK);
    CHECK(admin_district_check_release(f.overrides, f.owners, 0, f.districts, 5) ==
          AdminAssignmentVerdict::NOOP);
    CHECK(admin_district_check_release(f.overrides, f.owners, 0, f.districts, -1) ==
          AdminAssignmentVerdict::CELL_INVALID);
    f.owners[6] = 4;
    CHECK(admin_district_check_release(f.overrides, f.owners, 0, f.districts, 6) ==
          AdminAssignmentVerdict::CELL_INVALID);
}

void test_determinism_and_hash() {
    Fixture a;
    Fixture b;
    a.overrides[6] = 1;
    a.overrides[7] = 1;
    b.overrides[7] = 1;
    b.overrides[6] = 1;  // insertion order must not matter
    a.solve(65);
    b.solve(65);
    CHECK(a.cell_district == b.cell_district);
    const auto hash_of = [](const Fixture &f) {
        return compute_district_topology_hash(f.cell_district, {1, 2}, {0, 11}, {0, 0});
    };
    CHECK(hash_of(a) == hash_of(b));
    Fixture plain;
    plain.solve(65);
    CHECK(hash_of(plain) != hash_of(a));  // a lock changes the topology hash
}

void test_error_codes() {
    CHECK(std::string(admin_assignment_error_code(AdminAssignmentVerdict::OK)).empty());
    const AdminAssignmentVerdict refusals[] = {
        AdminAssignmentVerdict::CELL_INVALID,    AdminAssignmentVerdict::DISTRICT_NOT_FOUND,
        AdminAssignmentVerdict::CENTER_PROTECTED, AdminAssignmentVerdict::OUT_OF_RANGE,
        AdminAssignmentVerdict::NOT_ADJACENT,    AdminAssignmentVerdict::NOOP};
    for (AdminAssignmentVerdict v : refusals) {
        CHECK(!std::string(admin_assignment_error_code(v)).empty());
    }
}

}  // namespace

int main() {
    test_baseline_and_range();
    test_refusals();
    test_override_applied_and_anchored();
    test_stale_overrides_are_pruned();
    test_release_check();
    test_determinism_and_hash();
    test_error_codes();
    if (g_failures != 0) {
        std::fprintf(stderr, "%d check(s) failed\n", g_failures);
        return 1;
    }
    std::puts("country_admin_district_assignment_test: ok");
    return 0;
}
