void MilitaryCore::run_requisition(const MilitaryWorldDigest &digest,
                                   std::vector<MilitaryIntent> &out) {
    // Disconnected formations consume only their carried stock; local
    // occupation requisition is disabled in the simplified logistics model.
    (void)digest;
    (void)out;
}
// ================================================================== ledger
int64_t MilitaryCore::ledger_stock_total() const {
    int64_t total = 0;
    for (size_t i = 0; i < _stocks.size(); ++i) {
        if (_stocks[i].qty > 0) total += _stocks[i].qty;
    }
    return total;
}
int64_t MilitaryCore::ledger_transit_total() const {
    int64_t total = 0;
    for (size_t i = 0; i < _shipments.size(); ++i) {
        if (_shipments[i].qty > 0) total += _shipments[i].qty;
    }
    return total;
}
// Daily sec 9.7 check. reconcile_delta is the residual of
//   received ? stock + transit + consumed + intercepted_out - intercepted_in + returned
// and must stay 0: every term is written by the stage that moves goods, so a
// non-zero residual means a path moved a quantity without booking it.
void MilitaryCore::reconcile_ledger() {
    for (auto &policy : _policies) {
        policy.network = {};
    }
    _ledger_stock = ledger_stock_total();
    _ledger_transit = ledger_transit_total();
    const int64_t right = _ledger_stock + _ledger_transit + _ledger_consumed +
                          _ledger_intercepted_out - _ledger_intercepted_in + _ledger_returned;
    _report.reconcile_delta = _ledger_received - right;
}
