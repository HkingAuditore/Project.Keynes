// 复刻 _allocate_ranked_deposit_budget()：按适宜度相对值把预算摊到候选格。
// `ranks` 是 ranked[] 里按 suit 降序排好的名次列表。
void allocate_ranked_budget(float *arr, const std::vector<RankedCell> &ranked,
        const std::vector<int32_t> &ranks, double budget, double minimum_reserve,
        double richness_exponent) {
    const int count = int(ranks.size());
    if (count <= 0 || budget <= 0.0) {
        return;
    }
    const double remaining =
            std::max(budget - minimum_reserve * double(count), 0.0);
    const double best_suit = ranked[size_t(ranks[0])].suit;
    const double cutoff_suit = ranked[size_t(ranks[size_t(count - 1)])].suit;
    const double suit_span = std::max(best_suit - cutoff_suit, 0.000001);

    std::vector<double> weights(size_t(count), 0.0);
    double weight_sum = 0.0;
    for (int rank = 0; rank < count; ++rank) {
        const double relative = clampd(
                (ranked[size_t(ranks[size_t(rank)])].suit - cutoff_suit) / suit_span,
                0.0, 1.0);
        const double weight = simulation_math::pow(std::max(relative, 0.001), richness_exponent);
        weights[size_t(rank)] = weight;
        weight_sum += weight;
    }
    for (int rank = 0; rank < count; ++rank) {
        const int32_t cell = ranked[size_t(ranks[size_t(rank)])].cell;
        const double enrichment = weight_sum > 0.0
                ? remaining * weights[size_t(rank)] / weight_sum
                : remaining / double(count);
        arr[cell] = float(minimum_reserve + enrichment);
    }
}

// 复刻 _select_micro_deposit_cells()：核心富集区之外，间一格距离挑小微矿点。
// 输出的是 ranked[] 的名次（不是 cell id），便于复用 allocate_ranked_budget。
void select_micro_cells(const std::vector<RankedCell> &ranked, int core_count,
        int micro_count, const int32_t *neighbors, bool have_neighbors, int n,
        std::vector<int32_t> &out_ranks) {
    out_ranks.clear();
    if (micro_count <= 0 || core_count >= int(ranked.size())) {
        return;
    }
    std::vector<char> occupied(size_t(n), 0);
    std::vector<char> selected(size_t(n), 0);
    for (int rank = 0; rank < std::min<int>(core_count, int(ranked.size())); ++rank) {
        occupied[size_t(ranked[size_t(rank)].cell)] = 1;
    }
    out_ranks.reserve(size_t(micro_count));
    for (int rank = core_count; rank < int(ranked.size()); ++rank) {
        if (int(out_ranks.size()) >= micro_count) break;
        const int32_t cell = ranked[size_t(rank)].cell;
        bool touches_deposit = false;
        if (have_neighbors) {
            for (int dir = 0; dir < 6; ++dir) {
                const int32_t neighbour = neighbors[size_t(cell) * 6 + size_t(dir)];
                if (neighbour >= 0 && neighbour < n && occupied[size_t(neighbour)]) {
                    touches_deposit = true;
                    break;
                }
            }
        }
        if (touches_deposit) continue;
        out_ranks.push_back(int32_t(rank));
        selected[size_t(cell)] = 1;
        occupied[size_t(cell)] = 1;
    }
    for (int rank = core_count; rank < int(ranked.size()); ++rank) {
        if (int(out_ranks.size()) >= micro_count) break;
        const int32_t cell = ranked[size_t(rank)].cell;
        if (selected[size_t(cell)]) continue;
        out_ranks.push_back(int32_t(rank));
        selected[size_t(cell)] = 1;
    }
}
