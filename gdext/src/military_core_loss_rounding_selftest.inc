// Exercise the shared lot allocator directly: no combat RNG, strength cache or
// Economy receipt can mask a correct total charged to the wrong unit type.
bool test_loss_rounding(const MilitaryTerrainInput &t, std::string &report) {
    constexpr uint64_t seed = 20261213;
    const int32_t post = cell_at(5, 5);
    const int32_t spare = cell_at(6, 5);
    constexpr auto kind = MILITARY_LOT_GARRISON;
    const auto check = [&](const std::string &label, int64_t first, int64_t second,
                           int64_t loss, int64_t left, int64_t right, bool reuse) -> bool {
        Sim sim;
        ST_CHECK(sim.init(t, seed), label + ": init");
        auto &core = sim.core;
        // In the tie case, allocate the lower index elsewhere, then recycle it
        // into the post AFTER the higher one. Visit order is not the tie-break.
        const auto low = core.lot_find_or_create(kind, reuse ? spare : post, 0, 0, 256);
        const auto high = core.lot_find_or_create(kind, post, 0, 1, 256);
        ST_CHECK(low >= 0 && high > low, label + ": distinct lot indices");
        core._lots.count[high] = second;
        if (reuse) {
            core._lots.count[low] = 1;
            ST_CHECK(core.lot_remove_casualties(kind, spare, 1) == 1 &&
                core.lot_find_or_create(kind, post, 0, 0, 256) == low && core._lot_cell_head[post] == low,
                label + ": recycled low index is the newest lot");
        }
        core._lots.count[low] = first;
        const auto bytes = core.encode();
        MilitaryCore cold;
        std::string error;
        ST_CHECK(!bytes.empty() && cold.configure(make_catalog(), seed, error) && cold.set_terrain(t, error) &&
            cold.restore(bytes.data(), bytes.size(), error), label + ": restore before loss " + error);
        const auto remove = [&](MilitaryCore &c) {
            const auto removed = c.lot_remove_casualties(kind, post, loss);
            return removed == loss && c._lots.count[low] == left && c._lots.count[high] == right &&
                bool(c._lots.active[low]) == (left > 0) && bool(c._lots.active[high]) == (right > 0) &&
                c.present_for_cell(post) == first + second - loss;
        };
        const bool direct_ok = remove(core);
        const bool cold_ok = remove(cold);
        ST_CHECK(direct_ok && cold_ok, label + ": expected survivors " + std::to_string(left) + "/" +
            std::to_string(right) + ", direct " + std::to_string(core._lots.count[low]) + "/" +
            std::to_string(core._lots.count[high]) + ", cold " + std::to_string(cold._lots.count[low]) +
            "/" + std::to_string(cold._lots.count[high]));
        ST_CHECK(core.encode() == cold.encode() && core.state_hash() == cold.state_hash(),
            label + ": identical continuation after loss");
        return true;
    };
    if (!check("loss rounding 1+9", 1, 9, 1, 1, 8, false)) return false;
    if (!check("loss rounding tie by index", 1, 1, 1, 0, 1, true)) return false;
    // With N = 2^60, shares are N/2 - 1 + 1/(2N) and N/2 - 1/(2N).
    // The products exceed 64 bits and double cannot distinguish N-1 from N+1.
    constexpr int64_t n = int64_t{1} << 60;
    return check("loss rounding wide product", n - 1, n + 1, n - 1, n / 2, n / 2 + 1, false);
}
