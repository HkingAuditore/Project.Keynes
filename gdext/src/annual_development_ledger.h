#pragma once

#include <array>
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

namespace pk {

// Committed observations only. Money uses Economy's 1/10000 unit; ratios Q16.
enum class AnnualMetric : uint32_t {
    POPULATION, EMPLOYED, FUNDS, BUILDINGS, SUSPENDED, PENDING_BUILDINGS,
    SETTLEMENTS, TERRITORY, SETTLEMENT_WEIGHT, TECHNOLOGIES, TREASURY,
    SATISFACTION, SURVIVAL, UTILIZATION, ACTIVE_BUILDINGS, JOB_CAPACITY,
    REVENUE, INPUT_COST, WAGES, WAGES_DUE, MAINTENANCE, PROFIT, GDP,
    HOUSEHOLD_INCOME, HOUSEHOLD_EXPENSE, BIRTHS, DEATHS,
    BUSINESS_TAX, INCOME_TAX, CONSUMPTION_TAX, IMPORT_TAX, EXPORT_TAX,
    SUBSIDIES, PRODUCER_SUPPORT, TRADE_VALUE, TRADE_QUANTITY, TRADE_ORDERS,
    OUTPUT, SOLD, DISCARDED, CLIMATE_LOSS, RESEARCH_PURCHASED,
    RESEARCH_CONSUMED, FAMILIES, PERSONS, BUILT, REMOVED,
    SETTLEMENTS_FOUNDED, SETTLEMENTS_LOST, SETTLEMENTS_UPGRADED,
    SETTLEMENTS_DOWNGRADED, TECHNOLOGY_EQUIVALENTS, RESOURCE_EXTRACTED,
    COUNT
};
constexpr size_t ANNUAL_METRIC_COUNT = static_cast<size_t>(AnnualMetric::COUNT);
constexpr int64_t ANNUAL_Q16 = 65536;
constexpr uint32_t ANNUAL_REWARD_PRODUCER = 0x415250; // reserved: ARP
const char *annual_metric_key(size_t index);
bool annual_metric_is_flow(size_t index);

struct AnnualBreakdown {
    int32_t id = -1;
    int64_t count = 0, value = 0, secondary = 0;
};
struct AnnualSettlement {
    int32_t cell = -1, tier = 0;
    int64_t population = 0, buildings = 0, gdp = 0;
};
struct AnnualEconomyFacts {
    uint64_t country_handle = 0, revision = 0;
    int64_t day = -1;
    std::array<int64_t, ANNUAL_METRIC_COUNT> values{};
    std::array<int64_t, 8> tiers{};
    std::array<int64_t, 8> satisfaction_dimensions{};
    std::array<int64_t, 8> dimension_population{};
    std::vector<AnnualBreakdown> industries, professions, goods, resources;
    std::vector<AnnualSettlement> settlements;
};
struct AnnualCountryFacts {
    uint64_t handle = 0;
    std::string name;
    int64_t treasury = 0, territory = 0, research_purchased = 0,
        research_consumed = 0;
    int32_t era = 0;
    std::vector<int32_t> technologies;
};
struct AnnualDevelopmentProfile {
    uint32_t version = 3;
    std::array<int32_t, 7> grade_thresholds{{9800,9300,8400,7200,5200,3200,0}};
    std::array<int32_t, 7> reward_draws{{4,3,2,1,1,0,0}};
    std::array<int32_t, 4> quality_weights{{2000,2000,1500,1500}};
    std::array<int32_t, 4> quality_targets{{64225,64880,64225,62259}};
    std::array<int32_t, 6> progress_weights{{800,600,500,300,300,500}};
    std::array<int32_t, 6> progress_targets{{16384,9830,6554,16384,9830,131072}};
    int32_t active_target = 62259;
    int64_t offer_cost = 393216, max_offer_cost = INT64_MAX;
    int64_t offer_growth_percent = 120;
    std::vector<int32_t> technology_equivalents_q16;
    std::vector<int32_t> technology_eras;
    std::vector<int32_t> era_milestones;
    bool valid() const;
};
struct AnnualDevelopmentReport {
    uint64_t id = 0, country_handle = 0;
    uint32_t scoring_version = 1;
    int64_t year = 0, start_day = 0, end_day = 0;
    int64_t reward_q16 = 0;
    uint64_t reward_sequence = 0;
    int32_t score_bp = 0, grade = 6, cap = -1, era = 0;
    uint8_t complete = 0, reward_settled = 0, presented = 0;
    std::string country_name;
    AnnualEconomyFacts opening, closing;
    std::array<int64_t, ANNUAL_METRIC_COUNT> totals{};
    std::array<int64_t, 4> quality_average{};
    std::array<int32_t, 10> score_parts{};
    std::array<int64_t, 12> monthly_gdp{}, monthly_population{};
    std::vector<int32_t> new_technologies;
    std::vector<AnnualBreakdown> industry_totals, resource_totals;
    int64_t first_gdp = 0, last_gdp = 0, first_people_days = 0,
        last_people_days = 0, first_days = 0, last_days = 0;

    // [memory 2026-12-05] 明细是否已被裁掉。裁剪只发生在「已结算 + 已呈现 +
    // 超出保留窗口」的行上，此时玩家已经看过、奖励也发过了，历史列表只需要
    // 分数/评级/奖励这些标量。裁掉的是 opening/closing 的 industries(449)、
    // professions、goods(171)、resources、settlements 以及 industry_totals /
    // resource_totals —— 单行约 68.9 KB，保留标量后约 2.4 KB。
    // 一旦为 true 就不可逆（不重新生成），所以只对窗口外的老行置位。
    // 用 uint8_t 而非 bool：序列化走 std::make_unsigned_t<bool>，那在 MSVC 上不合法。
    uint8_t detail_trimmed = 0;

    // 把明细 vector 全部 swap 掉并标记。调用方必须保证这一行已经
    // reward_settled && presented，否则玩家会看到空章节。
    void trim_details() {
        if (detail_trimmed) return;
        detail_trimmed = 1;
        std::vector<AnnualBreakdown>().swap(opening.industries);
        std::vector<AnnualBreakdown>().swap(opening.professions);
        std::vector<AnnualBreakdown>().swap(opening.goods);
        std::vector<AnnualBreakdown>().swap(opening.resources);
        std::vector<AnnualSettlement>().swap(opening.settlements);
        std::vector<AnnualBreakdown>().swap(closing.industries);
        std::vector<AnnualBreakdown>().swap(closing.professions);
        std::vector<AnnualBreakdown>().swap(closing.goods);
        std::vector<AnnualBreakdown>().swap(closing.resources);
        std::vector<AnnualSettlement>().swap(closing.settlements);
        std::vector<AnnualBreakdown>().swap(industry_totals);
        std::vector<AnnualBreakdown>().swap(resource_totals);
    }
};

struct AnnualReportPublication {
    uint64_t revision = 0;
    int64_t day = -1;
    uint64_t ready = 0;
    bool reward_pending = false;
    std::shared_ptr<const std::vector<AnnualDevelopmentReport>> history;
};

// NativeSimulationHost owns this reducer. Its mutex is held by the host, never
// by Economy while invoking callbacks. No Godot, clock timers or UI sampling.
class AnnualDevelopmentLedger {
public:
    // [memory 2026-12-05] 保留最近这么多年的**完整**明细（含 opening/closing 的
    // industries/goods/settlements）。窗口外的行在「已结算 + 已呈现」后被
    // trim_details()，只留标量。0 = 不裁剪（保留旧行为，供测试与对照用）。
    static constexpr size_t DETAIL_RETENTION_YEARS = 8;

    bool configure(uint64_t handle, int64_t days_per_year, int64_t initial_day,
                   const AnnualDevelopmentProfile &profile, std::string &error);
    bool update_profile(const AnnualDevelopmentProfile &profile, std::string &error);
    bool configured() const { return _handle != 0; }
    uint64_t country_handle() const { return _handle; }
    int64_t days_per_year() const { return _length; }
    int64_t last_day() const { return _last_day; }
    uint64_t revision() const { return _revision; }
    uint64_t ready_report_id() const;
    bool has_pending_reward() const;
    void observe_economy(const AnnualEconomyFacts &facts);
    void seed(const AnnualEconomyFacts &facts, const AnnualCountryFacts &country);
    void commit_day(int64_t day, const AnnualCountryFacts &country,
                    uint64_t draw_sequence);
    const std::vector<AnnualDevelopmentReport> &reports() const { return _reports; }
    // 测试用：直接改标志位以驱动裁剪路径。业务代码走 settle_reward / mark_presented。
    std::vector<AnnualDevelopmentReport> &mutable_reports_for_test() { return _reports; }
    const AnnualDevelopmentReport &current() const { return _current; }
    AnnualDevelopmentReport *pending_reward();
    bool settle_reward(uint64_t sequence);
    bool mark_presented(uint64_t id);
    // [memory 2026-12-05] 把窗口外、已结算且已呈现的行裁成标量。
    // advance_report_cursors() 会自动调；public 是为了让 annual_development_self_test
    // 能直接驱动这条路径（自测函数在类外，够不到 private）。
    size_t trim_retained_details();
    void encode(std::vector<uint8_t> &bytes) const;
    bool restore(const uint8_t *bytes, size_t size, std::string &error);
    static void evaluate(AnnualDevelopmentReport &report,
                         const AnnualDevelopmentReport *previous,
                         const AnnualDevelopmentProfile &profile,
                         uint64_t draw_sequence);
private:
    uint64_t _handle = 0, _revision = 0, _economy_revision = 0;
    int64_t _length = 365, _last_day = -1, _tracked_since = 0;
    AnnualDevelopmentProfile _profile;
    AnnualEconomyFacts _latest;
    AnnualCountryFacts _country;
    AnnualDevelopmentReport _current;
    std::array<int64_t, 4> _quality_sum{};
    int64_t _population_days = 0, _days = 0;
    std::array<int64_t, 8> _dimension_sum{}, _dimension_days{};
    std::vector<AnnualDevelopmentReport> _reports;
    size_t _ready_cursor = 0, _reward_cursor = 0;
    void advance_report_cursors();
    void begin_year(int64_t year);
    void finish_year(uint64_t draw_sequence);
};
bool annual_development_self_test(std::string &error);

} // namespace pk
