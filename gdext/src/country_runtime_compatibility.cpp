// Restore the non-authoritative input replica only after validating the saved
// authoritative Country identity. No peer callbacks or Modifier restore occur.
#include "country_runtime.h"

namespace pk {
// v21 keeps the v20 wire layout. Restore public construction for the
// old dead end without granting a technology or enabling private spending.
void NativeCountryRuntime::migrate_investment_laws(uint32_t version) {
    if (version < 19 || version > 20) return;
    const auto n = _political_regime_slot_ids.size();
    const auto subsidy = _political_regime_index.find("subsidized_construction");
    if (!n || subsidy == _political_regime_index.end() ||
        _political_regime_slot_default_indices[0] != subsidy->second) return;
    const auto before = compute_state_hash();
    bool changed = false;
    for (size_t slot = 0; slot < _countries.active.size(); ++slot) {
        auto &laws = _countries.political_regime_slot_laws;
        const size_t base = slot * n;
        if (_political_regime_ids[laws[base]] != "non_intervention") continue;
        for (size_t s = 1; s < n; ++s) {
            if (_political_regime_ids[laws[base + s]] != "investment_ban") continue;
            _countries.political_regime_id[slot] = laws[base] = subsidy->second;
            uint32_t caps = 0;
            for (size_t i = 0; i < n; ++i) caps |= _political_regime_capability_bits[laws[base + i]];
            _countries.political_regime_capability_bits[slot] = caps;
            changed = true;
            break;
        }
    }
    if (changed) {
        _state_hash_cache_valid = false;
        if (!_legacy_district_hash) _legacy_district_hash = before;
        _normalized_district_hash = compute_state_hash();
    }
}

bool NativeCountryRuntime::restore_compatibility_state(
        const std::vector<uint8_t> &bytes, std::string &error) {
    if (bytes.empty()) return true;
    NativeCountryRuntime candidate(*this);
    candidate._modifier_runtime = nullptr;
    if (!candidate.decode_save_in_place(bytes, error)) return false;
    // decode_save_in_place already validated the little-endian PKCN header.
    candidate.migrate_investment_laws(bytes[4]);
    candidate._modifier_runtime = _modifier_runtime;
    // PKCN restores the Economy input replica. The Effect request identities
    // were restored from CPD2 and may still refer to pending Host commands.
    candidate._effect_command_idempotency = std::move(_effect_command_idempotency);
    candidate._effect_command_results = std::move(_effect_command_results);
    candidate._effect_host_request_map = std::move(_effect_host_request_map);
    candidate._effect_host_receipt_cursor = _effect_host_receipt_cursor;
    candidate._next_effect_request_id = _next_effect_request_id;
    *this = std::move(candidate);
    return true;
}

} // namespace pk
