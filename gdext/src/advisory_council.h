#pragma once

#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/variant/string.hpp>
#include <cstdint>

namespace pk {

// Executor-owned. The host serializes archive operations and publishes only copies.
class AdvisoryCouncil {
    using Dict = godot::Dictionary;
    using Array = godot::Array;
    using String = godot::String;
    int64_t country = 0, day = -1, length = 365, next = 1, serial = 0;
    int64_t last_fiscal_day = -1, last_interval = 0, era = -1;
    bool politics = false, diplomacy = false, military = false;
    Array records, summaries, pending, advisors;
    Dict facts, publication;
    Dict create(const String &kind, const String &status, int64_t sequence = 0,
                int64_t cell = -1, int64_t subject = 0, bool major = false);
    void change(Dict row, const String &status, bool open = false);
    void expedition(const Dict &event);
    void apply_orders();
    void audit(const Dict &frame);
    void audit_budget(const Dict &sample);
    void audit_forces(const Dict &forces);
    void rotate_offices(const Dict &frame);
    Dict current_handler(const Dict &row, const Dict &offices) const;
    void compile_years(Dict &result, const Array &published) const;
    static void tally(Dict &bucket, const Dict &row);
    void build_options(Dict &item) const;
    void archive();
    void project();
    Dict speaker(const String &area, int64_t type = -1) const;
public:
    void observe(const Dict &request);
    void commit(int64_t owner, int64_t date, int64_t year_days,
                const Dict &frame, const Array &missions, const Array &construction);
    bool keep(int64_t id);
    Dict capture() const;
    bool restore(const Dict &input, int64_t owner);
    Dict snapshot() const { return publication.duplicate(true); }
    // RuntimeDisplayBatch holds this immutable frame until a UI consumer copies it.
    Dict published_frame() const { return publication; }
    godot::PackedInt32Array observed_cells() const;
};

godot::Dictionary run_council_tests();
} // namespace pk
