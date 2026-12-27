#include "runtime_perf_diagnostics.h"
#include <cassert>
#include <future>
#include <thread>
#include <string>

int main() {
    using namespace pk;
    for (auto invalid : {"", "0", "-4", "4x", "4 8", "17", "1000000000000000000"})
        assert(executor_cap(invalid) == 16);
    assert(executor_cap(nullptr) == 16);
    for (unsigned n : {4, 8, 12, 16}) assert(executor_cap(std::to_string(n).c_str()) == n);
    PollLockTiming timing;
    std::mutex mutex;
    { auto guard = timing.acquire(mutex); }
    assert(timing.wait_us() == 0);
    // Release the owner only after the measured try_lock fails, even on a busy CI host.
    struct ContendedMutex : std::mutex {
        std::promise<void> contended;
        bool try_lock() {
            if (std::mutex::try_lock()) return true;
            contended.set_value();
            return false;
        }
    } busy;
    auto blocked = busy.contended.get_future();
    std::promise<void> locked;
    auto ready = locked.get_future();
    std::thread owner([&] {
        std::lock_guard<ContendedMutex> guard(busy);
        locked.set_value();
        blocked.wait();
        std::this_thread::sleep_for(std::chrono::milliseconds(2));
    });
    ready.wait();
    { auto guard = timing.acquire(busy); }
    owner.join();
    assert(timing.wait_us() > 0);
}
