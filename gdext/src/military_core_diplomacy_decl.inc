    // Member declarations of MilitaryCore, included inside the class body.
    // military_core_diplomacy.cpp (bilateral treaties, opinion, trade policy, Route-B hooks)
    uint64_t diplomacy_revision() const { return _diplomacy_revision; }
    const std::vector<DiplomacyDirectedRow> &diplomacy_directed() const { return _diplo_directed; }
    const std::vector<DiplomacyTreatyRow> &diplomacy_treaties() const { return _diplo_treaties; }
    bool has_open_borders(int32_t slot_a, int32_t slot_b) const;
    bool open_borders_withdrawal_active(int32_t slot_a, int32_t slot_b, int64_t day) const;
    bool nap_treaty_active(int32_t slot_a, int32_t slot_b, int64_t day) const;
    // Treaties, truces and cooldowns only; callers check their own soldiers.
    DiplomacyWarEligibility war_eligibility(int32_t attacker, int32_t defender, int64_t day) const;
    int64_t non_aggression_until(int32_t slot_a, int32_t slot_b) const;
    int64_t nap_cooldown_until(int32_t slot_a, int32_t slot_b) const;
    int64_t alliance_cooldown_until(int32_t slot_a, int32_t slot_b) const;
    std::vector<std::pair<int32_t, bool>> war_call_candidates(int32_t attacker, int32_t defender, int64_t day) const;
    bool are_allies(int32_t slot_a, int32_t slot_b) const;
    bool has_defensive_pact(int32_t slot_a, int32_t slot_b) const;
    int64_t defensive_pact_cooldown_until(int32_t slot_a, int32_t slot_b) const;
    bool has_trade_agreement(int32_t slot_a, int32_t slot_b, int64_t day) const;
    int64_t trade_agreement_until(int32_t slot_a, int32_t slot_b) const;
    int64_t trade_agreement_cooldown_until(int32_t slot_a, int32_t slot_b) const;
    int32_t country_reputation(uint64_t handle) const;
    int32_t country_reputation_slot(int32_t slot) const;
    void adjust_reputation(uint64_t handle, int32_t delta_points);
    bool has_embargo(int32_t from_slot, int32_t to_slot) const;
    bool any_embargo_between(int32_t slot_a, int32_t slot_b) const;
    int32_t bilateral_tariff_default_bp(int32_t from_slot, int32_t to_slot) const;
    int32_t bilateral_export_tariff_default_bp(int32_t from_slot, int32_t to_slot) const;
    int32_t bilateral_tariff_good_bp(int32_t from_slot, int32_t to_slot, int32_t good_id) const;
    int32_t bilateral_export_tariff_good_bp(int32_t from_slot, int32_t to_slot, int32_t good_id) const;
    std::vector<DiplomacyGoodTariff> bilateral_good_tariffs(int32_t from_slot, int32_t to_slot) const;
    DiplomacyOpinionBreakdown compute_opinion(int32_t slot_a, int32_t slot_b,
                                              const MilitaryWorldDigest &digest,
        const std::vector<uint8_t> *neighbours = nullptr, bool lifting_embargo = false) const;
    DiplomacyAcceptanceResult evaluate_treaty_acceptance(int32_t proposer_slot, int32_t target_slot,
                                                         uint8_t treaty_kind,
                                                         const MilitaryWorldDigest &digest,
        const std::vector<uint8_t> *neighbours = nullptr, bool lifting_embargo = false) const;
    DiplomacyTradePolicySnapshot build_diplomacy_trade_policy() const;
    void run_diplomacy_daily(int64_t day, int64_t previous_day, const MilitaryWorldDigest &digest);
    void apply_diplomacy_command(const MilitaryCommand &cmd, int64_t day);
    const char *execute_diplomacy_command(const MilitaryCommand &cmd, int64_t day);
    void dissolve_alliance(DiplomacyTreatyRow &treaty, uint64_t leaver, uint64_t other, int64_t day,
                           int32_t penalty = 30);
    void dissolve_defensive_pact(DiplomacyTreatyRow &treaty, uint64_t leaver, uint64_t other, int64_t day,
                                 int32_t penalty = 25);
    const char *execute_treaty_command(const MilitaryCommand &cmd, int32_t actor, int32_t target, int64_t day);
    // military_core_diplomacy_trade.cpp (bilateral trade table valuation & atomic settlement)
    // Command-phase scratch only. Rebuilt from the saved tax window before observing today's receipts.
    std::vector<int64_t> _trade_quote_income;
    static bool encode_trade_items(const std::vector<DiplomacyTradeItem> &items,
                                   std::vector<int32_t> &ints, std::vector<int64_t> &longs);
    static bool decode_trade_items(const std::vector<int32_t> &ints, const std::vector<int64_t> &longs,
                                   std::vector<DiplomacyTradeItem> &out);
    bool cell_tradeable(int32_t owner_slot, int32_t cell, const MilitaryWorldDigest &digest,
                        const char **reason_out = nullptr) const;
    int32_t trade_cell_value_for(int32_t cell, int32_t owner_slot, int32_t evaluator_slot,
                                 bool evaluator_is_owner, const MilitaryWorldDigest &digest) const;
    DiplomacyTradeEvaluation evaluate_trade_offer(int32_t proposer_slot, int32_t target_slot,
                                                  const std::vector<DiplomacyTradeItem> &items,
                                                  const MilitaryWorldDigest &digest,
                                                  const std::vector<uint8_t> *neighbours = nullptr) const;
    const char *execute_trade_command(const MilitaryCommand &cmd, int32_t actor, int32_t target, int64_t day);
    void commit_trade_bundle(uint64_t proposer, uint64_t target,
                             const std::vector<DiplomacyTradeItem> &items, int64_t day);
    bool ensure_diplo_directed_const_lock_check(int32_t giver, int32_t receiver,
                                                int32_t cap_bp, int64_t day) const;
    void set_embargo(uint64_t from, uint64_t to, bool enable, int64_t day);
    void set_tariff(uint64_t from, uint64_t to, int32_t bp, int64_t day, int32_t direction = DIPLO_TARIFF_BOTH);
    // military_core_diplomacy_proposals.cpp
    bool human_country(int32_t slot) const;
    bool treaty_in_force(int32_t slot_a, int32_t slot_b, uint8_t kind, int64_t day) const;
    // Hard conditions only; willingness is evaluate_treaty_acceptance.
    const char *treaty_block_reason(int32_t slot_a, int32_t slot_b, uint8_t kind, int64_t day) const;
    void sign_treaty(uint8_t kind, uint64_t from, uint64_t to, int64_t day);
    void note_diplomacy(uint8_t kind, uint64_t from, uint64_t to, uint8_t detail, int64_t value, int64_t day);
    const DiplomacyProposal *find_proposal(uint64_t id) const;
    const DiplomacyProposal *peace_offer(int32_t war_id, uint64_t to) const;
    bool send_proposal(DiplomacyProposal proposal, int64_t day);
    void respond_proposal(const MilitaryCommand &cmd, int64_t day);
    // Removes proposals whose war, alliance or sender is gone.
    void withdraw_void_proposals(int64_t day);
    int64_t gift_cost(int32_t from_slot, int32_t tier) const;
    int64_t gift_cost(int32_t from_slot, int32_t to_slot, int32_t tier) const;
    int32_t gift_gain(int32_t from_slot, int32_t to_slot, int64_t amount, int64_t day) const;
    const char *gift_block_reason(int32_t from_slot, int32_t to_slot, int64_t amount) const;
    bool treaty_renewable(int32_t a, int32_t b, uint8_t kind, int64_t day) const;
    bool deal_pending(uint64_t a, uint64_t b) const;
    void start_payment(uint8_t treaty, uint64_t from, uint64_t to, int64_t amount, int32_t gain, int64_t caller);
    void settle_diplomacy_payment(const MilitaryIntentReceipt &receipt);
    // Alliance war: one layer only, every ally answers for itself.
    bool ally_will_join(int32_t ally, int32_t caller, int32_t enemy, bool defensive) const;
    void join_war(int32_t ally, int32_t enemy, int32_t lead_war_id, uint64_t coalition_id, uint8_t reason, int64_t day);
    void refuse_call(int32_t ally, int32_t caller, uint8_t reason, int64_t day);
    void offer_coalition_peace(int32_t lead_war_id, int64_t day);
    // military_core_ai_diplomacy.cpp
    bool submit_ai(uint64_t handle, MilitaryCommand cmd);
    bool diplomatic_contact(int32_t slot, int32_t other, const DiplomacyAiView &view,
                            const MilitaryWorldDigest &digest) const;
    void run_diplomacy_ai(int32_t slot, uint64_t handle, const DiplomacyAiView &view, const MilitaryWorldDigest &digest);
    int32_t war_desire(int32_t slot, int32_t target, const DiplomacyAiView &view, const MilitaryWorldDigest &digest) const;
    void on_war_declared_diplomacy(int32_t attacker, int32_t defender, int32_t lead_war_id,
                                   uint64_t coalition_id, int64_t day);
    void on_peace_signed_diplomacy(const MilitaryWar &war, bool annexed, int64_t day);
    void adjust_dynamic_opinion(uint64_t from_handle, uint64_t to_handle, int32_t delta_points);
    uint64_t next_coalition_id() { return _next_coalition_id++; }
    const DiplomacyDirectedRow *find_diplo_directed(uint64_t from_handle, uint64_t to_handle) const;
    DiplomacyDirectedRow &ensure_diplo_directed(uint64_t from_handle, uint64_t to_handle);
    const DiplomacyTreatyRow *find_diplo_treaty(uint64_t handle_a, uint64_t handle_b) const;
    DiplomacyTreatyRow &ensure_diplo_treaty(uint64_t handle_a, uint64_t handle_b);
    // One map pass: 1 for every slot that borders `slot`. Lets a caller that
    // evaluates many pairs avoid a full scan per pair.
    std::vector<uint8_t> neighbour_slots(int32_t slot, const MilitaryWorldDigest &digest) const;
    bool countries_adjacent(int32_t slot_a, int32_t slot_b, const MilitaryWorldDigest &digest) const;
    int32_t ally_count(int32_t slot) const;
    void reset_diplomacy_state();
