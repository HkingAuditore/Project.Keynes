#pragma once

#include <algorithm>
#include <system_error>
#include <thread>
#include <utility>
#include <vector>

#include "parallel_dispatcher.h"

#if defined(__EMSCRIPTEN__) && defined(__EMSCRIPTEN_PTHREADS__)
#include <emscripten/threading.h>
#endif

namespace pk {

// Coarse row-sliced parallel helper for heavy generation/bake kernels.
// Native targets delegate straight to pk::parallel_for_range. On Web with
// pthreads, NativeParallelExecutor stays serial so tiny daily ticks never pay
// worker wake-up latency, while multi-hundred-millisecond map-bake passes
// running on LoadingQueue's background worker thread safely fan out disjoint
// row slices across the loading coordinator and two helpers with bit-exact output.
template <typename F>
inline void parallel_for_bake_rows(const char *label,
                                   int n,
                                   int n_tasks_hint,
                                   int seq_threshold,
                                   F &&run_range) {
#if defined(__EMSCRIPTEN__) && defined(__EMSCRIPTEN_PTHREADS__)
    if (n <= 0) {
        return;
    }
    int n_tasks = (n_tasks_hint > 0) ? n_tasks_hint : parallel_default_n_tasks(n);
    if (n_tasks < 1) n_tasks = 1;
    // Never block the browser main thread with pthread_join / Atomics.wait.
    if (n < seq_threshold || n_tasks == 1 || emscripten_is_main_runtime_thread()) {
        parallel_for_range(label, n, n_tasks_hint, seq_threshold, std::forward<F>(run_range));
        return;
    }
    const int hw = std::max(1, int(std::thread::hardware_concurrency()));
    // Emscripten recycles a joined pthread on the browser event loop. During a
    // tile bake several consecutive passes can still own JS workers. Six of the
    // twelve prestarted workers already serve Godot, audio and the coordinator.
    constexpr int max_helpers = 2;
    const int max_workers = std::min({n_tasks, 1 + max_helpers, std::max(1, hw - 1)});
    if (max_workers <= 1) {
        parallel_for_range(label, n, n_tasks_hint, seq_threshold, std::forward<F>(run_range));
        return;
    }
    const int chunk = (n + max_workers - 1) / max_workers;
    std::vector<std::thread> helpers;
    helpers.reserve(size_t(max_workers - 1));
    int unspawned_begin = n;
    for (int t = 1; t < max_workers; ++t) {
        const int begin = t * chunk;
        const int end = std::min(begin + chunk, n);
        if (begin >= end) break;
        try {
            helpers.emplace_back([&run_range, begin, end]() { run_range(begin, end); });
        } catch (const std::system_error &) {
            unspawned_begin = begin;
            break;
        }
    }
    run_range(0, std::min(chunk, n));
    if (unspawned_begin < n) {
        run_range(unspawned_begin, n);
    }
    for (std::thread &th : helpers) {
        if (th.joinable()) th.join();
    }
#else
    parallel_for_range(label, n, n_tasks_hint, seq_threshold, std::forward<F>(run_range));
#endif
}

} // namespace pk
