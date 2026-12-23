#pragma once

#include <cstdint>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace pk {

// Envoys and dated relations of the player's country, copied from Military's
// committed state. Narrative tells them; it never decides or signs.
struct NarrativeEnvoy {
    uint64_t proposal = 0, from = 0;
    int32_t kind = 0, war = -1;       // DiplomacyProposalKind
    bool defensive = false;           // call to arms
    int32_t opinion = 0;              // ours toward the sender
    int32_t goodwill = 0, penalty = 0;
    int64_t days = 0, amount = 0;
    uint64_t enemy = 0;               // call to arms
    std::vector<uint64_t> enemies;    // countries the sender is fighting
    std::vector<int32_t> terms;       // peace, (kind, a, b) triples
    std::vector<int64_t> term_amounts;
};
struct NarrativeDiplomacyNote {
    uint64_t id = 0, from = 0, to = 0;
    int32_t kind = 0, detail = 0;     // DiplomacyNoteKind
    int64_t value = 0;
};
struct NarrativeWarParties { int32_t id = -1, attacker = -1, defender = -1; };
struct NarrativeDiplomacyView {
    std::vector<NarrativeEnvoy> envoys;
    std::vector<NarrativeDiplomacyNote> notes;
    std::vector<std::pair<uint64_t, int64_t>> renewable; // partner, last day of the pact
    std::vector<NarrativeWarParties> wars;
    std::vector<std::string> names;                      // by country slot
    std::string name(int32_t slot) const {
        return slot >= 0 && size_t(slot) < names.size() && !names[slot].empty() ? names[slot] : std::string("他国");
    }
    std::string name_of(uint64_t handle) const { return name(int32_t(uint32_t(handle))); }
};
// A player's answer to a proposal, or a wish to renew a pact (proposal 0).
struct NarrativeDiplomacyReply {
    uint64_t proposal = 0, from = 0;
    int32_t kind = 0;
    int32_t answer = 0;               // 0 refuse, 1 accept, 2 lapsed
};

struct NarrativeCountryView {
    uint64_t handle = 0;
    int32_t slot = -1;
    int32_t capital = -1;
    int32_t era = 0;
    int64_t treasury_cash = 0;
    int64_t soldiers = 0, soldiers_in_armies = 0;
    int32_t war_count = 0;
    bool military_available = false;
    bool at_war = false;
    int64_t war_score = 0;
    int64_t war_losses = 0;
    std::string name;
    std::vector<int32_t> territory;
    std::vector<int32_t> wars;
    std::unordered_set<std::string> technologies;
    std::unordered_map<std::string, int64_t> treasury_goods;
    NarrativeDiplomacyView diplomacy;
};

struct NarrativeCellView {
    int32_t cell = -1;
    int32_t terrain = 2, landform = 4, vegetation = 0, cover = 0;
    int64_t population = 0;
    double temperature = 18.0, moisture = 0.5, elevation = 0.5;
    double snow = 0.0, precipitation = 0.0, current = 0.0, upwelling = 0.0;
    double vapor = 0.0, clouds = 0.0;
    bool river = false, coastal = false;
    double satisfaction = 0.65, neediest_satisfaction = 1.0;
    bool detailed = false;
    int64_t unemployment = 0, subsistence_shortfall = 0;
    uint64_t primary_cohort = 0;
    int64_t primary_cash = 0, buildings = 0;
    int32_t market_id = -1;
    bool has_local_merchant = false;
    std::string primary_profession, dominant_profession;
    std::unordered_map<std::string, int64_t> profession_population;
    std::string settlement;
    uint64_t family = 0;
    int32_t prestige = 0, prestige_q16 = 0, notables = 0, family_count = 0;
    int64_t family_population = 0, family_buildings = 0;
    std::string family_name;
    std::vector<std::string> family_trait_names;
    std::unordered_set<std::string> family_traits;
    std::vector<int32_t> nearby[2];

    std::unordered_map<std::string, int64_t> building_counts, market_stocks;
    std::unordered_map<std::string, double> market_prices, resources;
    std::string expensive_good;
    double max_price_ratio = 1.0;
    double price_ratio(const std::string &good) const {
        if (good.empty()) return max_price_ratio;
        const auto it = market_prices.find(good);
        return it == market_prices.end() ? 1.0 : it->second;
    }
    int64_t stock(const std::string &good) const {
        const auto it = market_stocks.find(good);
        return it == market_stocks.end() ? 0 : it->second;
    }
    int64_t denominator() const { return population > 0 ? population : 1; }
};

struct NarrativeUnrestRow {
    int32_t cell = -1, profession = -1, stage = 0, flags = 0, cooldown = 0;
};
struct NarrativeUnrestOdds {
    int32_t probability = 32768;
    int32_t cost_bp = 0;
};

struct NarrativeEconomyNotice {
    enum Kind { CONSTRUCTION, INFRASTRUCTURE, COLONIZATION, POPULATION };
    Kind kind;
    int32_t cell;
};

} // namespace pk
