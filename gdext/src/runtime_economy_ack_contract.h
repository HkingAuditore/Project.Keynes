#pragma once
#include "economy_api.h"
#include "runtime_economy_pod.h"

namespace pk {
// Existing EQC1 per-vector wire limit, independent of the business quota.
constexpr uint32_t ECONOMY_CONTINUATION_ROW_LIMIT = 1u << 20;

// Match command_from_pod: ordinary population adjustments and untagged
// personnel rows never publish a result under the POD request identity.
inline bool economy_tagged_personnel(const RuntimeEconomyPodCommand &c) {
    return c.payload2 == EconomyApi::COMMAND_MILITARY_CONVERSION_RECEIPT &&
        c.request_id > 0 && c.request_id <= INT64_MAX &&
        ((c.opcode >= EconomyApi::COMMAND_ARMY_EMBARK && c.opcode <= EconomyApi::COMMAND_ARMY_SPLIT_LANES) ||
         (c.opcode == EconomyApi::COMMAND_ADD_POPULATION && c.payload0 < 0 && c.payload0 != INT64_MIN));
}
// Military has already removed these heads. Keep the D+1 debit in FIFO
// order, but do not charge it to the quota for optional business. Mode 0
// (survivor return) shares opcode 31 and never earns this exemption.
inline bool economy_formation_loss(const RuntimeEconomyPodCommand &c) {
    return c.opcode == EconomyApi::COMMAND_ARMY_DISEMBARK && c.payload1 == 1 &&
        economy_tagged_personnel(c) && c.target_country == -1 && c.target_cell >= 0 &&
        c.target_cohort != 0 && c.payload0 > 0 && !c.target_building && !c.submit_order;
}
inline uint8_t economy_result_kind(const RuntimeEconomyPodCommand &c) {
    if (c.request_id > INT64_MAX) return 0;
    if (c.opcode == EconomyApi::COMMAND_MILITARY_PURCHASE && (!c.submit_order || c.submit_order == c.request_id))
        return EconomyApi::COMMAND_MILITARY_PURCHASE_RECEIPT;
    if (c.opcode == EconomyApi::COMMAND_MILITARY_CONVERT_COHORT || economy_tagged_personnel(c))
        return EconomyApi::COMMAND_MILITARY_CONVERSION_RECEIPT;
    return 0;
}
inline bool economy_valid_result(const RuntimeEconomyPodReceipt &r) {
    if (!r.outstanding_receipt) return true;
    if (r.code != RuntimeEconomyCommandReceiptCode::Committed || r.request_id > INT64_MAX) return false;
    if (r.outstanding_receipt == EconomyApi::COMMAND_MILITARY_PURCHASE_RECEIPT)
        return r.opcode == EconomyApi::COMMAND_MILITARY_PURCHASE;
    return r.outstanding_receipt == EconomyApi::COMMAND_MILITARY_CONVERSION_RECEIPT &&
        (r.opcode == EconomyApi::COMMAND_MILITARY_CONVERT_COHORT || r.opcode == EconomyApi::COMMAND_ADD_POPULATION ||
         (r.opcode >= EconomyApi::COMMAND_ARMY_EMBARK && r.opcode <= EconomyApi::COMMAND_ARMY_SPLIT_LANES));
}
// An ACK releases one existing terminal, never a new business operation.
// Admission and EQC1 restore must agree on what earns a cleanup slot.
inline bool economy_ack_matches(const RuntimeEconomyPodCommand &ack, const RuntimeEconomyPodReceipt *source) {
    if (!source || source->code != RuntimeEconomyCommandReceiptCode::Committed ||
        ack.payload0 <= 0 || uint64_t(ack.payload0) != source->request_id || ack.payload2 ||
        ack.target_cell != -1 || ack.target_country || ack.target_cohort || ack.target_building || ack.submit_order)
        return false;
    return source->outstanding_receipt == (ack.payload1 ? EconomyApi::COMMAND_MILITARY_CONVERSION_RECEIPT :
        EconomyApi::COMMAND_MILITARY_PURCHASE_RECEIPT) &&
        (!ack.payload1 || ack.payload1 == EconomyApi::COMMAND_MILITARY_CONVERSION_RECEIPT);
}
} // namespace pk
