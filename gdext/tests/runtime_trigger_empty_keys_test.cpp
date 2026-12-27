#include "runtime_trigger_empty_keys.h"
#include <cassert>
#include <cstdio>
#include <limits>
#include <vector>

namespace {
uint64_t reference(uint64_t value, bool little) {
    for (int i = 0; i < 64; ++i) {
        for (int byte = 0; byte < 8; ++byte) {
            if (byte == (little ? 7 : 0)) value ^= 0x80;
            value *= 1099511628211ULL;
        }
    }
    return value;
}
}

int main() {
    constexpr auto empty = std::numeric_limits<int64_t>::min();
    std::vector<int64_t> row(64, empty);
    for (bool little : {false, true}) {
        for (uint64_t i = 0; i < 65536; ++i) {
            const uint64_t left = i * 0x9e3779b97f4a7c15ULL;
            const uint64_t right = ~left;
            uint64_t a = left, b = right;
            assert(pk::trigger_keys::mix_empty_row(row, a, b, little));
            assert(a == reference(left, little) && b == reference(right, little));
        }
        auto refuse = [&](const std::vector<int64_t> &keys) {
            uint64_t a = 1, b = 7;
            assert(!pk::trigger_keys::mix_empty_row(keys, a, b, little));
            assert(a == 1 && b == 7);
        };
        for (int i = 0; i < 64; ++i) {
            for (int64_t key : {empty + 1, int64_t{0}, int64_t{-1}, INT64_MAX}) {
                row[i] = key;
                refuse(row);
            }
            row[i] = empty;
        }
        for (size_t n : {0, 1, 63, 65, 128}) refuse(std::vector<int64_t>(n, empty));
    }
    std::puts("trigger empty keys PASS");
}
