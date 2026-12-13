// The five-day recruitment cadence deliberately skips expensive world scans.
// Tax windows still advance on each committed calendar day, without touching
// the last full military step or invalidating cached map geometry.
void NativeMilitaryRuntime::record_idle_tax(int64_t day) {
    if (!_economy_runtime || !country_state || !core().configured() || day <= _military_last_step_day) return;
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
