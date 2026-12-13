// An immutable draft is matched in full, never by hash or by war alone. The
// queue contains no command IDs and does not retain old world snapshots.
struct MilitaryPeaceRead {
    int64_t publication;
    int32_t war;
    uint64_t country;
    std::vector<int32_t> ints;
    std::vector<int64_t> longs;
    std::shared_ptr<const MilitaryPeaceEvaluation> result; // guarded by _control_mutex
};

bool NativeSimulationHost::poll_peace_read(int64_t publication, int32_t war, uint64_t country,
        std::vector<int32_t> ints, std::vector<int64_t> longs,
        std::shared_ptr<const MilitaryPeaceEvaluation> &out) {
    out.reset();
    if (!military_executor_active() || inline_daily_mode()) return false;
    {
        std::lock_guard<std::mutex> lock(_control_mutex);
        const auto current = latest_military_frame();
        if (!current || current->publication_id != publication || _stop_requested.load()) return false;
        if (!_peace_reads.empty() && _peace_reads.front()->publication != publication) _peace_reads.clear();
        for (const auto &read : _peace_reads) {
            if (read->war != war || read->country != country || read->ints != ints || read->longs != longs) continue;
            out = read->result;
            return true;
        }
        // Bounded history within this publication. An evicted in-flight draft
        // cannot overwrite a different result: the worker retains its own object.
        if (_peace_reads.size() >= 16) _peace_reads.pop_front();
        _peace_reads.push_back(std::make_shared<MilitaryPeaceRead>(MilitaryPeaceRead{
            publication, war, country, std::move(ints), std::move(longs), {}}));
        _peace_read_pending = true;
    }
    _control_cv.notify_one();
    return true;
}

void NativeSimulationHost::service_peace_reads() {
    std::vector<std::shared_ptr<MilitaryPeaceRead>> batch;
    {
        std::lock_guard<std::mutex> lock(_control_mutex);
        if (!_peace_read_pending) return;
        _peace_read_pending = false;
        for (const auto &read : _peace_reads) if (!read->result) batch.push_back(read);
    }
    const auto frame = latest_military_frame();
    if (!frame || !frame->view) return;
    for (const auto &read : batch) {
        if (frame->publication_id != read->publication) continue;
        auto result = std::make_shared<MilitaryPeaceEvaluation>(frame->view->evaluate_peace(
            read->war, read->country, read->ints, read->longs));
        std::lock_guard<std::mutex> lock(_control_mutex);
        read->result = std::move(result);
    }
}
