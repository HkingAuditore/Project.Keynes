// Members of MilitaryCore: wages and the daily budget. Included by
// military_core.h inside the class.
    void run_wages_and_upkeep(const MilitaryWorldDigest &digest, std::vector<MilitaryIntent> &out);
    // The per-head DAILY WAGE (MONEY_SCALE) every pay path uses: garrison
    // (MILITARY_INTENT_PAY_WAGES -> the soldier cohort's cell) and army
    // (MILITARY_INTENT_ARMY_PAY -> the formation's lane). Contract §2.2 requires
    // both sides to pay the SAME value, so the formula lives in one place and
    // both call it. AUTO = living cost x MSTAT_WAGE, ABSOLUTE = the policy value.
    // Returns 0 when the country slot has no policy.
    int64_t soldier_daily_wage(int32_t country_slot) const;
    // The living cost input the AUTO branch of soldier_daily_wage scales, from
    // the last committed digest (0 before the first day). Published so a test
    // can recompute the wage instead of hard-coding the formula.
    int64_t soldier_living_cost(int32_t country_slot) const;
    // ---- budget envelope (military_core_budget.cpp) ----------------------
    // Splits one day's military envelope into its three channel ceilings.
    // `budget_share_bp` is a share of the country's CURRENT TREASURY CASH
    // (需求 5.1: 每日国库现金份额), and the three channel shares are
    // percentages of that envelope, so "channels sum to 100%" is a real
    // constraint rather than a percentage of a remainder.
    // `enabled == false` means the country has no envelope: every ceiling is -1
    // and the legacy "spend what cash allows" path must run untouched.
    struct MilitaryBudgetSplit {
        bool enabled = false;
        int64_t envelope_daily = 0;   // MONEY_SCALE / day
        int64_t wage_ceiling = 0;
        int64_t upkeep_ceiling = 0;
        int64_t procurement_ceiling = 0;
    };
    // `cash` is the country's committed treasury cash for the current day.
    MilitaryBudgetSplit budget_split(int32_t country_slot, int64_t cash) const;
    // Treasury cash the last committed digest reported for a slot (0 before the
    // first day or for an unknown slot). Cold query path only.
    int64_t last_country_cash(int32_t country_slot) const;
