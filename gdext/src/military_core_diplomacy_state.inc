    // Diplomacy state of MilitaryCore, included inside the class body. All of it
    // continues the simulation: saved in PKMI section 29 and hashed.
    uint64_t _next_coalition_id = 1; // Route-B coalition war id allocator
    uint64_t _diplomacy_revision = 1;
    std::vector<DiplomacyDirectedRow> _diplo_directed;
    std::vector<DiplomacyTreatyRow> _diplo_treaties;
    std::vector<DiplomacyCountryReputation> _diplo_reputations; // sorted by handle ascending
    uint64_t _next_proposal_id = 1;
    uint64_t _next_payment_id = 1;
    uint64_t _next_note_id = 1;
    std::vector<DiplomacyProposal> _diplo_proposals; // ascending id
    std::vector<DiplomacyPayment> _diplo_payments;   // ascending id
    std::vector<DiplomacyNote> _diplo_notes;         // ascending id, bounded
