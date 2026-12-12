// Read only the pinned military frame. Internal engagement.attacker_slot names
// an army, whereas the defender and all public UI slots name countries.
namespace {
int32_t engagement_attacker_country(const MilitaryCore &core, const MilitaryEngagement &e) {
    const auto &armies = core.armies();
    const size_t index = static_cast<size_t>(e.attacker_slot);
    return index < armies.active.size() && armies.active[index] ? armies.owner_slot[index] : -1;
}

uint64_t contact_pair(int32_t a, int32_t b) {
    return (static_cast<uint64_t>(std::min(a, b)) << 32) | static_cast<uint32_t>(std::max(a, b));
}

// The map consumes both directions; the country view consumes one row per
// physical contact and excludes other wars. Index engagements once, never
// scan the whole engagement store for each edge.
void publish_military_contacts(const MilitaryCore &core, Dictionary &out, int32_t country = -1) {
    const auto &neighbors = core.terrain().neighbors;
    const auto &owners = core.last_digest().cell_owner_slot;
    auto controller = [&](int32_t cell) -> int32_t {
        const int32_t control = core.controller_of(cell);
        if (control >= 0) return control;
        return static_cast<size_t>(cell) < owners.size() ? owners[cell] : -1;
    };
    std::unordered_map<uint64_t, uint8_t> by_pair;
    Array rows;
    for (const auto &e : core.engagements()) {
        if (!e.active) continue;
        const int32_t attacker = engagement_attacker_country(core, e);
        if (country >= 0 && country != attacker && country != e.defender_slot) continue;
        const int64_t q = std::clamp<int64_t>(e.progress_q16, 0, MILITARY_Q);
        by_pair.emplace(contact_pair(e.cell_a, e.cell_b), static_cast<uint8_t>(q * 254 / MILITARY_Q));
        if (country < 0) continue;
        Dictionary row;
        row["cell_a"] = e.cell_a;
        row["cell_b"] = e.cell_b;
        row["war_id"] = e.war_id;
        row["attacker_slot"] = attacker;
        row["defender_slot"] = e.defender_slot;
        row["progress_q16"] = q;
        row["start_day"] = e.start_day;
        row["battle"] = e.days_since_battle == 0;
        rows.push_back(row);
    }
    PackedInt32Array keys, wars;
    PackedByteArray progress;
    const auto &edges = core.front_edges();
    keys.resize(edges.size());
    progress.resize(edges.size());
    if (country >= 0) wars.resize(edges.size());
    int64_t n = 0;
    for (uint32_t key : edges) {
        if (key >= neighbors.size()) continue;
        const int32_t a = static_cast<int32_t>(key / 6), b = neighbors[key];
        if (b < 0 || b == a) continue;
        if (country >= 0) {
            if (a > b) continue;
            const int32_t left = controller(a), right = controller(b);
            if (left != country && right != country) continue;
            const int32_t war = core.war_between(left, right);
            if (war < 0) continue;
            wars[n] = war;
        }
        const auto it = by_pair.find(contact_pair(a, b));
        keys[n] = static_cast<int32_t>(key);
        progress[n] = it == by_pair.end() ? 255 : it->second;
        ++n;
    }
    keys.resize(n);
    progress.resize(n);
    if (country < 0) {
        out["front_edges"] = keys;
        out["front_progress"] = progress;
    } else {
        wars.resize(n);
        out["front_edge_keys"] = keys;
        out["front_edge_progress"] = progress;
        out["front_edge_wars"] = wars;
        out["engagements"] = rows;
    }
}
} // namespace
