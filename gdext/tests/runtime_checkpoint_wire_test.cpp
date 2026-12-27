#include "runtime_checkpoint_wire.h"
#include <cassert>
#include <cstdint>
#include <vector>

namespace {
enum class Mode : int16_t { Unknown = -7 };

template<class T>
void append_scalar(std::vector<uint8_t> &bytes, T value) {
    const uint64_t bits = static_cast<uint64_t>(value);
    for (size_t i = 0; i < sizeof(T); ++i)
        bytes.push_back(static_cast<uint8_t>(bits >> (8 * i)));
}
}

int main() {
    pk::CheckpointWriter out;
    std::vector<uint8_t> expected;
    for (int32_t i = 0; i < 4097; ++i) {
        const auto id = (uint64_t(i) << 48) | uint64_t(i);
        const int64_t day = INT64_MIN + i;
        const auto flag = static_cast<uint8_t>(i);
        assert(out.fields(id, day, -i, Mode::Unknown, flag));
        append_scalar(expected, id);
        append_scalar(expected, day);
        append_scalar(expected, -i);
        append_scalar(expected, Mode::Unknown);
        append_scalar(expected, flag);
    }
    assert(out.bytes == expected);
    pk::CheckpointReader in{out.bytes.data(), out.bytes.size()};
    for (int32_t i = 0; i < 4097; ++i) {
        uint64_t id = 0;
        int64_t day = 0;
        int32_t code = 0;
        Mode mode{};
        uint8_t flag = 0;
        assert(in.field(id) && in.field(day) && in.field(code) && in.field(mode) && in.field(flag));
        assert(id == ((uint64_t(i) << 48) | uint64_t(i)) && day == INT64_MIN + i &&
               code == -i && mode == Mode::Unknown && flag == static_cast<uint8_t>(i));
    }
    uint64_t extra = 0;
    assert(in.cursor == in.size && !in.field(extra));
    for (size_t n = 0; n < sizeof(extra); ++n) {
        pk::CheckpointReader truncated{out.bytes.data(), n};
        assert(!truncated.field(extra) && truncated.cursor == 0);
    }
}
