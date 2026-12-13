#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace pk {

// One expedition cargo purchase may cross the Country worker boundary.
// Keep its wire identity and market application state until the Country
// terminal is observed; otherwise preparation re-enqueues the same order
// every day and the expedition cargo never grows.
struct EconomyExpeditionPurchase {
    bool active = false;
    int32_t phase = 0; // 1=market purchase, 4=market apply, 5=treasury transfer, 6=peer ack
    int32_t expedition = -1;
    int32_t source_cell = -1;
    int32_t market = -1;
    int32_t good = -1;
    uint8_t cargo_flags = 0;
    int64_t quantity = 0;
    int64_t cash = 0;
    uint64_t transaction_id = 0;
    uint64_t session_epoch = 0;
    uint64_t country_generation = 0;
    uint64_t peer_generation = 0;
    uint64_t pending_request_id = 0;
    bool host_peer = false;
    bool market_applied = false;
    // Set once the treasury cash paid for this cargo is booked as a non-tax
    // fiscal outflow: phase 4 can be retried on country backpressure.
    bool cash_booked = false;
    std::size_t merchant_cursor = 0;
    int64_t merchant_population = 0;
    int64_t merchant_population_prefix = 0;
    int64_t merchant_distributed = 0;
    int64_t started_day = -1;
    std::vector<int32_t> living_merchants;
    // Frozen at start: the Country terminal arrives days later, after
    // merchant populations may have changed.
    std::vector<int64_t> merchant_weights;
    std::string last_error;
};

} // namespace pk
