#pragma once
#include <atomic>
#include <chrono>
#include <cstdint>
#include <mutex>

namespace pk {
inline uint32_t executor_cap(const char *value) noexcept {
    if (!value || !*value || *value == '0') return 16;
    uint32_t cap = 0;
    for (; *value; ++value) {
        if (*value < '0' || *value > '9') return 16;
        cap = cap * 10 + (*value - '0');
        if (cap > 16) return 16;
    }
    return cap;
}

// Only contended control lock acquisitions during display polling.
class PollLockTiming {
    std::atomic<uint64_t> nanos{0};
public:
    template<class Mutex>
    std::unique_lock<Mutex> acquire(Mutex &mutex) {
        std::unique_lock<Mutex> guard(mutex, std::try_to_lock);
        if (!guard.owns_lock()) {
            using Clock = std::chrono::steady_clock;
            const auto start = Clock::now();
            guard.lock();
            nanos.fetch_add(std::chrono::duration_cast<std::chrono::nanoseconds>(
                Clock::now() - start).count(), std::memory_order_relaxed);
        }
        return guard;
    }
    uint64_t wait_us() const { return nanos.load(std::memory_order_relaxed) / 1000; }
};
} // namespace pk
