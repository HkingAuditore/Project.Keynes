// Numeric IDs are already globally unique in the POD protocol. Store only
// observed IDs, never infer that a gap below a purchase ID has been issued.
bool RuntimeEconomyPodAuthority::finalized(uint64_t id) const {
    const auto next = _finalized.upper_bound(id);
    return next != _finalized.begin() && std::prev(next)->second >= id;
}

void RuntimeEconomyPodAuthority::finish_result_consumption(const std::vector<uint64_t> &pending) {
    if (_terminal_receipts.empty()) return;
    std::vector<uint8_t> pinned(_terminal_receipts.size());
    const auto pin = [&](uint64_t id) {
        const auto it = _terminal_receipt_index.find(id);
        if (it != _terminal_receipt_index.end()) pinned[it->second] = 1;
    };
    for (uint64_t id : pending) pin(id);
    // EQC1 validates each unread notification against its authoritative row.
    for (size_t i = _receipt_head; i < _receipts.size(); ++i) pin(_receipts[i].request_id);

    // Stable compaction preserves commit order for cold loads and the wire.
    // A successful ACK clears outstanding_receipt, enqueue alone never does.
    size_t kept = 0;
    for (size_t i = 0; i < _terminal_receipts.size(); ++i) {
        const auto &row = _terminal_receipts[i];
        const uint64_t id = row.request_id;
        if (pinned[i] || row.outstanding_receipt) {
            if (kept != i) {
                _terminal_receipts[kept] = row;
                _terminal_receipt_index.at(id) = kept;
            }
            ++kept;
            continue;
        }
        auto right = _finalized.upper_bound(id);
        const bool joins_right = right != _finalized.end() && right->first - id == 1;
        if (right != _finalized.begin() && id - std::prev(right)->second == 1) {
            std::prev(right)->second = joins_right ? right->second : id;
            if (joins_right) _finalized.erase(right);
        } else if (joins_right) {
            auto node = _finalized.extract(right);
            node.key() = id;
            _finalized.insert(std::move(node));
        } else {
            _finalized.emplace_hint(right, id, id);
        }
        _terminal_receipt_index.erase(id);
    }
    const bool migrated = _terminal_receipts.size() > 4096 && kept < _terminal_receipts.size() / 4;
    _terminal_receipts.resize(kept);
    if (migrated) {
        _terminal_receipts.shrink_to_fit();
        _terminal_receipt_index.rehash(kept);
    }
}
