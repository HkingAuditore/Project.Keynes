// Standalone C++17 test. Link military_core*.cpp except the two included here.
// Count backing queries, not elapsed time: timing is not a correctness gate.
#include "../src/military_core_fronts.cpp"
#include "../src/military_core_selftest.cpp"
#include <iostream>

namespace {
using namespace pk;

bool compare_contacts(const MilitaryCore &core, const MilitaryWorldDigest &digest) {
    size_t direct_calls = 0, cached_calls = 0;
    auto direct = [&](int32_t a, int32_t b) {
        ++direct_calls;
        return core.find_war_const(core.war_between(a, b));
    };
    ContactWars cached([&](int32_t a, int32_t b) {
        ++cached_calls;
        return core.find_war_const(core.war_between(a, b));
    });
    std::vector<int32_t> before, after;
    const auto expected = connected(core, digest, before, direct);
    const auto actual = connected(core, digest, after, cached);
    std::cout << "day=" << digest.day << " direct=" << direct_calls << " cached=" << cached_calls
              << " components=" << actual.size() << '\n';
    if (direct_calls < 20000 || direct_calls != core.front_edges().size() || cached_calls != 4 ||
        expected.empty() || before != after || expected.size() != actual.size()) return false;
    for (size_t i = 0; i < expected.size(); ++i) {
        if (expected[i].war != actual[i].war || expected[i].last_contact != actual[i].last_contact ||
            expected[i].edges != actual[i].edges) return false;
    }
    return true;
}
} // namespace

int main() {
    using namespace pk;
    constexpr int width = 386, height = 259;
    MilitaryCore core;
    std::string error;
    if (!core.configure(make_catalog(), 99, error) || !core.set_terrain(make_hex_terrain(width, height), error)) {
        std::cerr << error << '\n';
        return 1;
    }
    MilitaryWorldDigest digest;
    digest.day = 10;
    digest.country_capacity = 8;
    // Repeat eight stripes so the four hostile pairs have many disjoint contacts.
    for (int i = 0; i < width * height; ++i) digest.cell_owner_slot.push_back(((i % width) / 6) % 8);
    for (uint32_t key = 0; key < core.terrain().neighbors.size(); ++key) {
        const int other = core.terrain().neighbors[key];
        if (other >= 0 && (digest.cell_owner_slot[key / 6] ^ digest.cell_owner_slot[other]) == 1)
            core._front_edges.push_back(key);
    }
    for (int i = 0; i < 5; ++i) {
        MilitaryWar war{};
        war.id = 10 + i;
        war.active = i != 0; // Earlier inactive row for the first pair.
        war.attacker_slot = i ? (i - 1) * 2 : 0;
        war.defender_slot = war.attacker_slot + 1;
        core._wars.push_back(war);
    }
    if (!compare_contacts(core, digest)) return 2;
    ++digest.day;
    core._wars[1].active = 0; // A cached miss must also cover the reverse direction.
    core._cell_controller = digest.cell_owner_slot;
    for (auto &slot : core._cell_controller) slot ^= 1;
    if (!compare_contacts(core, digest)) return 3;

    // Force eviction with more distinct pairs than buckets. A collision must
    // neither turn a miss into a war nor hide the live war on the next query.
    ContactWars cached([&](int32_t a, int32_t b) { return core.find_war_const(core.war_between(a, b)); });
    for (int b = 4; b < 132; ++b) {
        if (cached(2, 3) != &core._wars[2] || cached(2, b) || cached(3, 2) != &core._wars[2]) return 4;
    }
    if (cached(-1, 2) || cached(2, 2) || cached(-1, -1)) return 5;
    return 0;
}
