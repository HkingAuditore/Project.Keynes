#include "runtime_narrative_context.h"
#include "economy_cost_probe.h"
#include "economy_runtime.h"
#include "pk_log.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <limits>

namespace pk {
using namespace godot;

namespace {

constexpr int64_t kMobQ16 = 65536;
// 0.50: below this a profession starts accumulating organization.
constexpr int64_t kMobThetaLowQ16 = 32768;
// 0.15: at or below this EMA satisfaction, grievance saturates at 100%.
constexpr int64_t kMobThetaCriticalQ16 = 9830;
// Stage gates on organization (0 / 30% / 45% / 62% / 78%), then on combined power.
constexpr int64_t kMobStageGate[5] = {0, 19661, 29491, 40632, 51118};
constexpr int64_t kMobTierGate[5] = {0, 16384, 24904, 35389, 45875};
constexpr int64_t kMobBaseHazardQ16 = 6554;      // 10% per epoch at full severity
constexpr int64_t kMobMaxHazardQ16 = 3277;       // 5% cap
constexpr int64_t kMobTauUpDays = 180;
constexpr int64_t kMobTauDownDays = 35;
constexpr int64_t kMobTraumaTauDays = 180;
constexpr int64_t kMobDeescalateHysteresisQ16 = 3277; // 5% hysteresis below stage gate
constexpr int64_t kMobDeescalateDelayDays = 10;
constexpr int64_t kMobEmaTauDays = 12;
constexpr int64_t kMobStageDelayDays[5] = {0, 14, 12, 10, 0};
constexpr int64_t kMobStallDelayDays = 10;
constexpr int64_t kMobPreviousReviewDelayDays = 240;
constexpr int64_t kMobChainCooldownDays = 240;
constexpr int64_t kMobDormantMobQ16 = 656; // 1%
constexpr int64_t kMobPlayerFlag = 1;
constexpr int64_t kMobCapitalFlag = 2;

uint64_t mob_mix64(uint64_t x) {
    x += 0x9e3779b97f4a7c15ull;
    x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9ull;
    x = (x ^ (x >> 27)) * 0x94d049bb133111ebull;
    return x ^ (x >> 31);
}

uint64_t mob_hash64(int64_t day, int32_t cell, int32_t profession,
                    int32_t stage, uint64_t salt) {
    uint64_t h = 0x243f6a8885a308d3ull;
    h = mob_mix64(h ^ static_cast<uint64_t>(day));
    h = mob_mix64(h ^ (static_cast<uint64_t>(static_cast<uint32_t>(cell)) << 32 |
                       static_cast<uint32_t>(profession)));
    h = mob_mix64(h ^ static_cast<uint64_t>(static_cast<uint32_t>(stage)));
    h = mob_mix64(h ^ salt);
    return h;
}

int32_t profession_floor_for_id(const std::string &id) {
    // Q16 floors: the peacetime organizing capacity of a profession. These are
    // deliberately content constants, not simulation state; a later profile
    // knob can replace them without changing the row layout.
    if (id == "soldier") return 13107; // 0.20
    if (id == "merchant") return 7864;  // 0.12
    if (id == "artisan" || id == "apprentice")
        return 5243; // 0.08
    if (id == "miner" || id == "industrial_worker")
        return 6554; // 0.10
    if (id == "scholar" || id == "researcher" || id == "engineer")
        return 3932; // 0.06
    if (id == "serf" || id == "unemployed")
        return 1311; // 0.02
    if (id == "farmer" || id == "subsistence_farmer" ||
        id == "tenant_farmer" || id == "forager" ||
        id == "agricultural_worker")
        return 1966; // 0.03
    return 3277;     // 0.05 default
}

int32_t profession_political_weight_for_id(const std::string &id) {
    if (id == "soldier") return 85197;                   // 1.30
    if (id == "merchant" || id == "industrialist" ||
        id == "landlord")
        return 78643;                                    // 1.20
    if (id == "serf")
        return 45875;                                    // 0.70
    return 65536;
}

inline int64_t mob_clamp_q16(int64_t value) {
    return std::clamp<int64_t>(value, 0, kMobQ16 - 1);
}

bool mobilization_capital(const StratumMobilizationRow &row, const std::vector<int32_t> &capitals) {
    return (row.flags & kMobCapitalFlag) != 0 ||
        (row.owner_slot >= 0 && size_t(row.owner_slot) < capitals.size() && capitals[row.owner_slot] == row.cell);
}

} // namespace

void NativeEconomyRuntime::ensure_mobilization_profession_config() {
    const std::vector<std::string> &ids = profession_ids();
    if (_profession_mobilization_config_ready.size() == ids.size()) return;
    _profession_mobilization_floor_q16.resize(ids.size());
    _profession_political_weight_q16.resize(ids.size());
    for (size_t i = 0; i < ids.size(); ++i) {
        _profession_mobilization_floor_q16[i] =
            static_cast<uint16_t>(profession_floor_for_id(ids[i]));
        _profession_political_weight_q16[i] = profession_political_weight_for_id(ids[i]);
    }
    _profession_mobilization_config_ready.assign(ids.size(), 1);
}

int32_t NativeEconomyRuntime::set_military_cell_garrison(
        const std::vector<int32_t> &cells, const std::vector<int32_t> &heads) {
    const size_t count = std::min(cells.size(), heads.size());
    const int32_t cell_count = _cell_count.get();
    if (cell_count <= 0) return 0;
    if (_cell_garrison_heads.size() != static_cast<size_t>(cell_count)) {
        _cell_garrison_heads.assign(static_cast<size_t>(cell_count), 0);
        _cell_garrison_present.assign(static_cast<size_t>(cell_count), 0);
    }
    // Each publication replaces the previous day's garrison headcounts.
    for (size_t cell = 0; cell < _cell_garrison_present.size(); ++cell) {
        if (_cell_garrison_present[cell] == 0) continue;
        _cell_garrison_heads[cell] = 0;
        _cell_garrison_present[cell] = 0;
    }
    int32_t written = 0;
    for (size_t i = 0; i < count; ++i) {
        const int32_t cell = cells[i];
        if (cell < 0 || cell >= cell_count) continue;
        _cell_garrison_heads[static_cast<size_t>(cell)] = std::max(0, heads[i]);
        _cell_garrison_present[static_cast<size_t>(cell)] = 1;
        ++written;
    }
    return written;
}

void NativeEconomyRuntime::reset_stratum_mobilization() {
    _stratum_mobilization.clear(_cell_count.get());
    _profession_mobilization_floor_q16.clear();
    _profession_political_weight_q16.clear();
    _profession_mobilization_config_ready.clear();
    _cell_garrison_heads.clear();
    _cell_garrison_present.clear();
}

void NativeEconomyRuntime::advance_cell_mobilization(
        int32_t cell, int32_t country, int64_t cell_population,
        int64_t cell_satisfaction, const std::vector<int32_t> &touched,
        const std::vector<int64_t> &profession_population,
        const std::vector<int64_t> &profession_satisfaction) {
    const int32_t cell_count = _cell_count.get();
    if (cell < 0 || cell >= cell_count || country < 0 || cell_population <= 0)
        return;
    ensure_mobilization_profession_config();
    if (_stratum_mobilization.cell_offsets.size() !=
        static_cast<size_t>(cell_count) + 1u) {
        _stratum_mobilization.clear(cell_count);
    }
    const int32_t dt = cell_elapsed_days(cell);
    if (dt <= 0) return;
    const int64_t day = _current_day.get();
    const bool is_player_country = country == _epoch_player_country_slot;
    const bool is_capital =
        country < static_cast<int32_t>(_epoch_country_capital_cells.size()) &&
        _epoch_country_capital_cells[static_cast<size_t>(country)] == cell;
    const int64_t ema_alpha = std::min<int64_t>(
        kMobQ16, static_cast<int64_t>(dt) * kMobQ16 / kMobEmaTauDays);

    for (const int32_t profession : touched) {
        if (profession < 0 ||
            profession >= static_cast<int32_t>(profession_population.size()) ||
            profession >= static_cast<int32_t>(profession_satisfaction.size()))
            continue;
        const int64_t people = profession_population[static_cast<size_t>(profession)];
        if (people <= 0 || people > cell_population) continue;
        const int64_t satisfaction = std::clamp<int64_t>(
            profession_satisfaction[static_cast<size_t>(profession)] / people,
            0, kMobQ16 - 1);
        const int64_t share = people * kMobQ16 / cell_population;
        const int64_t other_people = cell_population - people;
        const int64_t other_satisfaction = other_people > 0
            ? std::clamp<int64_t>((cell_satisfaction -
                   profession_satisfaction[static_cast<size_t>(profession)]) /
                       other_people, 0, kMobQ16 - 1)
            : satisfaction;

        int32_t row_index = _stratum_mobilization.find(cell, profession);
        if (row_index < 0) {
            // A peaceful profession does not get a row at all. This is the
            // performance contract: only aggrieved cells grow the table.
            if (satisfaction >= kMobThetaLowQ16) continue;
            row_index = _stratum_mobilization.ensure(cell, profession, cell_count);
            if (row_index < 0) continue;
            StratumMobilizationRow &created =
                _stratum_mobilization.rows[static_cast<size_t>(row_index)];
            created.owner_slot = country;
            created.satisfaction_ema_q16 = static_cast<uint16_t>(satisfaction);
            created.mobilization_q16 = 0;
        }
        StratumMobilizationRow &row =
            _stratum_mobilization.rows[static_cast<size_t>(row_index)];
        if (row.owner_slot != country) {
            // Territory changed hands: the local organization is not portable.
            row.owner_slot = country;
            row.mobilization_q16 = 0;
            row.stage = 0;
            row.next_check_day = 0;
            row.cooldown_until_day = static_cast<int32_t>(day + 90);
            row.trauma_q16 = 0;
            row.satisfaction_ema_q16 = static_cast<uint16_t>(satisfaction);
        }
        int64_t ema = row.satisfaction_ema_q16;
        ema += (satisfaction - ema) * ema_alpha / kMobQ16;
        ema = mob_clamp_q16(ema);
        row.satisfaction_ema_q16 = static_cast<uint16_t>(ema);
        row.share_q16 = static_cast<uint16_t>(std::clamp<int64_t>(share, 0, kMobQ16 - 1));
        row.local_sat_q16 = static_cast<uint16_t>(
            std::clamp<int64_t>(other_satisfaction, 0, kMobQ16 - 1));

        int64_t grievance = 0;
        if (ema < kMobThetaLowQ16) {
            if (ema <= kMobThetaCriticalQ16) {
                grievance = kMobQ16;
            } else {
                grievance = (kMobThetaLowQ16 - ema) * kMobQ16 /
                    (kMobThetaLowQ16 - kMobThetaCriticalQ16);
            }
        }
        int64_t trauma = row.trauma_q16;
        if (trauma > 0) {
            // Decay at least 1 Q16 unit per update so integer rounding never
            // leaves a permanent nonzero tail.
            const int64_t trauma_decay = std::max<int64_t>(
                1, trauma * dt / kMobTraumaTauDays);
            trauma = std::max<int64_t>(0, trauma - trauma_decay);
            row.trauma_q16 = static_cast<uint16_t>(trauma);
        }
        const int64_t floor = profession >= static_cast<int32_t>(
                _profession_mobilization_floor_q16.size())
            ? 3277
            : _profession_mobilization_floor_q16[static_cast<size_t>(profession)];
        const int64_t influence = std::min<int64_t>(kMobQ16, share * 4);
        int64_t capacity = floor +
            (kMobQ16 - floor) * grievance / kMobQ16 *
                (49152 + 22938 * influence / kMobQ16) / kMobQ16;
        capacity += trauma / 2;
        capacity = mob_clamp_q16(capacity);

        int64_t mobilization = row.mobilization_q16;
        const int64_t tau = capacity >= mobilization ? kMobTauUpDays : kMobTauDownDays;
        const int64_t delta = (capacity - mobilization) * dt / tau;
        // 满额目标的最后一段仍须增长，否则整数截断会让叛乱门槛一直差一点。
        mobilization += capacity == kMobQ16 - 1 && mobilization < capacity
            ? std::max<int64_t>(1, delta) : delta;
        mobilization = mob_clamp_q16(mobilization);
        row.mobilization_q16 = static_cast<uint16_t>(mobilization);

        // Combined impact: organization plus how much of the cell is aggrieved.
        int64_t power = mobilization *
            (36045 + 29491 * influence / kMobQ16) / kMobQ16;
        power += 13107 * (kMobQ16 - row.local_sat_q16) / kMobQ16;
        power = std::clamp<int64_t>(power, 0, kMobQ16 - 1);

        const int32_t previous_stage = row.stage;
        int32_t stage = row.stage;
        if (stage > 0 && stage < 4 && row.next_check_day > day + kMobStallDelayDays &&
            row.last_event_day >= 0 &&
            row.last_event_day >= row.cooldown_until_day &&
            static_cast<int64_t>(row.next_check_day) - row.last_event_day ==
                kMobPreviousReviewDelayDays) {
            // 旧调试构建没有区分首次升阶复查和失败复查，统一恢复该阶的正常日期。
            row.next_check_day = static_cast<int32_t>(
                row.last_event_day + kMobStageDelayDays[stage]);
        }
        bool escalated = false;
        if (stage == 0) {
            if (mobilization >= kMobStageGate[1] &&
                day >= row.cooldown_until_day) {
                const int64_t severity =
                    (mobilization - kMobStageGate[1]) * kMobQ16 /
                    (kMobQ16 - kMobStageGate[1]);
                int64_t hazard = kMobBaseHazardQ16 * severity / kMobQ16;
                const int64_t weight = profession < static_cast<int32_t>(
                        _profession_political_weight_q16.size())
                    ? _profession_political_weight_q16[static_cast<size_t>(profession)]
                    : kMobQ16;
                hazard = hazard * std::min<int64_t>(kMobQ16 * 2, share * 4) /
                    kMobQ16;
                hazard = hazard * weight / kMobQ16;
                hazard = hazard *
                    (39322 + 26214 * (kMobQ16 - row.local_sat_q16) / kMobQ16) /
                    kMobQ16;
                hazard = std::min<int64_t>(kMobMaxHazardQ16, hazard * dt);
                if (hazard > 0 &&
                    static_cast<int64_t>(mob_hash64(day, cell, profession, 0,
                        0x5354524154554dULL) % kMobQ16) < hazard) {
                    stage = 1;
                    row.last_event_day = static_cast<int32_t>(day);
                    row.next_check_day =
                        static_cast<int32_t>(day + kMobStageDelayDays[1]);
                    escalated = true;
                }
            }
        } else if (day >= row.next_check_day && day >= row.cooldown_until_day) {
            if (stage < (is_capital ? 3 : 4) && mobilization >= kMobStageGate[stage + 1] &&
                power >= kMobTierGate[stage + 1]) {
                ++stage;
                row.last_event_day = static_cast<int32_t>(day);
                row.next_check_day = static_cast<int32_t>(day + kMobStageDelayDays[stage]);
                escalated = true;
            } else {
                row.next_check_day = static_cast<int32_t>(day + kMobStallDelayDays);
            }
        }
        // Natural de-escalation: once organization drops below the stage gate
        // minus hysteresis (and grievance has cleared for stage 1 / stage 4),
        // step down one stage at a time without waiting for a narrative offer
        // or post-intervention cooldown. Pending independence stays locked.
        if (!escalated && stage > 0 && (row.flags & 8) == 0) {
            const bool deescalate_ready = row.last_event_day < 0 ||
                day - row.last_event_day >= kMobDeescalateDelayDays;
            const int64_t down_gate =
                kMobStageGate[stage] - kMobDeescalateHysteresisQ16;
            const bool sat_settled = (stage != 1 && stage != 4) ||
                ema >= kMobThetaLowQ16;
            if (deescalate_ready && mobilization <= down_gate && sat_settled) {
                --stage;
                row.last_event_day = static_cast<int32_t>(day);
                row.next_check_day = stage > 0
                    ? static_cast<int32_t>(day + kMobDeescalateDelayDays)
                    : 0;
            }
        }
        // The capital is a political anchor: it can be blockaded and protested,
        // but it never becomes an independence event.
        if (is_capital && stage > 3) stage = 3;
        // AI countries resolve their own stage escalation immediately: no popup,
        // just a deterministic repression/ignore decision. Natural de-escalation
        // must not trigger repression.
        bool ai_resolved = false;
        if (!is_player_country && stage > previous_stage) {
            row.stage = static_cast<uint8_t>(stage);
            row.mobilization_q16 = static_cast<uint16_t>(mobilization);
            const int32_t before_action_stage = row.stage;
            const uint8_t before_action_flags = row.flags;
            const bool has_garrison =
                cell >= 0 && static_cast<size_t>(cell) < _cell_garrison_heads.size() &&
                _cell_garrison_heads[static_cast<size_t>(cell)] > 0;
            const int32_t ai_action = has_garrison ? 2 : 3;
            const bool ai_success = has_garrison &&
                (mob_hash64(day, cell, profession, stage,
                            0x41495245534f4c56ULL) % 2) == 0;
            apply_mobilization_result(cell, profession, ai_action, ai_success);
            stage = row.stage;
            mobilization = row.mobilization_q16;
            ai_resolved = stage != before_action_stage ||
                (row.flags & 8) != (before_action_flags & 8);
        }
        uint8_t pending_independence = row.flags & 8;
        // Fallback for a save taken after the narrative cancelled a last-city
        // independence but before its transient clear reached the economy: a
        // country down to its final territory never keeps the bit.
        if (pending_independence != 0 && (is_capital || country_cell_count(country) <= 1))
            pending_independence = 0;
        row.stage = static_cast<uint8_t>(stage);
        row.mobilization_q16 = static_cast<uint16_t>(mobilization);
        row.flags = static_cast<uint8_t>(
            (is_player_country ? kMobPlayerFlag : 0) |
            (is_capital ? kMobCapitalFlag : 0) |
            pending_independence);
        if (stage != previous_stage && !ai_resolved) {
            CommittedGameplayFact fact;
            fact.kind = GAMEPLAY_FACT_STRATUM_MOBILIZATION;
            fact.cell = cell;
            fact.entity_id = static_cast<int32_t>(std::clamp<int64_t>(
                people, 0, std::numeric_limits<int32_t>::max()));
            fact.value = static_cast<int64_t>(row.mobilization_q16);
            fact.payload = {stage, previous_stage, profession, country};
            fact.flags = static_cast<int32_t>(
                (is_player_country ? kMobPlayerFlag : 0) |
                (is_capital ? kMobCapitalFlag : 0) |
                pending_independence);
            _staging_gameplay_facts.push_back(fact);
        }
        // Dormant row cleanup: no chain, no pending independence, not in
        // cooldown, trauma faded, and organization settled near this
        // profession's peacetime floor (which can exceed 1%, e.g. merchants 12%).
        const int64_t dormant_mob =
            std::max<int64_t>(kMobDormantMobQ16, floor + kMobDormantMobQ16);
        if (stage == 0 && (row.flags & 8) == 0 &&
            day >= row.cooldown_until_day &&
            row.trauma_q16 == 0 &&
            row.mobilization_q16 <= dormant_mob &&
            row.satisfaction_ema_q16 >= kMobThetaLowQ16) {
            _stratum_mobilization.erase_at(row_index, cell_count);
        }
    }
    // Orphan row cleanup: if a profession no longer has any population in this
    // cell, remove its mobilization row so vanished strata cannot keep map or
    // HUD alerts alive. Rows with pending independence (flags & 8) stay until
    // the independence service clears them.
    if (_stratum_mobilization.cell_offsets.size() ==
        static_cast<size_t>(cell_count) + 1u) {
        const int32_t begin =
            _stratum_mobilization.cell_offsets[static_cast<size_t>(cell)];
        const int32_t end =
            _stratum_mobilization.cell_offsets[static_cast<size_t>(cell) + 1u];
        for (int32_t i = end - 1; i >= begin; --i) {
            const StratumMobilizationRow &row =
                _stratum_mobilization.rows[static_cast<size_t>(i)];
            if ((row.flags & 8) != 0) continue;
            const int32_t profession = static_cast<int32_t>(row.profession);
            bool present = false;
            for (const int32_t touched_prof : touched) {
                if (touched_prof != profession) continue;
                if (profession >= 0 &&
                    profession < static_cast<int32_t>(profession_population.size()) &&
                    profession_population[static_cast<size_t>(profession)] > 0 &&
                    profession_population[static_cast<size_t>(profession)] <= cell_population) {
                    present = true;
                }
                break;
            }
            if (!present) _stratum_mobilization.erase_at(i, cell_count);
        }
    }
}

void NativeEconomyRuntime::prune_inactive_cell_mobilization() {
    const int32_t cell_count = _cell_count.get();
    if (cell_count <= 0 || _stratum_mobilization.rows.empty()) return;
    const bool has_committed =
        _committed_cells.size() == static_cast<size_t>(cell_count);
    bool erased = false;
    auto &rows = _stratum_mobilization.rows;
    for (size_t i = rows.size(); i > 0; --i) {
        const StratumMobilizationRow &row = rows[i - 1u];
        if ((row.flags & 8) != 0) continue;
        const int32_t cell = row.cell;
        bool active = cell >= 0 && cell < cell_count &&
            cell < static_cast<int32_t>(_epoch_cell_country.size());
        if (active && has_committed &&
            _committed_cells[static_cast<size_t>(cell)].population <= 0) {
            active = false;
        }
        if (active) {
            const int32_t country =
                _epoch_cell_country[static_cast<size_t>(cell)];
            if (country < 0 || country >= _epoch_country_count ||
                _epoch_country_handles[static_cast<size_t>(country)] == 0) {
                active = false;
            }
        }
        if (!active) {
            rows.erase(rows.begin() + static_cast<std::ptrdiff_t>(i - 1u));
            erased = true;
        }
    }
    if (erased) _stratum_mobilization.rebuild_offsets(cell_count);
}

#include "economy_runtime_stratum_mobilization_queries.inc"

Dictionary NativeEconomyRuntime::resolve_player_mobilization(
        const Dictionary &choice) {
    Dictionary out;
    auto reject = [&](const char *code) {
        out["ok"] = false;
        out["code"] = code;
        return out;
    };
    if (!_bootstrapped || _fatal || _save.active || _restore.active || epoch_active())
        return reject("economy_busy_retry");
    const int32_t cell = choice.get("cell", -1);
    const int32_t profession = choice.get("profession", -1);
    const int32_t stage = choice.get("stage", 0);
    const int32_t action = choice.get("action", -1);
    const int64_t owner = choice.get("owner_handle", int64_t{0});
    const bool success = choice.get("success", false);
    if (cell < 0 || cell >= _cell_count.get() || stage < 1 || stage > 4 ||
        action < 0 || action > 5 || (action == 5 && !success))
        return reject("mobilization_choice_invalid");
    const int32_t row_index = _stratum_mobilization.find(cell, profession);
    if (row_index < 0 || owner == 0 || _country_runtime == nullptr ||
        country_reads().country_handle_for_cell(cell) != owner)
        return reject("mobilization_choice_stale");
    const auto &row = _stratum_mobilization.rows[static_cast<size_t>(row_index)];
    if (row.stage != stage || (row.flags & 8) != 0 ||
        (action == 5 && (row.flags & kMobCapitalFlag) != 0))
        return reject("mobilization_choice_stale");

    Command payment;
    const int64_t amount = choice.get("cash", int64_t{0});
    if (amount > 0) {
        const int64_t recipient = choice.get("cohort_handle", int64_t{0});
        const int64_t day = choice.get("effective_day", int64_t{-1});
        const int64_t sequence = choice.get("sequence", int64_t{-1});
        int32_t slot = -1;
        if ((action != 0 && action != 1) || day < 0 || sequence < 0)
            return reject("mobilization_payment_invalid");
        const auto &pop = population_store();
        if (!pop.valid_handle(static_cast<uint64_t>(recipient), slot) ||
            pop.population[slot] <= 0 || pop.page_cell[slot / COHORT_PAGE_SIZE] != cell) {
            // A queued offer names the locality, so a cohort merged or moved
            // since quoting can be replaced by a currently resident cohort.
            slot = -1;
            pop.for_each_in_cell(cell, [&](int32_t candidate) {
                const int64_t heads = pop.population[candidate];
                if (heads > 0 && (slot < 0 || heads > pop.population[slot])) slot = candidate;
            });
            if (slot < 0) return reject("mobilization_choice_stale");
        }
        payment.opcode = COMMAND_TRANSFER_TO_COHORT;
        payment.effective_day = day;
        payment.sequence = sequence;
        payment.target_handle = pop.handle_for_slot(slot);
        payment.i64_0 = amount;
        payment.i64_1 = owner;
    }
    if (!apply_mobilization_result(cell, profession, action, success))
        return reject("mobilization_choice_stale");
    if (amount > 0) {
        // The caller holds the economy boundary. Admit the payment to the
        // persisted queue so a save taken before the next epoch carries it.
        payment.submit_order = _next_submit_order++;
        _pending_commands.push_back(payment);
    }
    out["ok"] = true;
    out["queued_cash"] = amount;
    out["independence_pending"] = (row.flags & 8) != 0;
    out["stage"] = static_cast<int32_t>(row.stage);
    return out;
}

Dictionary NativeEconomyRuntime::resolve_narrative_unrest_batch(
        const Array &items, int32_t policy) {
    Dictionary out;
    auto reject = [&](const char *code) {
        out["ok"] = false;
        out["code"] = code;
        return out;
    };
    if (!_bootstrapped || _fatal || _save.active || _restore.active || epoch_active())
        return reject("economy_busy_retry");
    if (items.is_empty() || (policy != 2 && policy != 4 && policy != 5))
        return reject("mobilization_batch_invalid");
    if (_country_runtime == nullptr) return reject("country_runtime_unavailable");

    struct Plan {
        int32_t cell = -1;
        int32_t profession = -1;
        int32_t action = -1;
        int32_t slot = -1;
        int64_t amount = 0;
        bool success = false;
        String settlement_name;
        NarrativeUnrestOdds odds{};
    };
    std::vector<Plan> plans;
    plans.reserve(static_cast<size_t>(items.size()));
    uint64_t owner = 0;
    const int64_t day = _current_day.get();
    const int32_t action = policy;
    for (int64_t index = 0; index < items.size(); ++index) {
        const Dictionary item = items[index];
        const int32_t cell = item.get("cell", -1);
        const int32_t profession = item.get("profession", -1);
        const int32_t stage = item.get("stage", 0);
        const uint64_t item_owner = uint64_t(int64_t(item.get("owner_handle", 0)));
        if (cell < 0 || profession < 0 || stage != 4 || item_owner == 0)
            return reject("mobilization_batch_item_invalid");
        if (owner == 0) owner = item_owner;
        if (owner != item_owner || country_reads().country_handle_for_cell(cell) != item_owner)
            return reject("mobilization_batch_owner_stale");
        const int32_t row_index = _stratum_mobilization.find(cell, profession);
        if (row_index < 0 || row_index >= static_cast<int32_t>(_stratum_mobilization.rows.size()))
            return reject("mobilization_batch_row_missing");
        const auto &row = _stratum_mobilization.rows[static_cast<size_t>(row_index)];
        if (row.stage != 4 || row.owner_slot != int32_t(item_owner) || (row.flags & 8) != 0)
            return reject("mobilization_batch_row_stale");
        if (mobilization_capital(row, _epoch_country_capital_cells))
            return reject(action == 5 ? "mobilization_batch_capital_abandon" : "mobilization_batch_row_stale");
        if (action == 5 && country_cell_count(row.owner_slot) <= 1)
            return reject("mobilization_batch_last_city_abandon");
        for (const auto &prior : plans)
            if (prior.cell == cell && prior.profession == profession)
                return reject("mobilization_batch_duplicate");

        Plan plan;
        plan.cell = cell;
        plan.profession = profession;
        plan.action = action;
        plan.settlement_name = item.get("settlement_name", String());
        plan.odds = calculate_mobilization_odds(cell, profession, action, 0, nullptr);
        plan.success = action == 5 ||
            static_cast<int64_t>(mob_hash64(day, cell, profession, 4,
                0x4352495342415443ULL ^ static_cast<uint64_t>(action)) % kMobQ16) <
                plan.odds.probability;
        if (action == 0 || action == 1) {
            int64_t largest = 0;
            population_store().for_each_in_cell(cell, [&](int32_t candidate) {
                if (population_store().population[static_cast<size_t>(candidate)] > largest) {
                    largest = population_store().population[static_cast<size_t>(candidate)];
                    plan.slot = candidate;
                }
            });
            if (plan.slot < 0 || largest <= 0)
                return reject("mobilization_batch_cohort_missing");
        }
        plans.push_back(plan);
    }

    const Dictionary treasury_snapshot = country_api::treasury_snapshot(
        *_country_runtime, static_cast<int64_t>(owner));
    if (!bool(treasury_snapshot.get("ok", false)))
        return reject("mobilization_batch_treasury_unavailable");
    const int64_t treasury = std::max<int64_t>(0, treasury_snapshot.get("cash", 0));
    int64_t total_cash = 0;
    for (auto &plan : plans) {
        if (plan.action != 0 && plan.action != 1) continue;
        const int64_t bp = std::max<int64_t>(0, plan.odds.cost_bp);
        const int64_t amount = bp > 0 && treasury > std::numeric_limits<int64_t>::max() / bp
            ? std::numeric_limits<int64_t>::max()
            : treasury * bp / 10000;
        if (amount > std::numeric_limits<int64_t>::max() - total_cash)
            return reject("mobilization_batch_cost_overflow");
        plan.amount = amount;
        total_cash += amount;
    }
    if (total_cash > treasury) return reject("mobilization_batch_cash_insufficient");

    for (const auto &plan : plans) {
        if (!apply_mobilization_result(plan.cell, plan.profession, plan.action, plan.success))
            return reject("mobilization_batch_apply_failed");
    }
    for (const auto &plan : plans) {
        if (plan.amount <= 0) continue;
        Command payment;
        payment.opcode = COMMAND_TRANSFER_TO_COHORT;
        payment.effective_day = day;
        payment.submit_order = _next_submit_order++;
        payment.sequence = static_cast<int64_t>(payment.submit_order);
        payment.target_handle = population_store().handle_for_slot(plan.slot);
        payment.i64_0 = plan.amount;
        payment.i64_1 = static_cast<int64_t>(owner);
        _pending_commands.push_back(payment);
    }

    Array results;
    for (const auto &plan : plans) {
        Dictionary result;
        result["cell"] = plan.cell;
        result["profession"] = plan.profession;
        result["action"] = plan.action;
        result["owner_handle"] = static_cast<int64_t>(owner);
        result["success"] = plan.success;
        result["cash"] = plan.amount;
        result["independence_pending"] = false;
        result["settlement_name"] = plan.settlement_name;
        std::vector<NarrativeUnrestRow> rows;
        if (narrative_unrest_rows(plan.cell, rows)) {
            for (const auto &row : rows) {
                if (row.profession != plan.profession) continue;
                result["resulting_stage"] = row.stage;
                result["independence_pending"] = (row.flags & 8) != 0;
                break;
            }
        }
        results.push_back(result);
    }
    out["ok"] = true;
    out["policy"] = policy;
    out["total_cash"] = total_cash;
    out["results"] = results;
    return out;
}

bool NativeEconomyRuntime::apply_mobilization_result(
        int32_t cell, int32_t profession, int32_t action, bool success) {
    const int32_t row_index = _stratum_mobilization.find(cell, profession);
    if (row_index < 0) return false;
    StratumMobilizationRow &row =
        _stratum_mobilization.rows[static_cast<size_t>(row_index)];
    const bool capital = mobilization_capital(row, _epoch_country_capital_cells);
    if (action == 5 && (capital || country_cell_count(row.owner_slot) <= 1)) return false;
    const int64_t day = _current_day.get();
    const int32_t previous_stage = row.stage;
    int64_t mobilization = row.mobilization_q16;
    int64_t trauma = row.trauma_q16;
    int32_t stage = std::clamp<int32_t>(row.stage, 0, 4);
    const bool ignored = action == 3;
    if (ignored) success = false;
    if (success) {
        switch (action) {
            case 0: // concede
                mobilization -= stage >= 3 ? 29491 : (stage == 2 ? 22938 : 16384);
                stage = std::max(0, stage - 1);
                row.cooldown_until_day = static_cast<int32_t>(day + 180);
                break;
            case 1: // bribe
                mobilization -= stage >= 2 ? 19661 : 9830;
                stage = std::max(0, stage - 1);
                row.cooldown_until_day = static_cast<int32_t>(day + 120);
                break;
            case 2: // repress
                mobilization -= stage >= 4 ? 45875 : (stage == 3 ? 22938 :
                                    (stage == 2 ? 16384 : 13107));
                trauma += stage >= 3 ? 6554 : 3277;
                stage = std::max(0, stage - 1);
                row.cooldown_until_day = static_cast<int32_t>(day + 180);
                break;
            case 4: // amnesty
                mobilization = 0;
                stage = 0;
                row.cooldown_until_day = static_cast<int32_t>(day + 240);
                break;
            case 5: // abandon the cell
                mobilization = 0;
                stage = 0;
                row.cooldown_until_day = static_cast<int32_t>(day + 240);
                row.flags |= 8; // independence pending, the service creates it
                break;
            default:
                return false;
        }
        // A successful intervention buys quiet time: no escalation check runs
        // until the cooldown expires, even if organization is still above the
        // next gate.
        row.next_check_day = row.cooldown_until_day;
    } else {
        // A failed action does not advance the chain. Organization and trauma
        // keep moving, the simulation continues, and the next event only opens
        // when the next stage's organization gate is actually reached. A failed
        // final-stage action is the one exception: the city is already in armed
        // revolt, so the old sovereign loses it.
        mobilization += stage >= 3 ? 2621 : (stage == 2 ? 1966 : 1311);
        if (action == 2) trauma += 6554;
        row.next_check_day = static_cast<int32_t>(day + kMobStallDelayDays);
        if (!capital && stage == 4 && (action == 2 || action == 4 || action == 5))
            row.flags |= 8;
    }
    row.mobilization_q16 = static_cast<uint16_t>(mob_clamp_q16(mobilization));
    row.stage = static_cast<uint8_t>(std::clamp(stage, 0, 4));
    row.trauma_q16 = static_cast<uint16_t>(std::clamp<int64_t>(trauma, 0, kMobQ16 - 1));
    row.last_event_day = static_cast<int32_t>(day);
    if (stage != previous_stage || (row.flags & 8) != 0) {
        CommittedGameplayFact fact;
        fact.kind = GAMEPLAY_FACT_STRATUM_MOBILIZATION;
        fact.cell = cell;
        fact.entity_id = 0;
        fact.value = static_cast<int64_t>(row.mobilization_q16);
        fact.payload = {row.stage, previous_stage, profession, row.owner_slot};
        fact.flags = static_cast<int32_t>(row.flags);
        _staging_gameplay_facts.push_back(fact);
    }
    return true;
}

int32_t NativeEconomyRuntime::clear_cell_mobilization_independence(int32_t cell) {
    const int32_t cell_count = _cell_count.get();
    if (cell < 0 || cell >= cell_count) return 0;
    if (_stratum_mobilization.cell_offsets.size() !=
        static_cast<size_t>(cell_count) + 1u) return 0;
    const int32_t begin = _stratum_mobilization.cell_offsets[static_cast<size_t>(cell)];
    const int32_t end =
        _stratum_mobilization.cell_offsets[static_cast<size_t>(cell) + 1u];
    int32_t cleared = 0;
    for (int32_t index = begin; index < end; ++index) {
        StratumMobilizationRow &row =
            _stratum_mobilization.rows[static_cast<size_t>(index)];
        if ((row.flags & 8) == 0) continue;
        row.flags = static_cast<uint8_t>(row.flags & ~8);
        ++cleared;
    }
    return cleared;
}

} // namespace pk
