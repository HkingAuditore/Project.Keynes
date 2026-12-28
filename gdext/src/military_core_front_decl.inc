// Members of MilitaryCore: outlooks, new fronts and AI alarms. Included by
// military_core.h inside the class.
    // military_core_war_section_assessment.inc
    void fill_military_sight(int32_t observer, std::vector<uint8_t> &sight) const;
    std::vector<uint8_t> military_sight(int32_t observer) const;
    int32_t invasion_odds_bp(int32_t us, int32_t enemy) const;
    CombatForce position_force(int32_t cell, int32_t country, const MilitaryWorldDigest &digest) const;
    MilitaryFrontAssessment assess_front(const MilitaryFront &line, int side, const std::vector<uint8_t> &sight, int order = -1, bool include_days = true) const;
    void dispatch_war_corps(const MilitaryWorldDigest &digest);
    void release_war_corps();
    void prepare_front_assessments(int32_t observer);
    int64_t visible_heads(int32_t cell, int32_t country) const;
    void prepare_neighbor_outlooks(int32_t observer);
    // military_core_open_front.cpp
    std::vector<MilitaryBorderSegment> border_segments(const MilitaryWar &war, int32_t us, const MilitaryWorldDigest &digest) const;
    bool find_border_segment(int64_t id, int32_t us, const MilitaryWorldDigest &digest, MilitaryBorderSegment &out) const;
    const char *idle_corps_error(const MilitaryCorps &row) const;
    const char *open_front_error(const MilitaryCommand &cmd) const;
    void apply_open_front(const MilitaryCommand &cmd);
    CorpsActivity plan_opening(MilitaryCorps &row, const MilitaryWorldDigest &digest);
    void advance_opening(MilitaryCorps &row, int32_t army, const MilitaryWorldDigest &digest);
    void prepare_open_front_quotes(int32_t observer);
    int32_t route_loss_bp(int32_t army, const std::vector<int32_t> &path, int32_t days) const;
    std::vector<int32_t> supply_efficiency_bp(int32_t country, const std::vector<int32_t> &cells) const;
