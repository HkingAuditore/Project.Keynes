#pragma once

#include "military_core.h"

namespace pk {
// Identical holder resolution for delivery and inspection. Never expose the
// composite stock holder or a recycled army slot as a map cell.
int32_t shipment_dest_cell(const MilitaryCore &core, const MilitaryShipment &shipment);
} // namespace pk
