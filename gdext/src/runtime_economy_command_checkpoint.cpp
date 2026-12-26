#include "runtime_economy_pod.h"
#include "runtime_economy_ack_contract.h"
#include "economy_runtime_binary_codec.h"
#include <cstring>
#include <set>

namespace pk {
namespace {
using namespace binary_codec;
struct Writer {
    std::vector<uint8_t> bytes;
    template<class T> bool scalar(T &v) { append_le(bytes, v); return true; }
};
struct Reader {
    const std::vector<uint8_t> &bytes; size_t at = 0;
    template<class T> bool scalar(T &v) { return read_le(bytes, at, v); }
    bool count(uint32_t n, size_t width) const {
        return n <= ECONOMY_CONTINUATION_ROW_LIMIT && at <= bytes.size() && n <= (bytes.size() - at) / width;
    }
};
template<class IO> bool command(IO &io, RuntimeEconomyPodCommand &c) {
    return io.scalar(c.request_id) && io.scalar(c.transaction_id) &&
        io.scalar(c.session_epoch) && io.scalar(c.economy_generation) &&
        io.scalar(c.submit_order) && io.scalar(c.opcode) && io.scalar(c.target_cell) &&
        io.scalar(c.target_country) && io.scalar(c.target_cohort) &&
        io.scalar(c.target_building) && io.scalar(c.payload0) &&
        io.scalar(c.payload1) && io.scalar(c.payload2);
}
template<class IO> bool receipt(IO &io, RuntimeEconomyPodReceipt &r) {
    uint32_t code = static_cast<uint32_t>(r.code);
    if (!io.scalar(r.request_id) || !io.scalar(r.transaction_id) ||
        !io.scalar(r.session_epoch) || !io.scalar(r.economy_generation) ||
        !io.scalar(r.opcode) || !io.scalar(code)) return false;
    if (!r.request_id || code < 1 || code > 6) return false;
    r.code = static_cast<RuntimeEconomyCommandReceiptCode>(code);
    if (!io.scalar(r.outstanding_receipt) || !economy_valid_result(r)) return false;
    if (!io.scalar(r.payroll_paid) || r.payroll_paid < 0 ||
        (r.payroll_paid && (r.code != RuntimeEconomyCommandReceiptCode::Committed ||
         (r.opcode != EconomyApi::COMMAND_ARMY_LANE_PAY && r.opcode != EconomyApi::COMMAND_MILITARY_GARRISON_PAY)))) return false;
    for (char &c : r.reason) if (!io.scalar(c)) return false;
    return r.reason[sizeof(r.reason) - 1] == 0;
}
template<class IO, class T, class Fn>
bool rows(IO &io, std::vector<T> &values, Fn fn) {
    uint32_t size = static_cast<uint32_t>(values.size());
    constexpr size_t width = std::is_same_v<T, RuntimeEconomyPodCommand> ? 96u : 113u;
    if (!io.scalar(size) || !io.count(size, width)) return false;
    values.resize(size);
    for (auto &v : values) if (!fn(io, v)) return false;
    return true;
}
constexpr uint32_t EQC1_MAGIC = 0x31435145u;
constexpr uint32_t EQC1_VERSION = 5u;
template<class T, class Fn>
bool write_rows(Writer &out, const std::vector<T> &values, size_t first, Fn fn) {
    if (first > values.size() || values.size() - first > ECONOMY_CONTINUATION_ROW_LIMIT) return false;
    uint32_t count = static_cast<uint32_t>(values.size() - first);
    out.scalar(count);
    for (size_t i = first; i < values.size(); ++i) {
        auto row = values[i];
        if (!fn(out, row)) return false;
    }
    return true;
}
}
std::vector<uint8_t> RuntimeEconomyPodAuthority::encode_command_continuation() const {
    if (_finalized.size() > ECONOMY_CONTINUATION_ROW_LIMIT ||
        _commands.size() > ECONOMY_CONTINUATION_ROW_LIMIT ||
        _terminal_receipts.size() > ECONOMY_CONTINUATION_ROW_LIMIT ||
        _receipt_head > _receipts.size() ||
        _receipts.size() - _receipt_head > ECONOMY_CONTINUATION_ROW_LIMIT) return {};
    Writer out;
    out.bytes.reserve(24 + 96 * _commands.size() + 16 * _finalized.size() +
        113 * (_terminal_receipts.size() + _receipts.size() - _receipt_head));
    uint32_t magic = EQC1_MAGIC, version = EQC1_VERSION, ranges = static_cast<uint32_t>(_finalized.size());
    out.scalar(magic);
    out.scalar(version);
    if (!write_rows(out, _commands, 0, command<Writer>) ||
        !write_rows(out, _receipts, _receipt_head, receipt<Writer>) ||
        !write_rows(out, _terminal_receipts, 0, receipt<Writer>)) return {};
    out.scalar(ranges);
    for (const auto &range : _finalized) {
        out.scalar(range.first);
        out.scalar(range.second);
    }
    return std::move(out.bytes);
}
bool RuntimeEconomyPodAuthority::restore_command_continuation(
        const std::vector<uint8_t> &bytes, std::string &error) {
    if (bytes.empty()) {
        error = "economy_command_continuation_empty"; return false;
    }
    Reader in{bytes};
    uint32_t magic = 0, version = 0;
    if (!in.scalar(magic) || magic != EQC1_MAGIC || !in.scalar(version)) {
        error = "economy_command_continuation_invalid"; return false;
    }
    if (version != 4 && version != EQC1_VERSION) {
        error = "economy_command_continuation_version_unsupported"; return false;
    }
    std::vector<RuntimeEconomyPodCommand> commands;
    std::vector<RuntimeEconomyPodReceipt> receipts, terminals;
    // A loss is queued before its terminal exists. Count business rows below,
    // not all rows minus the number of historical terminals.
    if (!rows(in, commands, command<Reader>) || !rows(in, receipts, receipt<Reader>) ||
        !rows(in, terminals, receipt<Reader>)) {
        error = "economy_command_continuation_invalid"; return false;
    }
    std::map<uint64_t, uint64_t> finalized_ids;
    uint32_t ranges = 0;
    if ((version == EQC1_VERSION && !in.scalar(ranges)) ||
        !in.count(ranges, 16) || bytes.size() - in.at != 16ull * ranges) {
        error = "economy_finalized_size_invalid"; return false;
    }
    uint64_t previous = 0;
    for (uint32_t i = 0; i < ranges; ++i) {
        uint64_t first = 0, last = 0;
        if (!in.scalar(first) || !in.scalar(last) || !first || first > last ||
            (i && (first <= previous || first - previous == 1))) {
            error = "economy_finalized_range_invalid"; return false;
        }
        finalized_ids.emplace_hint(finalized_ids.end(), first, last);
        previous = last;
    }
    const auto retired = [&](uint64_t id) {
        const auto next = finalized_ids.upper_bound(id);
        return next != finalized_ids.begin() && std::prev(next)->second >= id;
    };
    std::unordered_map<uint64_t, size_t> pending;
    for (const auto &c : commands) {
        if (!c.request_id || retired(c.request_id) || !pending.emplace(c.request_id, pending.size()).second) {
            error = "economy_command_continuation_identity_invalid"; return false;
        }
    }
    std::unordered_map<uint64_t, size_t> terminal_index;
    terminal_index.reserve(terminals.size());
    for (const auto &r : terminals) {
        if (r.code < RuntimeEconomyCommandReceiptCode::Committed || retired(r.request_id) || pending.count(r.request_id) ||
            !terminal_index.emplace(r.request_id, terminal_index.size()).second) {
            error = "economy_terminal_identity_invalid"; return false;
        }
    }
    // Polling may remove any prefix and duplicates may replay a notification.
    // Every remaining notification must still describe its authoritative row.
    for (const auto &r : receipts) {
        const auto matches = [&](const auto &row) {
            return r.transaction_id == row.transaction_id && r.session_epoch == row.session_epoch &&
                r.economy_generation == row.economy_generation && r.opcode == row.opcode;
        };
        if (r.code == RuntimeEconomyCommandReceiptCode::Accepted) {
            const auto it = pending.find(r.request_id);
            if (it != pending.end() && matches(commands[it->second])) continue;
        } else if (const auto it = terminal_index.find(r.request_id); it != terminal_index.end()) {
            const auto &terminal = terminals[it->second];
            if (matches(terminal) && r.code == terminal.code && r.payroll_paid == terminal.payroll_paid &&
                r.outstanding_receipt == terminal.outstanding_receipt &&
                !std::memcmp(r.reason, terminal.reason, sizeof(r.reason))) continue;
        }
        error = "economy_notification_identity_invalid"; return false;
    }
    std::unordered_set<uint64_t> cleanup;
    size_t business = 0;
    for (const auto &c : commands) {
        if (c.opcode == EconomyApi::COMMAND_ARMY_DISEMBARK && c.payload1 != 0) {
            if (!economy_formation_loss(c)) { error = "army_disembark_mode_invalid"; return false; }
            continue;
        }
        if (c.opcode != EconomyApi::COMMAND_MILITARY_PURCHASE_ACK) {
            if (++business > RUNTIME_ECONOMY_COMMAND_CAPACITY) {
                error = "economy_business_queue_overflow"; return false;
            }
            continue;
        }
        if (!cleanup.insert(c.payload0).second) {
            error = "economy_duplicate_pending_ack"; return false;
        }
        const auto source = terminal_index.find(c.payload0);
        if (source == terminal_index.end() || !economy_ack_matches(c, &terminals[source->second])) {
            error = "economy_ack_source_invalid"; return false;
        }
    }
    _finalized = std::move(finalized_ids);
    _pending_by_id = std::move(pending);
    _pending_ack_sources = std::move(cleanup);
    _business_count = business;
    _receipt_head = 0;
    _commands = std::move(commands);
    _receipts = std::move(receipts);
    _terminal_receipts = std::move(terminals);
    _terminal_receipt_index = std::move(terminal_index);
    return true;
}

bool RuntimeEconomyPodAuthority::restore_purchase_results(
        const RuntimeEconomyEcp2State &economy, PurchaseResults &results, std::string &error) const {
    // 已排队清理的成交已经交付，不能再次作为军事待领取回执。
    std::set<uint64_t> acknowledged;
    for (const auto &cmd : _commands)
        if (cmd.opcode == EconomyApi::COMMAND_MILITARY_PURCHASE_ACK)
            acknowledged.insert(cmd.payload0);
    PurchaseResults candidate;
    for (const auto &receipt : _terminal_receipts) {
        if (receipt.opcode == EconomyApi::COMMAND_MILITARY_PURCHASE &&
            receipt.code == RuntimeEconomyCommandReceiptCode::RejectedAtExecution)
            candidate.rejected.insert(receipt.request_id);
    }
    std::vector<std::vector<uint8_t>> chunks;
    ecp2_collect_pkec_chunks_for_section(economy.domain_blobs, persistence_codec::SAVE_SECTION_COMMANDS, chunks);
    for (const auto &bytes : chunks) {
        size_t cursor = 8;
        uint32_t records = 0, length = 0;
        if (!read_le(bytes, cursor, records) || !read_le(bytes, cursor, length) ||
            length != bytes.size() - cursor || uint64_t(records) * 76 != length) {
            error = "save_command_payload_truncated";
            return false;
        }
        for (uint32_t i = 0; i < records; ++i) {
            int32_t opcode = 0;
            uint64_t id = 0, submit = 0, request = 0, key = 0;
            PurchaseFill fill;
            if (!read_le(bytes, cursor, opcode) || !read_le(bytes, cursor, fill.day) ||
                !read_le(bytes, cursor, id) || !read_le(bytes, cursor, fill.payer) ||
                !read_le(bytes, cursor, fill.cell) || !read_le(bytes, cursor, fill.good) ||
                !read_le(bytes, cursor, fill.quantity) || !read_le(bytes, cursor, fill.paid) ||
                !read_le(bytes, cursor, submit) || !read_le(bytes, cursor, request) || !read_le(bytes, cursor, key)) {
                error = "save_command_payload_truncated";
                return false;
            }
            if (opcode != EconomyApi::COMMAND_MILITARY_PURCHASE_RECEIPT) continue;
            const auto *terminal = terminal_receipt(id);
            if (candidate.rejected.count(id)) {
                error = "restore_purchase_receipt_invalid";
                return false;
            }
            if (!terminal || terminal->outstanding_receipt != EconomyApi::COMMAND_MILITARY_PURCHASE_RECEIPT ||
                acknowledged.count(id)) continue;
            if (fill.day < 0 || fill.day > economy.envelope.last_committed_day || !fill.payer ||
                fill.cell < 0 || fill.good < 0 || fill.quantity < 0 || fill.paid < 0 ||
                (fill.quantity == 0) != (fill.paid == 0) || request || key ||
                !candidate.claimable.emplace(id, fill).second) {
                error = "restore_purchase_receipt_invalid";
                return false;
            }
        }
    }
    results = std::move(candidate);
    return true;
}
} // namespace pk
