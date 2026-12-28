// Standalone test for sticky ownership, new-seat claiming, seat relocation, and
// free range-based cell assignment in the admin district solver.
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
    uint8_t water_cap = ADMIN_WATER_NONE;

    void claim_all(int32_t radius) {
        claim_uncovered_cells_for_country(
            topo, owners, 0, water_cap, radius, districts, overrides,
            AdminDistrictManualReleaseMap{});
    }
    void solve(int32_t radius) {
        solve_country_admin_districts_with_overrides(
            topo, owners, 0, water_cap, radius, districts, overrides,
            cell_district, &result);
    }
    AdminAssignmentVerdict check(int32_t cell, int32_t did, int32_t radius) const {
        int32_t center = -1;
        for (const auto &d : districts) {
            if (d.district_id == did) {
                center = d.center_cell;
                break;
            }
        }
        std::vector<uint8_t> target_in_range;
        if (center >= 0) {
            compute_district_reach_mask(
                topo, owners, 0, water_cap, radius, center, target_in_range, nullptr);
        }
        return admin_district_check_assignment(
            topo, owners, 0, districts, target_in_range, cell_district, cell, did);
    }
};

void test_sticky_reconcile_and_single_seat_reach() {
    Fixture f;
    f.claim_all(45);  // 4 steps: d1 covers 0..4, d2 covers 7..11
    f.solve(45);
    for (int32_t c = 0; c <= 4; ++c) CHECK(f.cell_district[c] == 1);
    CHECK(f.cell_district[5] == -1);
    CHECK(f.cell_district[6] == -1);
    for (int32_t c = 7; c <= 11; ++c) CHECK(f.cell_district[c] == 2);

    // Expanding radius later does NOT auto-claim uncovered cells on reconcile.
    f.solve(65);
    CHECK(f.cell_district[5] == -1);
    CHECK(f.cell_district[6] == -1);

    // Target-seat single-source range check: cell 6 is cost 60 from d1(0) -> OK
    // at radius 65, while cell 9 is cost 90 from d1(0) -> OUT_OF_RANGE even
    // though cell 9 is within d2(11)'s reach.
    CHECK(f.check(5, 1, 45) == AdminAssignmentVerdict::OUT_OF_RANGE);
    CHECK(f.check(6, 1, 65) == AdminAssignmentVerdict::OK);
    CHECK(f.check(9, 1, 65) == AdminAssignmentVerdict::OUT_OF_RANGE);
    CHECK(f.check(5, 2, 65) == AdminAssignmentVerdict::OK);
    CHECK(f.check(2, 2, 65) == AdminAssignmentVerdict::OUT_OF_RANGE);
}

void test_new_seat_claims_uncovered_without_stealing() {
    Fixture f;
    f.districts = {{1, 0}};
    f.claim_all(35);  // d1 covers 0..3
    f.solve(35);
    for (int32_t c = 0; c <= 3; ++c) CHECK(f.cell_district[c] == 1);
    for (int32_t c = 4; c < 12; ++c) CHECK(f.cell_district[c] == -1);

    // Add district 2 at cell 4 (radius 35 -> reaches 1..7).
    // Must absorb uncovered cells 4..7, and MUST NOT steal cells 1..3 from d1.
    f.districts.push_back({2, 4});
    claim_uncovered_cells_for_district(
        f.topo, f.owners, 0, f.water_cap, 35, f.districts, 2, f.overrides,
        AdminDistrictManualReleaseMap{});
    f.solve(35);
    for (int32_t c = 0; c <= 3; ++c) CHECK(f.cell_district[c] == 1);
    for (int32_t c = 4; c <= 7; ++c) CHECK(f.cell_district[c] == 2);
    for (int32_t c = 8; c < 12; ++c) CHECK(f.cell_district[c] == -1);
}

void test_newly_owned_cell_claims_nearest_only() {
    Fixture f;
    f.districts = {{1, 0}, {2, 10}};
    claim_newly_owned_cell_for_country(
        f.topo, f.owners, 0, f.water_cap, 65, f.districts, 5, f.overrides);
    claim_newly_owned_cell_for_country(
        f.topo, f.owners, 0, f.water_cap, 65, f.districts, 7, f.overrides);
    CHECK(f.overrides[5] == 1);  // equal cost: lower district_id wins
    CHECK(f.overrides[7] == 2);  // shorter path to district 2
    CHECK(f.overrides.find(3) == f.overrides.end());
    CHECK(f.overrides.find(4) == f.overrides.end());

    f.solve(65);
    CHECK(f.cell_district[5] == 1);
    CHECK(f.cell_district[7] == 2);
    CHECK(f.cell_district[3] == -1);
    CHECK(f.cell_district[4] == -1);

    Fixture out_of_range;
    out_of_range.districts = {{1, 0}, {2, 11}};
    claim_newly_owned_cell_for_country(
        out_of_range.topo, out_of_range.owners, 0, out_of_range.water_cap, 25,
        out_of_range.districts, 3, out_of_range.overrides);
    CHECK(out_of_range.overrides.empty());

    Fixture water;
    water.districts = {{1, 0}};
    water.topo.is_land[3] = 0u;
    claim_newly_owned_cell_for_country(
        water.topo, water.owners, 0, water.water_cap, 65, water.districts, 3,
        water.overrides);
    CHECK(water.overrides.empty());
}

void test_free_range_assignment_and_water_crossing() {
    // Line: 0 (land, d1 seat) - 1 (shallow sea) - 2 (island land) - 3 (island land)
    Fixture f;
    f.n = 4;
    f.topo = line_topology(4);
    f.topo.is_land[1] = 0u;
    f.topo.water_class[1] = 2u;  // shallow sea
    f.owners.assign(4, 0);
    f.owners[1] = -1;
    f.districts = {{1, 0}};
    f.cell_district.assign(4, -1);
    f.water_cap = ADMIN_WATER_COASTAL;

    // Without prior claiming, cells 2 and 3 are independent (-1).
    f.solve(50);
    CHECK(f.cell_district[0] == 1);
    CHECK(f.cell_district[2] == -1);
    CHECK(f.cell_district[3] == -1);

    // Non-adjacent island cell 3 is directly assignable as long as it is within
    // d1's governance reach (across unlocked shallow water).
    CHECK(f.check(3, 1, 50) == AdminAssignmentVerdict::OK);
    f.overrides[3] = 1;
    f.solve(50);
    // Sticky reconcile must keep cross-water cell 3 intact (no false land-BFS prune).
    CHECK(f.cell_district[3] == 1);
    CHECK(f.cell_district[2] == -1);

    // Releasing cell 3 makes it independent (-1), and subsequent solves keep it -1.
    f.overrides.erase(3);
    f.solve(50);
    CHECK(f.cell_district[3] == -1);
}

void test_seat_move_preserves_members_and_prunes_out_of_reach() {
    Fixture f;
    f.districts = {{1, 0}};
    f.claim_all(55);  // d1 covers 0..5
    f.solve(55);
    for (int32_t c = 0; c <= 5; ++c) CHECK(f.cell_district[c] == 1);

    // Relocate d1 seat from 0 -> 2 at radius 25 (reaches 0..4, drops 5).
    const int32_t old_center = 0;
    const int32_t new_center = 2;
    f.districts[0].center_cell = new_center;
    f.overrides.erase(new_center);
    f.overrides[old_center] = 1;
    f.solve(25);

    CHECK(f.cell_district[0] == 1);  // old seat preserved in d1
    CHECK(f.cell_district[1] == 1);
    CHECK(f.cell_district[2] == 1);  // new seat
    CHECK(f.cell_district[3] == 1);
    CHECK(f.cell_district[4] == 1);
    CHECK(f.cell_district[5] == -1); // out of new seat reach -> pruned
}

void test_refusals() {
    Fixture f;
    f.claim_all(65);  // d1: 0..5, d2: 6..11
    f.solve(65);
    CHECK(f.cell_district[5] == 1);
    CHECK(f.cell_district[6] == 2);
    CHECK(f.check(-1, 1, 65) == AdminAssignmentVerdict::CELL_INVALID);
    CHECK(f.check(12, 1, 65) == AdminAssignmentVerdict::CELL_INVALID);
    CHECK(f.check(3, 99, 65) == AdminAssignmentVerdict::DISTRICT_NOT_FOUND);
    CHECK(f.check(3, 0, 65) == AdminAssignmentVerdict::DISTRICT_NOT_FOUND);
    CHECK(f.check(0, 2, 65) == AdminAssignmentVerdict::CENTER_PROTECTED);
    CHECK(f.check(11, 1, 65) == AdminAssignmentVerdict::CENTER_PROTECTED);
    CHECK(f.check(3, 1, 65) == AdminAssignmentVerdict::NOOP);
    // Any cell in target seat reach is legal even if not adjacent (e.g. cell 6 for d1).
    CHECK(f.check(6, 1, 65) == AdminAssignmentVerdict::OK);
    CHECK(f.check(5, 2, 65) == AdminAssignmentVerdict::OK);
    // Beyond target seat reach is refused.
    CHECK(f.check(7, 1, 65) == AdminAssignmentVerdict::OUT_OF_RANGE);
    // Foreign and neutral cells.
    f.owners[6] = 7;
    CHECK(f.check(6, 1, 65) == AdminAssignmentVerdict::CELL_INVALID);
    f.owners[6] = -1;
    CHECK(f.check(6, 1, 65) == AdminAssignmentVerdict::CELL_INVALID);
    // Water / impassable cell.
    Fixture g;
    g.claim_all(65);
    g.solve(65);
    g.topo.is_land[6] = 0u;
    CHECK(g.check(6, 1, 65) == AdminAssignmentVerdict::CELL_INVALID);
    // Without a captured topology nothing but seats is in range.
    Fixture h;
    h.topo.clear();
    h.solve(65);
    CHECK(h.check(3, 1, 65) == AdminAssignmentVerdict::OUT_OF_RANGE);
}

void test_stale_overrides_are_pruned() {
    {  // The seat can never be taken away.
        Fixture f;
        f.overrides[0] = 2;
        f.solve(65);
        CHECK(f.overrides.empty());
        CHECK(f.cell_district[0] == 1);
    }
    {  // Members outside the assigned district's governance range disappear.
        Fixture f;
        f.overrides[5] = 1;
        f.solve(45);
        CHECK(f.overrides.empty());
        CHECK(f.cell_district[5] == -1);
    }
    {  // A cell that changed hands loses its membership.
        Fixture f;
        f.overrides[6] = 1;
        f.solve(65);
        CHECK(f.cell_district[6] == 1);
        f.owners[6] = 3;
        f.solve(65);
        CHECK(f.overrides.empty());
    }
    {  // A membership pointing at a vanished district disappears.
        Fixture f;
        f.overrides[6] = 1;
        f.solve(65);
        f.districts = {{2, 11}};
        f.solve(65);
        CHECK(f.overrides.empty());
        CHECK(f.cell_district[6] == -1);
    }
    {  // Entries that belong to another country are left alone.
        Fixture f;
        f.owners[6] = 3;
        f.overrides[6] = 40;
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
    f.claim_all(65);
    f.solve(65);
    AdminDistrictManualReleaseMap releases;
    // Non-seat member can be released to independent (-1).
    CHECK(admin_district_check_release(
              f.topo, f.overrides, releases, f.owners, 0, f.districts, 5) ==
          AdminAssignmentVerdict::OK);
    // Seats are protected.
    CHECK(admin_district_check_release(
              f.topo, f.overrides, releases, f.owners, 0, f.districts, 0) ==
          AdminAssignmentVerdict::CENTER_PROTECTED);
    // First release of an independent cell records its intent.
    f.overrides.erase(5);
    CHECK(admin_district_check_release(
              f.topo, f.overrides, releases, f.owners, 0, f.districts, 5) ==
          AdminAssignmentVerdict::OK);
    releases[5] = 0;
    // Repeating the explicit release is a NOOP.
    CHECK(admin_district_check_release(
              f.topo, f.overrides, releases, f.owners, 0, f.districts, 5) ==
          AdminAssignmentVerdict::NOOP);
    CHECK(admin_district_check_release(
              f.topo, f.overrides, releases, f.owners, 0, f.districts, -1) ==
          AdminAssignmentVerdict::CELL_INVALID);
    f.owners[6] = 4;
    CHECK(admin_district_check_release(
              f.topo, f.overrides, releases, f.owners, 0, f.districts, 6) ==
          AdminAssignmentVerdict::CELL_INVALID);
    f.owners[6] = 0;
    f.topo.is_land[6] = 0;
    CHECK(admin_district_check_release(
              f.topo, f.overrides, releases, f.owners, 0, f.districts, 6) ==
          AdminAssignmentVerdict::CELL_INVALID);
}

void test_determinism_and_hash() {
    Fixture a;
    Fixture b;
    a.overrides[5] = 1;
    a.overrides[6] = 1;
    b.overrides[6] = 1;
    b.overrides[5] = 1;  // insertion order must not matter
    a.solve(65);
    b.solve(65);
    CHECK(a.cell_district == b.cell_district);
    const auto hash_of = [](const Fixture &f) {
        return compute_district_topology_hash(f.cell_district, {1, 2}, {0, 11}, {0, 0});
    };
    CHECK(hash_of(a) == hash_of(b));
    Fixture plain;
    plain.solve(65);
    CHECK(hash_of(plain) != hash_of(a));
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
    test_sticky_reconcile_and_single_seat_reach();
    test_new_seat_claims_uncovered_without_stealing();
    test_newly_owned_cell_claims_nearest_only();
    test_free_range_assignment_and_water_crossing();
    test_seat_move_preserves_members_and_prunes_out_of_reach();
    test_refusals();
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
