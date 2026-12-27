// Members of MilitaryCore: people, training and corps orders. Included by
// military_core.h inside the class.
    void update_force_targets(const MilitaryWorldDigest &digest);
    void run_recruitment(const MilitaryWorldDigest &digest, std::vector<MilitaryIntent> &out);
    void plan_inductions(const MilitaryWorldDigest &digest, std::vector<MilitaryIntent> &out);
    void run_training(const MilitaryWorldDigest &digest);
    void run_reequipment(const MilitaryWorldDigest &digest, int32_t country, bool upgrade_quality);
    const MilitaryWar *engagement_contact_war(uint32_t key, bool undirected = false) const;
    bool has_active_engagement_by(int32_t from_cell, int32_t to_cell, int32_t attacker_country) const;
    void attach_engaging_corps_to_fronts(const std::vector<uint64_t> &newly_opened);
    void prepare_corps_orders(MilitaryCorps &row, const MilitaryWorldDigest &digest);
    void run_corps_reinforcement(const MilitaryWorldDigest &digest);
    bool settle_transfer(const MilitaryIntentReceipt &receipt);
    int32_t transfer_days(const MilitaryTransfer &move, int32_t owner) const;
    void settle_corps_return(const MilitaryIntentReceipt &receipt);
    void settle_corps_embark(int32_t slot, int64_t committed);
    const char *field_order_error(const MilitaryCommand &cmd) const;
    void apply_scout_order(const MilitaryCommand &cmd, int64_t day);
    void absorb_corps_body(int32_t body, int32_t source);
    void apply_field_order(const MilitaryCommand &cmd, int64_t day);
