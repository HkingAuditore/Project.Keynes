#pragma once
#include <cstdint>
#include <vector>
namespace pk {
struct MilitaryFront;
struct MilitaryTerrainInput;
// Derived only. Partition shared cells in stable front-id and edge-key order.
struct FrontTopology {
    struct Bank { int32_t cell, first, count, degree; };
    struct Contact { int32_t bank[2]; };
    std::vector<Bank> banks[2];
    std::vector<Contact> contacts;
};
void rebuild_front_topology(std::vector<MilitaryFront> &lines, const MilitaryTerrainInput &terrain);
} // namespace pk
