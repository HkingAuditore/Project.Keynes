#pragma once

#include <cstdint>
#include <map>
#include <utility>
#include <vector>

namespace pk {
struct MilitaryOrderReceipts {
    // Same-day publication only. The council retains the assigned ID across days.
    struct Assignment { uint64_t country, id; int64_t caller; };
    std::vector<Assignment> assignments;
    std::map<std::pair<int32_t, uint64_t>, int64_t> trained_heads;
    // Replies to incoming proposals do not have a caller sequence. The two
    // receipts bridge the public proposal ID to the persisted cash intent ID.
    struct EnvoyAnswer { uint64_t country, proposal, payment = 0; bool accepted = false; };
    struct EnvoyPayment { uint64_t from, to, payment; bool paid; };
    std::vector<EnvoyAnswer> envoy_answers;
    std::vector<EnvoyPayment> envoy_payments;
};
} // namespace pk
