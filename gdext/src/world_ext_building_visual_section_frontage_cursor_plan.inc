// Stable frontage lanes and their per-slot ordering.
//
// Each building use owns disjoint lanes so observing a new family or social
// band cannot move an already occupied cohort. Ordering is recomputed from the
// current slot without changing lane ownership.

struct FrontageCursor {
    int arm = 0;
    double side = 1.0;
    int row = 0;
    double lateral = 0.0;
    double t = 0.0;
    bool closed = false;
};

constexpr int kFrontageHouseLanes = 10;
constexpr int kFrontageOuterSectorStart = kFrontageHouseLanes;
constexpr int kFrontageVillaSectorStart = kFamilyCount;
constexpr int kFrontageShantySectorStart = kFrontageVillaSectorStart + 2;
constexpr int kFrontageOuterSectorCount = kFrontageShantySectorStart + 2;

void build_frontage_cursors(const std::vector<StreetArm> &arms,
        double plaza_r, double unit, std::vector<FrontageCursor> &cursors) {
    cursors.clear();
    if (arms.empty()) return;
    const int arm_count = int(arms.size());
    for (int lane = 0; lane < kFrontageHouseLanes; ++lane) {
        const int arm = (lane / 2) % arm_count;
        const double side = (lane & 1) == 0 ? 1.0 : -1.0;
        cursors.push_back(FrontageCursor{
                arm, side, 0, 0.0, plaza_r + 0.22 * unit, false});
    }
    for (int sector = 0; sector < kFrontageOuterSectorCount; ++sector) {
        const int arm = ((sector % 10) / 2) % arm_count;
        const double side = (sector & 1) == 0 ? 1.0 : -1.0;
        const int band = sector / 10;
        cursors.push_back(FrontageCursor{arm, side, 4, double(band - 1) * 2.8,
                plaza_r + 0.22 * unit, false});
    }
}

void order_frontage_cursors(const std::vector<FrontageCursor> &cursors,
        const std::vector<StreetArm> &arms, const SlotRequest &slot, bool wet,
        double water_ux, double water_uy, double inradius, double unit,
        std::vector<int> &order) {
    order.clear();
    if (cursors.empty() || arms.empty()) return;
    auto cursor_key = [&](int c) {
        const FrontageCursor &cursor = cursors[static_cast<size_t>(c)];
        double key = cursor.t + double(cursor.row) * 2.9 * unit;
        if (slot.founding_home()) {
            // Populate the two sides of the through street first.
            if (cursor.arm >= 2) key += 5.0 * unit;
            if (cursor.row > 0) key += inradius;
        }
        if (wet && cursor.arm >= 0 && static_cast<size_t>(cursor.arm) < arms.size()) {
            const StreetArm &arm = arms[static_cast<size_t>(cursor.arm)];
            const double along = arm.ux * water_ux + arm.uy * water_uy;
            key += (1.0 - along) * inradius;
        }
        return key;
    };
    int lane_begin = kFrontageHouseLanes;
    int lane_end = 0;
    if (slot.kind == kSlotHouse) {
        lane_begin = 0;
        lane_end = kFrontageHouseLanes;
    } else if (slot.kind == kSlotVilla) {
        lane_begin = kFrontageOuterSectorStart + kFrontageVillaSectorStart;
        lane_end = lane_begin + 2;
    } else if (slot.kind == kSlotShanty) {
        lane_begin = kFrontageOuterSectorStart + kFrontageShantySectorStart;
        lane_end = lane_begin + 2;
    } else {
        lane_begin = kFrontageOuterSectorStart +
                std::max(0, std::min(kFamilyCount - 1, slot.family));
        lane_end = lane_begin + 1;
    }
    lane_begin = std::max(0, lane_begin);
    lane_end = std::min(lane_end, int(cursors.size()));
    for (int c = lane_begin; c < lane_end; ++c) {
        if (!cursors[static_cast<size_t>(c)].closed) order.push_back(c);
    }
    std::sort(order.begin(), order.end(), [&](int a, int b) {
        const double ka = cursor_key(a);
        const double kb = cursor_key(b);
        return ka != kb ? ka < kb : a < b;
    });
}
