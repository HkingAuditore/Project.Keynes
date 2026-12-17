std::vector<int32_t> MilitaryCore::ring_cells(int32_t center, int32_t radius) const {
    std::vector<int32_t> out;
    if (center < 0 || center >= _terrain.cell_count) return out;
    if (radius <= 0) {
        out.push_back(center);
        return out;
    }
    static thread_local std::vector<int32_t> frontier;
    static thread_local std::vector<int32_t> next;
    static thread_local std::vector<int32_t> dist;
    dist.assign((size_t)_terrain.cell_count, -1);
    frontier.clear();
    frontier.push_back(center);
    dist[(size_t)center] = 0;
    out.push_back(center);
    for (int32_t r = 0; r < radius; ++r) {
        next.clear();
        for (int32_t cell : frontier) {
            const int32_t base = cell * 6;
            for (int32_t d = 0; d < 6; ++d) {
                const int32_t nb = _terrain.neighbors[(size_t)(base + d)];
                if (nb < 0 || nb >= _terrain.cell_count) continue;
                if (dist[(size_t)nb] >= 0) continue;
                dist[(size_t)nb] = r + 1;
                next.push_back(nb);
                out.push_back(nb);
            }
        }
        frontier.swap(next);
        if (frontier.empty()) break;
    }
    std::sort(out.begin(), out.end());
    return out;
}
