#pragma once

namespace pk {

class NativeEconomyRuntime;

// The derived pass runs after capture_country_epoch and before epoch activation.
// Bind only its technology queries to the captured rows, on each executing thread.
// This does not enable unrelated active-epoch caches or change recursive traversal.
class DerivedTechnologyScope {
    inline static thread_local const NativeEconomyRuntime *current = nullptr;
    const NativeEconomyRuntime *previous;

public:
    explicit DerivedTechnologyScope(const NativeEconomyRuntime &runtime) : previous(current) {
        current = &runtime;
    }
    ~DerivedTechnologyScope() { current = previous; }
    DerivedTechnologyScope(const DerivedTechnologyScope &) = delete;
    DerivedTechnologyScope &operator=(const DerivedTechnologyScope &) = delete;

    static bool owns(const NativeEconomyRuntime &runtime) { return current == &runtime; }
};

} // namespace pk
