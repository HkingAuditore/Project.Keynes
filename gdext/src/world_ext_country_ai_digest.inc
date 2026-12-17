// Included inside anonymous namespace in world_ext_country_ai.cpp.
// Wire codec for PKAW 5 / CAD4 committed CountryAiEconomyDigest snapshots.

constexpr uint32_t PKAW_MAGIC = 0x57414b50u; // "PKAW"
constexpr uint32_t PKAW_VERSION = 5u;
constexpr uint32_t COUNTRY_AI_ECONOMY_DIGEST = 0x34444143u; // CAD4

uint64_t archive_checksum(const uint8_t *data, size_t length) {
    uint64_t hash = 14695981039346656037ull;
    for (size_t i = 0; i < length; ++i) hash = (hash ^ data[i]) * 1099511628211ull;
    return hash;
}

template<class IO, class Row>
bool country_ai_economy_fields(IO &io, Row &row) {
    return io.field(row.country_handle) && io.field(row.population) &&
        io.field(row.satisfaction_q16) && io.field(row.essentials_q16) &&
        io.field(row.tax_paid) && io.field(row.subsidy_received) &&
        io.field(row.income) && io.field(row.expense) &&
        io.field(row.family_count) && io.field(row.expeditions_active) &&
        io.field(row.ai_colonization_failures) && io.field(row.ai_colonization_started) &&
        io.field(row.carrying_k_eff) && io.field(row.carrying_k_geo) &&
        io.field(row.carrying_load_q16) && io.field(row.hungry_share_q16) &&
        io.field(row.research_market.observed) && io.field(row.research_market.markets) &&
        io.field(row.research_market.offered_daily) && io.field(row.research_market.stock) &&
        io.field(row.research_market.requested) && io.field(row.research_market.delivered) &&
        io.field(row.research_market.demand);
}

template<class IO, class Candidate>
bool country_ai_treasury_candidate_fields(IO &io, Candidate &row) {
    return io.field(row.country_handle) && io.field(row.cell) &&
        io.field(row.type_id) && io.field(row.cash_required) &&
        io.field(row.score) && io.field(row.is_food);
}

template<class IO, class Digest>
bool country_ai_economy_digest_fields(IO &io, Digest &digest) {
    if (!io.field(digest.revision) || !io.field(digest.commit_day) ||
        !io.rows(digest.rows, [](auto &codec, auto &row) {
            return country_ai_economy_fields(codec, row);
        })) return false;
    uint64_t last = 0;
    for (const auto &row : digest.rows) {
        if (row.country_handle <= last || !row.research_market.valid()) return false;
        last = row.country_handle;
    }
    if (!io.rows(digest.food_building_types, checkpoint_scalar) ||
        !io.rows(digest.cell_population, checkpoint_scalar) ||
        !io.rows(digest.district_facts, checkpoint_scalar) ||
        digest.district_facts.size() != digest.cell_population.size() ||
        !io.rows(digest.treasury_build_candidates, [](auto &codec, auto &row) {
            return country_ai_treasury_candidate_fields(codec, row);
        })) return false;
    if (digest.treasury_build_candidates.size() > 4096u) return false;
    uint64_t last_cand = 0;
    for (const auto &cand : digest.treasury_build_candidates) {
        if (!cand.valid() || cand.country_handle < last_cand) return false;
        last_cand = cand.country_handle;
    }
    return true;
}
