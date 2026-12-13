#include "country_core.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>
#include <unordered_map>
#include <unordered_set>
#include <utility>

namespace pk {

uint64_t country_peer_request_id(uint64_t session_epoch,
                                 uint64_t country_generation,
                                 int64_t day,
                                 uint32_t continuation_index,
                                 int32_t country_slot,
                                 int32_t technology,
                                 CountryPeerIntentCode opcode) noexcept {
    // SplitMix-style avalanche.  The identity is deterministic across
    // synchronous and worker adapters and is deliberately independent of
    // container addresses or allocation order.
    uint64_t value = 0x43504b3250454552ull; // "CP2PEER"
    const auto mix = [&value](uint64_t input) {
        value ^= input + 0x9e3779b97f4a7c15ull + (value << 6u) + (value >> 2u);
        value ^= value >> 30u;
        value *= 0xbf58476d1ce4e5b9ull;
        value ^= value >> 27u;
        value *= 0x94d049bb133111ebull;
        value ^= value >> 31u;
    };
    mix(session_epoch);
    mix(country_generation);
    mix(static_cast<uint64_t>(day));
    mix(static_cast<uint64_t>(continuation_index));
    mix(static_cast<uint64_t>(static_cast<uint32_t>(country_slot)));
    mix(static_cast<uint64_t>(static_cast<uint32_t>(technology)));
    mix(static_cast<uint64_t>(static_cast<uint16_t>(opcode)));
    // Godot exposes Variant integers as signed int64_t. Peer IDs cross the
    // GDExtension boundary and are later echoed by a GDScript/main-thread
    // adapter, so reserve the sign bit rather than emitting an opaque uint64
    // that would become negative and be rejected on re-entry.
    value &= static_cast<uint64_t>(std::numeric_limits<int64_t>::max());
    return value == 0 ? 1 : value;
}

void country_peer_copy_reason(
        std::array<char, COUNTRY_PEER_REASON_CAPACITY> &destination,
        const char *source) noexcept {
    size_t index = 0;
    if (source != nullptr) {
        for (; index + 1u < destination.size() && source[index] != '\0'; ++index)
            destination[index] = source[index];
    }
    if (index < destination.size()) destination[index] = '\0';
    for (++index; index < destination.size(); ++index)
        destination[index] = '\0';
}

CountryResearchAllocation country_allocate_research_points(
        int64_t available,
        const std::array<int32_t, COUNTRY_RESEARCH_DOMAIN_COUNT> &weights,
        uint64_t *remainder_iterations) noexcept {
    CountryResearchAllocation result;
    result.available = std::max<int64_t>(0, available);
    if (remainder_iterations != nullptr) *remainder_iterations = 0;

    // Keep this arithmetic in the same order as the production reference:
    // split the quotient and remainder separately, then distribute at most
    // one extra point per research lane by descending fractional remainder.
    const int64_t quotient = result.available / 10000;
    const int64_t remainder = result.available % 10000;
    for (uint32_t domain = 0; domain < COUNTRY_RESEARCH_DOMAIN_COUNT; ++domain) {
        const int32_t weight = weights[domain];
        result.shares[domain] = quotient * weight +
            (remainder * weight) / 10000;
        result.remainders[domain] = (remainder * weight) % 10000;
        result.assigned += result.shares[domain];
    }

    std::array<uint32_t, COUNTRY_RESEARCH_DOMAIN_COUNT> order{{0, 1, 2, 3}};
    std::stable_sort(order.begin(), order.end(),
        [&result](uint32_t lhs, uint32_t rhs) {
            if (result.remainders[lhs] != result.remainders[rhs])
                return result.remainders[lhs] > result.remainders[rhs];
            return lhs < rhs;
        });
    result.remainder_units = std::clamp<int64_t>(
        result.available - result.assigned, 0,
        static_cast<int64_t>(COUNTRY_RESEARCH_DOMAIN_COUNT - 1u));
    for (int64_t index = 0; index < result.remainder_units; ++index) {
        ++result.shares[order[static_cast<size_t>(index)]];
        if (remainder_iterations != nullptr) ++*remainder_iterations;
    }
    return result;
}

void country_redirect_idle_research_shares(
        CountryResearchAllocation &allocation,
        const std::array<int32_t, COUNTRY_RESEARCH_DOMAIN_COUNT> &weights,
        const std::array<int32_t, COUNTRY_RESEARCH_DOMAIN_COUNT> &queue_lengths) noexcept {
    int64_t idle = 0;
    int64_t active_weight = 0;
    for (uint32_t domain = 0; domain < COUNTRY_RESEARCH_DOMAIN_COUNT; ++domain) {
        if (queue_lengths[domain] <= 0) {
            idle += allocation.shares[domain];
            allocation.shares[domain] = 0;
            continue;
        }
        if (weights[domain] > 0)
            active_weight += weights[domain];
    }
    if (idle <= 0 || active_weight <= 0) return;
    std::array<int64_t, COUNTRY_RESEARCH_DOMAIN_COUNT> extra{{0, 0, 0, 0}};
    std::array<int64_t, COUNTRY_RESEARCH_DOMAIN_COUNT> remainder{{0, 0, 0, 0}};
    const int64_t whole = idle / active_weight;
    const int64_t fraction = idle % active_weight;
    int64_t distributed = 0;
    for (uint32_t domain = 0; domain < COUNTRY_RESEARCH_DOMAIN_COUNT; ++domain) {
        if (queue_lengths[domain] <= 0 || weights[domain] <= 0) continue;
        const int64_t weight = weights[domain];
        extra[domain] = whole * weight + (fraction * weight) / active_weight;
        remainder[domain] = (fraction * weight) % active_weight;
        distributed += extra[domain];
    }
    std::array<uint32_t, COUNTRY_RESEARCH_DOMAIN_COUNT> order{{0, 1, 2, 3}};
    std::stable_sort(order.begin(), order.end(),
        [&](uint32_t lhs, uint32_t rhs) {
            if (remainder[lhs] != remainder[rhs])
                return remainder[lhs] > remainder[rhs];
            return lhs < rhs;
        });
    int64_t leftover = idle - distributed;
    for (uint32_t index = 0; leftover > 0 &&
            index < COUNTRY_RESEARCH_DOMAIN_COUNT; ++index) {
        const uint32_t domain = order[index];
        if (queue_lengths[domain] <= 0 || weights[domain] <= 0) continue;
        ++extra[domain];
        --leftover;
    }
    for (uint32_t domain = 0; domain < COUNTRY_RESEARCH_DOMAIN_COUNT; ++domain)
        allocation.shares[domain] += extra[domain];
}

int64_t country_effective_research_cost(
        int64_t base_cost, double cost_factor) noexcept {
    if (base_cost < 1) base_cost = 1;
    if (!(cost_factor > 0.0) || !std::isfinite(cost_factor))
        cost_factor = 1.0;
    const double scaled = static_cast<double>(base_cost) * cost_factor;
    if (!std::isfinite(scaled) || scaled >= static_cast<double>(
            std::numeric_limits<int64_t>::max()))
        return std::numeric_limits<int64_t>::max();
    return std::max<int64_t>(1, static_cast<int64_t>(std::llround(scaled)));
}

CountryResearchProgress country_advance_research_progress(
        int64_t progress, int64_t base_cost, double cost_factor,
        double efficiency, int64_t available_points) noexcept {
    CountryResearchProgress result;
    if (progress < 0 || available_points < 0 || base_cost < 0)
        return result;
    result.valid = true;
    result.effective_cost = country_effective_research_cost(
        base_cost, cost_factor);
    result.remaining = std::max<int64_t>(
        0, result.effective_cost - progress);
    if (result.remaining == 0) {
        result.completed = true;
        return result;
    }
    if (!(efficiency > 0.0) || !std::isfinite(efficiency))
        efficiency = 1.0;
    const double spend_as_double = std::ceil(
        static_cast<double>(result.remaining) / std::max(0.000001, efficiency));
    result.spend_needed = spend_as_double >= static_cast<double>(
            std::numeric_limits<int64_t>::max())
        ? std::numeric_limits<int64_t>::max()
        : std::max<int64_t>(1, static_cast<int64_t>(spend_as_double));
    result.spend = std::min(available_points, result.spend_needed);
    if (result.spend <= 0) return result;
    const double gain_as_double = std::floor(
        static_cast<double>(result.spend) * efficiency);
    const int64_t gain = gain_as_double >= static_cast<double>(
            std::numeric_limits<int64_t>::max())
        ? std::numeric_limits<int64_t>::max()
        : static_cast<int64_t>(gain_as_double);
    result.progress_gain = std::min<int64_t>(
        result.remaining, std::max<int64_t>(1, gain));
    result.completed = progress + result.progress_gain >= result.effective_cost;
    return result;
}

namespace {
constexpr uint32_t CPD2_MAGIC = 0x32445043u;
constexpr uint32_t PKCN_MAGIC = 0x4e434b50u;
constexpr uint32_t MAX_PROTOCOL_RECORDS = 1000000u;
constexpr uint32_t MAX_REASON_BYTES = 4096u;
constexpr uint32_t MAX_CANONICAL_BYTES = 64u * 1024u * 1024u;

void append_u8(std::vector<uint8_t> &out, uint8_t value) {
    out.push_back(value);
}

void append_u32(std::vector<uint8_t> &out, uint32_t value) {
    for (uint32_t i = 0; i < 4; ++i)
        out.push_back(static_cast<uint8_t>((value >> (i * 8u)) & 0xffu));
}

void append_u64(std::vector<uint8_t> &out, uint64_t value) {
    for (uint32_t i = 0; i < 8; ++i)
        out.push_back(static_cast<uint8_t>((value >> (i * 8u)) & 0xffu));
}

void append_i64(std::vector<uint8_t> &out, int64_t value) {
    append_u64(out, static_cast<uint64_t>(value));
}

void append_string(std::vector<uint8_t> &out, const std::string &value) {
    append_u32(out, static_cast<uint32_t>(value.size()));
    out.insert(out.end(), value.begin(), value.end());
}

bool read_u8(const uint8_t *bytes, size_t size, size_t &cursor, uint8_t &out) {
    if (cursor >= size) return false;
    out = bytes[cursor++];
    return true;
}

bool read_u32(const uint8_t *bytes, size_t size, size_t &cursor, uint32_t &out) {
    if (cursor > size || size - cursor < 4u) return false;
    out = static_cast<uint32_t>(bytes[cursor]) |
        (static_cast<uint32_t>(bytes[cursor + 1u]) << 8u) |
        (static_cast<uint32_t>(bytes[cursor + 2u]) << 16u) |
        (static_cast<uint32_t>(bytes[cursor + 3u]) << 24u);
    cursor += 4u;
    return true;
}

bool read_u64(const uint8_t *bytes, size_t size, size_t &cursor, uint64_t &out) {
    if (cursor > size || size - cursor < 8u) return false;
    out = 0;
    for (uint32_t i = 0; i < 8; ++i)
        out |= static_cast<uint64_t>(bytes[cursor + i]) << (i * 8u);
    cursor += 8u;
    return true;
}

bool read_i64(const uint8_t *bytes, size_t size, size_t &cursor, int64_t &out) {
    uint64_t bits = 0;
    if (!read_u64(bytes, size, cursor, bits)) return false;
    std::memcpy(&out, &bits, sizeof(out));
    return true;
}

bool read_string(const uint8_t *bytes, size_t size, size_t &cursor,
                 std::string &out) {
    uint32_t count = 0;
    if (!read_u32(bytes, size, cursor, count) || count > MAX_REASON_BYTES ||
        cursor > size || count > size - cursor)
        return false;
    out.assign(reinterpret_cast<const char *>(bytes + cursor), count);
    cursor += count;
    return true;
}

void append_receipt(std::vector<uint8_t> &out,
                    const CountryCommandReceipt &receipt) {
    append_u64(out, receipt.request_id);
    append_u32(out, receipt.producer_id);
    append_u64(out, receipt.sequence);
    append_i64(out, receipt.effective_day);
    append_u64(out, receipt.generation);
    append_u8(out, static_cast<uint8_t>(receipt.code));
    append_string(out, receipt.reason);
    append_i64(out, receipt.transferred);
}

bool read_receipt(const uint8_t *bytes, size_t size, size_t &cursor,
                  CountryCommandReceipt &out, uint32_t revision) {
    uint8_t code = 0;
    if (!read_u64(bytes, size, cursor, out.request_id) ||
        !read_u32(bytes, size, cursor, out.producer_id) ||
        !read_u64(bytes, size, cursor, out.sequence) ||
        !read_i64(bytes, size, cursor, out.effective_day) ||
        !read_u64(bytes, size, cursor, out.generation) ||
        !read_u8(bytes, size, cursor, code) ||
        !read_string(bytes, size, cursor, out.reason) ||
        (revision >= 2 && !read_i64(bytes, size, cursor, out.transferred)))
        return false;
    if (code > static_cast<uint8_t>(
                   CountryCommandReceiptCode::REJECTED_AT_EXECUTION))
        return false;
    out.code = static_cast<CountryCommandReceiptCode>(code);
    return true;
}

bool read_pkcn_header(const std::vector<uint8_t> &bytes, uint32_t &schema,
                      uint64_t &catalog_hash, uint64_t &generation,
                      int64_t &committed_day, uint64_t &watermark) {
    size_t cursor = 0;
    uint32_t magic = 0;
    return read_u32(bytes.data(), bytes.size(), cursor, magic) &&
        magic == PKCN_MAGIC &&
        read_u32(bytes.data(), bytes.size(), cursor, schema) &&
        read_u64(bytes.data(), bytes.size(), cursor, catalog_hash) &&
        read_u64(bytes.data(), bytes.size(), cursor, generation) &&
        read_i64(bytes.data(), bytes.size(), cursor, committed_day) &&
        read_u64(bytes.data(), bytes.size(), cursor, watermark);
}
} // namespace

uint64_t country_checkpoint_checksum(const uint8_t *bytes, size_t size) noexcept {
    uint64_t hash = 1469598103934665603ull;
    if (bytes == nullptr) return hash;
    for (size_t i = 0; i < size; ++i) {
        hash ^= static_cast<uint64_t>(bytes[i]);
        hash *= 1099511628211ull;
    }
    return hash;
}

bool validate_country_core_checkpoint(const CountryCoreCheckpoint &checkpoint,
                                      std::string &error) {
    error.clear();
    if (checkpoint.abi_version != COUNTRY_CHECKPOINT_ABI_VERSION) {
        error = "country_checkpoint_abi_incompatible";
        return false;
    }
    // v14 adds annexed (inactive) country records; v11..v13 PKCN payloads
    // remain decodable by NativeCountryRuntime::decode_save.
    if (checkpoint.country_schema_version < COUNTRY_CHECKPOINT_SCHEMA_MIN_VERSION ||
        checkpoint.country_schema_version > COUNTRY_CHECKPOINT_SCHEMA_VERSION) {
        error = "country_checkpoint_schema_incompatible";
        return false;
    }
    if (checkpoint.session_epoch == 0 || checkpoint.catalog_hash == 0 ||
        checkpoint.generation == 0 || checkpoint.committed_day < -1 ||
        checkpoint.next_event_id == 0 || checkpoint.next_boundary_id == 0) {
        error = "country_checkpoint_header_invalid";
        return false;
    }
    if (checkpoint.compatibility_pkcn.size() > MAX_CANONICAL_BYTES) {
        error = "country_checkpoint_compatibility_payload_invalid"; return false;
    }
    if (checkpoint.canonical_pkcn.empty() ||
        checkpoint.canonical_pkcn.size() > MAX_CANONICAL_BYTES) {
        error = "country_checkpoint_payload_invalid";
        return false;
    }
    uint32_t schema = 0;
    uint64_t catalog = 0;
    uint64_t generation = 0;
    int64_t day = -1;
    uint64_t watermark = 0;
    if (!read_pkcn_header(checkpoint.canonical_pkcn, schema, catalog,
                          generation, day, watermark) ||
        schema != checkpoint.country_schema_version ||
        catalog != checkpoint.catalog_hash ||
        generation != checkpoint.generation ||
        day != checkpoint.committed_day ||
        watermark != checkpoint.command_watermark) {
        error = "country_checkpoint_pkcn_header_mismatch";
        return false;
    }
    if (checkpoint.pending_protocol.size() > MAX_PROTOCOL_RECORDS ||
        checkpoint.request_states.size() > MAX_PROTOCOL_RECORDS ||
        checkpoint.terminal_receipts.size() > MAX_PROTOCOL_RECORDS) {
        error = "country_checkpoint_protocol_count_invalid";
        return false;
    }
    std::unordered_set<uint64_t> pending_orders;
    std::unordered_set<uint64_t> pending_requests;
    for (const CountryPendingCommandProtocol &entry :
         checkpoint.pending_protocol) {
        if (entry.submit_order == 0 || entry.request_id == 0 ||
            entry.submit_order > checkpoint.command_watermark ||
            !pending_orders.insert(entry.submit_order).second ||
            !pending_requests.insert(entry.request_id).second) {
            error = "country_checkpoint_pending_protocol_invalid";
            return false;
        }
    }
    std::unordered_map<uint64_t, CountryCommandReceiptCode> state_codes;
    for (const CountryCommandReceipt &receipt : checkpoint.request_states) {
        if (receipt.request_id == 0 || receipt.effective_day < 0 ||
            receipt.reason.size() > MAX_REASON_BYTES ||
            receipt.transferred < 0 || (receipt.transferred && receipt.code != CountryCommandReceiptCode::COMMITTED) ||
            !state_codes.emplace(receipt.request_id, receipt.code).second) {
            error = "country_checkpoint_request_state_invalid";
            return false;
        }
    }
    for (uint64_t request_id : pending_requests) {
        const auto found = state_codes.find(request_id);
        if (found == state_codes.end() ||
            found->second != CountryCommandReceiptCode::ACCEPTED) {
            error = "country_checkpoint_pending_receipt_missing";
            return false;
        }
    }
    std::unordered_set<uint64_t> terminal_requests;
    terminal_requests.reserve(checkpoint.terminal_receipts.size());
    for (const CountryCommandReceipt &receipt : checkpoint.terminal_receipts) {
        const auto found = state_codes.find(receipt.request_id);
        if (receipt.request_id == 0 || receipt.effective_day < 0 ||
            receipt.reason.size() > MAX_REASON_BYTES ||
            (receipt.code != CountryCommandReceiptCode::COMMITTED &&
             receipt.code != CountryCommandReceiptCode::REJECTED_AT_EXECUTION) ||
            !terminal_requests.insert(receipt.request_id).second ||
            found == state_codes.end() || found->second != receipt.code) {
            error = "country_checkpoint_terminal_receipt_invalid";
            return false;
        }
        const auto state_it = std::find_if(
            checkpoint.request_states.begin(), checkpoint.request_states.end(),
            [&](const CountryCommandReceipt &state) {
                return state.request_id == receipt.request_id;
            });
        if (state_it == checkpoint.request_states.end() ||
            state_it->producer_id != receipt.producer_id ||
            state_it->transferred != receipt.transferred ||
            state_it->sequence != receipt.sequence ||
            state_it->effective_day != receipt.effective_day) {
            error = "country_checkpoint_terminal_identity_mismatch";
            return false;
        }
    }
    return true;
}

bool encode_country_core_checkpoint(const CountryCoreCheckpoint &checkpoint,
                                    std::vector<uint8_t> &out,
                                    std::string &error) {
    if (!validate_country_core_checkpoint(checkpoint, error)) return false;
    out.clear();
    out.reserve(128u + checkpoint.canonical_pkcn.size() +
        checkpoint.pending_protocol.size() * 28u);
    append_u32(out, CPD2_MAGIC);
    append_u32(out, checkpoint.abi_version);
    append_u32(out, checkpoint.country_schema_version);
    append_u32(out, 2u); // CPD2 payload revision 2: committed transfer quantities.
    append_u64(out, checkpoint.session_epoch);
    append_u64(out, checkpoint.catalog_hash);
    append_u64(out, checkpoint.generation);
    append_i64(out, checkpoint.committed_day);
    append_u64(out, checkpoint.business_state_hash);
    append_u64(out, checkpoint.command_watermark);
    append_u64(out, checkpoint.next_event_id);
    append_u64(out, checkpoint.next_boundary_id);
    append_u32(out, static_cast<uint32_t>(checkpoint.canonical_pkcn.size()));
    append_u64(out, country_checkpoint_checksum(checkpoint.canonical_pkcn.data(),
                                                checkpoint.canonical_pkcn.size()));
    out.insert(out.end(), checkpoint.canonical_pkcn.begin(),
               checkpoint.canonical_pkcn.end());
    append_u32(out, static_cast<uint32_t>(checkpoint.pending_protocol.size()));
    for (const CountryPendingCommandProtocol &entry : checkpoint.pending_protocol) {
        append_u64(out, entry.submit_order);
        append_u64(out, entry.request_id);
        append_u32(out, entry.producer_id);
        append_u64(out, entry.observed_generation);
    }
    append_u32(out, static_cast<uint32_t>(checkpoint.request_states.size()));
    for (const CountryCommandReceipt &receipt : checkpoint.request_states)
        append_receipt(out, receipt);
    append_u32(out, static_cast<uint32_t>(checkpoint.terminal_receipts.size()));
    for (const CountryCommandReceipt &receipt : checkpoint.terminal_receipts)
        append_receipt(out, receipt);
    append_u32(out, static_cast<uint32_t>(checkpoint.compatibility_pkcn.size()));
    out.insert(out.end(), checkpoint.compatibility_pkcn.begin(), checkpoint.compatibility_pkcn.end());
    out.insert(out.end(), checkpoint.effect_adapter.begin(), checkpoint.effect_adapter.end());
    append_u64(out, country_checkpoint_checksum(out.data(), out.size()));
    return true;
}

bool decode_country_core_checkpoint(const uint8_t *bytes, size_t size,
                                    CountryCoreCheckpoint &out,
                                    std::string &error) {
    error.clear();
    constexpr size_t MIN_BYTES = 104u;
    if (bytes == nullptr || size < MIN_BYTES ||
        size > static_cast<size_t>(MAX_CANONICAL_BYTES) + 256u * 1024u * 1024u) {
        error = "country_checkpoint_truncated";
        return false;
    }
    size_t checksum_cursor = size - sizeof(uint64_t);
    uint64_t encoded_checksum = 0;
    if (!read_u64(bytes, size, checksum_cursor, encoded_checksum) ||
        encoded_checksum != country_checkpoint_checksum(bytes, size - sizeof(uint64_t))) {
        error = "country_checkpoint_checksum_failed";
        return false;
    }
    CountryCoreCheckpoint parsed;
    size_t cursor = 0;
    uint32_t magic = 0;
    uint32_t flags = 0;
    uint32_t payload_size = 0;
    uint64_t payload_checksum = 0;
    if (!read_u32(bytes, size, cursor, magic) || magic != CPD2_MAGIC ||
        !read_u32(bytes, size, cursor, parsed.abi_version) ||
        !read_u32(bytes, size, cursor, parsed.country_schema_version) ||
        !read_u32(bytes, size, cursor, flags) ||
        !read_u64(bytes, size, cursor, parsed.session_epoch) ||
        !read_u64(bytes, size, cursor, parsed.catalog_hash) ||
        !read_u64(bytes, size, cursor, parsed.generation) ||
        !read_i64(bytes, size, cursor, parsed.committed_day) ||
        !read_u64(bytes, size, cursor, parsed.business_state_hash) ||
        !read_u64(bytes, size, cursor, parsed.command_watermark) ||
        !read_u64(bytes, size, cursor, parsed.next_event_id) ||
        !read_u64(bytes, size, cursor, parsed.next_boundary_id) ||
        !read_u32(bytes, size, cursor, payload_size) ||
        !read_u64(bytes, size, cursor, payload_checksum)) {
        error = "country_checkpoint_header_invalid";
        return false;
    }
    if (flags != 1u && flags != 2u) { error = "country_checkpoint_payload_version_invalid"; return false; }
    if (payload_size == 0 || payload_size > MAX_CANONICAL_BYTES ||
        cursor > size - sizeof(uint64_t) ||
        payload_size > size - sizeof(uint64_t) - cursor) {
        error = "country_checkpoint_payload_invalid";
        return false;
    }
    parsed.canonical_pkcn.assign(bytes + cursor, bytes + cursor + payload_size);
    cursor += payload_size;
    if (country_checkpoint_checksum(parsed.canonical_pkcn.data(),
                                    parsed.canonical_pkcn.size()) != payload_checksum) {
        error = "country_checkpoint_payload_checksum_failed";
        return false;
    }
    uint32_t count = 0;
    if (!read_u32(bytes, size, cursor, count) || count > MAX_PROTOCOL_RECORDS) {
        error = "country_checkpoint_pending_protocol_invalid";
        return false;
    }
    parsed.pending_protocol.resize(count);
    for (CountryPendingCommandProtocol &entry : parsed.pending_protocol) {
        if (!read_u64(bytes, size, cursor, entry.submit_order) ||
            !read_u64(bytes, size, cursor, entry.request_id) ||
            !read_u32(bytes, size, cursor, entry.producer_id) ||
            !read_u64(bytes, size, cursor, entry.observed_generation)) {
            error = "country_checkpoint_pending_protocol_truncated";
            return false;
        }
    }
    if (!read_u32(bytes, size, cursor, count) || count > MAX_PROTOCOL_RECORDS) {
        error = "country_checkpoint_request_state_invalid";
        return false;
    }
    parsed.request_states.resize(count);
    for (CountryCommandReceipt &receipt : parsed.request_states) {
        if (!read_receipt(bytes, size - sizeof(uint64_t), cursor, receipt, flags)) {
            error = "country_checkpoint_request_state_truncated";
            return false;
        }
    }
    if (!read_u32(bytes, size, cursor, count) || count > MAX_PROTOCOL_RECORDS) {
        error = "country_checkpoint_terminal_receipt_invalid";
        return false;
    }
    parsed.terminal_receipts.resize(count);
    for (CountryCommandReceipt &receipt : parsed.terminal_receipts) {
        if (!read_receipt(bytes, size - sizeof(uint64_t), cursor, receipt, flags)) {
            error = "country_checkpoint_terminal_receipt_truncated";
            return false;
        }
    }
    if (!read_u32(bytes, size, cursor, count) || count > MAX_CANONICAL_BYTES ||
        cursor > size - sizeof(uint64_t) || count > size - sizeof(uint64_t) - cursor) {
        error = "country_checkpoint_compatibility_payload_invalid"; return false;
    }
    parsed.compatibility_pkcn.assign(bytes + cursor, bytes + cursor + count);
    cursor += count;
    parsed.effect_adapter.assign(bytes + cursor, bytes + size - sizeof(uint64_t));
    parsed.checkpoint_hash = encoded_checksum;
    if (!validate_country_core_checkpoint(parsed, error)) return false;
    out = std::move(parsed);
    return true;
}

// ---------------------------------------------------------------------------
// TEST-ONLY seam (declared in the header, next to the codec it serves).
//
// `encode_country_core_checkpoint` validates before it writes, so a wrong-ABI checkpoint
// can never become bytes; and the only production decode site is the host-internal
// `pending_country_checkpoint`. That left the ABI/schema refusals unreachable from a
// test. Minting the smallest LEGAL checkpoint here lets a test encode a good container,
// flip one field, re-seal the trailing checksum and assert the exact refusal from
// `decode_country_core_checkpoint` -- the same function a restore walks.
//
// It builds an object only. No runtime state, no bypass: the value returned has already
// passed `validate_country_core_checkpoint`.
// ---------------------------------------------------------------------------
bool country_checkpoint_minimal_valid_for_test(CountryCoreCheckpoint &out,
                                               std::string &error) {
    error.clear();
    CountryCoreCheckpoint checkpoint;
    checkpoint.abi_version = COUNTRY_CHECKPOINT_ABI_VERSION;
    checkpoint.country_schema_version = COUNTRY_CHECKPOINT_SCHEMA_VERSION;
    // Only the fields the validator requires are non-default. Setting the rest would
    // make "the smallest legal checkpoint" a lie and hide which fields are mandatory.
    checkpoint.session_epoch = 1;
    checkpoint.catalog_hash = 0x0123456789abcdefull;
    checkpoint.generation = 1;
    checkpoint.committed_day = 0;
    checkpoint.command_watermark = 0;
    checkpoint.next_event_id = 1;
    checkpoint.next_boundary_id = 1;
    // The PKCN header is cross-checked field by field against the CPD2 header, so the
    // payload has to be a real (if empty) PKCN body. Written with the same `append_*`
    // helpers the encoder uses, so this cannot drift from the container layout.
    std::vector<uint8_t> pkcn;
    append_u32(pkcn, PKCN_MAGIC);
    append_u32(pkcn, checkpoint.country_schema_version);
    append_u64(pkcn, checkpoint.catalog_hash);
    append_u64(pkcn, checkpoint.generation);
    append_i64(pkcn, checkpoint.committed_day);
    append_u64(pkcn, checkpoint.command_watermark);
    checkpoint.canonical_pkcn = std::move(pkcn);
    if (!validate_country_core_checkpoint(checkpoint, error)) return false;
    out = std::move(checkpoint);
    return true;
}

const char *country_core_step_status_name(CountryCoreStepStatus status) {
    switch (status) {
    case CountryCoreStepStatus::PROGRESS: return "progress";
    case CountryCoreStepStatus::NEED_PEER_RESULTS: return "need_peer_results";
    case CountryCoreStepStatus::BOUNDARY_COMMITTED: return "boundary_committed";
    case CountryCoreStepStatus::DAY_QUIESCENT: return "day_quiescent";
    case CountryCoreStepStatus::REJECTED: return "rejected";
    case CountryCoreStepStatus::FAULTED: return "faulted";
    case CountryCoreStepStatus::OFF: return "off";
    }
    return "faulted";
}

} // namespace pk
