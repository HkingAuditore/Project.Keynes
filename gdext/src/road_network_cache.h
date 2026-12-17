#pragma once

#include <memory>

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>

namespace pk {

struct RoadNetworkCacheState;

// Pure presentation-only native cross-hex road network planner & Ribbon Mesh baker.
// Consumes static WorldData terrain buffers + player-known settlement rows +
// observed market membership and visible land trade routes. Purely visual.
class NativeRoadNetworkCache : public godot::RefCounted {
    GDCLASS(NativeRoadNetworkCache, godot::RefCounted);

public:
    NativeRoadNetworkCache();
    ~NativeRoadNetworkCache() override;

    godot::Dictionary configure(const godot::Dictionary &config);
    godot::Dictionary update_settlements(const godot::PackedInt32Array &cells,
            const godot::PackedByteArray &tiers,
            const godot::PackedByteArray &eras,
            const godot::PackedInt32Array &anchors);
    godot::Dictionary update_trade_flows(const godot::PackedInt32Array &route_offsets,
            const godot::PackedInt32Array &route_cells,
            const godot::PackedByteArray &edge_modes);
    godot::Dictionary rebuild_if_dirty();
    godot::Dictionary diagnostics() const;
    void clear();

protected:
    static void _bind_methods();

private:
    std::unique_ptr<RoadNetworkCacheState> _state;
};

} // namespace pk
