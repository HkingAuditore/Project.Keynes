#pragma once
#include "economy_api.h"
#include "runtime_economy_pod.h"

namespace pk {
// An ACK releases one existing terminal, never a new business operation.
// Admission and EQC1 restore must agree on what earns a cleanup slot.
inline bool economy_ack_matches(const RuntimeEconomyPodCommand &ack, const RuntimeEconomyPodReceipt *source) {
    if (!source || source->code != RuntimeEconomyCommandReceiptCode::Committed ||
        ack.payload0 <= 0 || uint64_t(ack.payload0) != source->request_id || ack.payload2 ||
        ack.target_cell != -1 || ack.target_country || ack.target_cohort || ack.target_building || ack.submit_order)
        return false;
    if (!ack.payload1) return source->opcode == EconomyApi::COMMAND_MILITARY_PURCHASE;
    if (ack.payload1 != EconomyApi::COMMAND_MILITARY_CONVERSION_RECEIPT) return false;
    return source->opcode == EconomyApi::COMMAND_MILITARY_CONVERT_COHORT ||
        source->opcode == EconomyApi::COMMAND_ADD_POPULATION ||
        (source->opcode >= EconomyApi::COMMAND_ARMY_EMBARK && source->opcode <= EconomyApi::COMMAND_ARMY_SPLIT_LANES);
}
} // namespace pk
