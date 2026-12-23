// Refresh only the lightweight per-country technology unlock view in _last_digest
// so idle skip days and cold restores validate commands against today's committed
// Country technologies without running a full military step or touching continuation.
void NativeMilitaryRuntime::sync_unlock_view() {
    if (!core().configured() || (country_state == nullptr && _country_runtime == nullptr)) return;
    const MilitaryCatalog &catalog = core().catalog();
    auto &digest = core()._last_digest;
    int32_t country_count = 0;
    std::vector<uint64_t> handles;
    if (country_state != nullptr) {
        country_count = static_cast<int32_t>(country_state->country_count);
        handles.resize(static_cast<size_t>(country_count), 0);
        for (int32_t slot = 0; slot < country_count; ++slot) {
            if (country_state->country_active[slot] != 0)
                handles[slot] = (uint64_t(country_state->country_generation[slot]) << 32) |
                    static_cast<uint32_t>(slot);
        }
    } else {
        CountryEconomySnapshot snapshot;
        if (!country_api::copy_economy_snapshot(*static_cast<NativeCountryRuntime *>(_country_runtime), snapshot))
            return;
        country_count = snapshot.country_count;
        handles = std::move(snapshot.country_handles);
    }
    const int32_t unlock_bits = static_cast<int32_t>(_military_unlock_tech_ids.size());
    digest.country_capacity = country_count;
    digest.country_handle = std::move(handles);
    digest.country_era.assign(static_cast<size_t>(country_count), 0);
    digest.unlock_words = (unlock_bits + 63) / 64;
    digest.country_unlock_bits.assign(
        static_cast<size_t>(country_count) * static_cast<size_t>(digest.unlock_words), 0);
    for (int32_t slot = 0; slot < country_count; ++slot) {
        if (!digest.country_handle[slot]) continue;
        const auto completed = [&](int32_t tech) {
            if (tech < 0) return false;
            if (!country_state)
                return country_api::has_technology(*static_cast<NativeCountryRuntime *>(_country_runtime), slot, tech);
            if (uint32_t(tech) >= country_state->technology_count) return false;
            const size_t word = size_t(slot) * country_state->technology_words + (tech >> 6);
            return word < country_state->country_technologies.size() &&
                (country_state->country_technologies[word] & (uint64_t{1} << (tech & 63))) != 0;
        };
        for (int32_t era = int32_t(catalog.era_milestones.size()) - 1; era > 0; --era) {
            if (!completed(catalog.era_milestones[era])) continue;
            digest.country_era[slot] = era;
            break;
        }
        for (int32_t bit = 0; bit < unlock_bits; ++bit) {
            if (completed(_military_unlock_tech_ids[bit]))
                digest.country_unlock_bits[size_t(slot) * digest.unlock_words + (bit >> 6)] |= uint64_t{1} << (bit & 63);
        }
    }
}

// The five-day recruitment cadence deliberately skips expensive world scans.
// Tax windows still advance on each committed calendar day, without touching
// the last full military step or invalidating cached map geometry.
void NativeMilitaryRuntime::record_idle_tax(int64_t day) {
    if (!core().configured() || day <= _military_last_step_day) return;
    if (_economy_runtime && country_state) {
        EconomyMilitaryCellView view;
        economy_api::military_read_fiscal_view(*_economy_runtime, view);
        for (size_t i = 0; i < core()._policies.size(); ++i) {
            const auto handle = core()._policy_handle[i];
            const bool valid = handle && i < country_state->country_count && country_state->country_active[i] &&
                handle == ((uint64_t(country_state->country_generation[i]) << 32) | uint32_t(i)) &&
                i < view.fiscal_handles.size() && view.fiscal_handles[i] == handle;
            core()._policies[i].observe_tax(valid ? view.tax_received[i] : -1, day);
        }
    }
    sync_unlock_view();
}

// A quiet military day and a fresh load both leave the core's copy of the world
// behind. The published copy reads the committed Country state instead, so
// treasuries, quotes and borders never depend on when Military last had work.
void NativeMilitaryRuntime::refresh_publication(MilitaryCore &view) const {
    auto &digest = view._last_digest;
    CountryEconomySnapshot initial; // before the first executor stage
    if (country_state && country_state->country_count) {
        const size_t count = size_t(country_state->country_count);
        digest.cell_owner_slot = country_state->cell_country_slot;
        digest.country_cash = country_state->country_cash;
        digest.country_capital_cell = country_state->capital_cell;
        digest.country_untaxed_trade = untaxed_trade(country_state);
        digest.country_handle.assign(count, 0);
        for (size_t slot = 0; slot < count; ++slot)
            if (country_state->country_active[slot])
                digest.country_handle[slot] = (uint64_t(country_state->country_generation[slot]) << 32) | uint32_t(slot);
    } else if (_country_runtime && country_api::copy_economy_snapshot(*_country_runtime, initial)) {
        digest.cell_owner_slot = std::move(initial.cell_country_slot);
        digest.country_capital_cell = std::move(initial.country_capital_cells);
        digest.country_handle = std::move(initial.country_handles);
        digest.country_cash.assign(digest.country_handle.size(), 0);
        for (size_t slot = 0; slot < digest.country_cash.size(); ++slot)
            digest.country_cash[slot] = country_api::cash_for_slot(*_country_runtime, int32_t(slot));
    } else return;
    digest.country_capacity = int32_t(digest.country_handle.size());
    view._country_annual_revenue.assign(view._policies.size(), 0);
    for (size_t slot = 0; slot < view._policies.size(); ++slot)
        view._country_annual_revenue[slot] = view._policies[slot].annual_tax();
}
