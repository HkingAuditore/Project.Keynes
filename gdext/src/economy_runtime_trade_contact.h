#pragma once

#include <array>
#include <cstdint>
#include <string_view>

namespace pk {

// Matches TriggerResearchDefinitions.CONTACT_RULES row indices 0..18.
inline constexpr size_t TRADE_CONTACT_RULE_COUNT = 19;

inline constexpr std::array<const char *, TRADE_CONTACT_RULE_COUNT>
    kTradeContactSignalIds{{
        "contact.maize",           // 0
        "contact.wheat",           // 1
        "contact.rice",            // 2
        "contact.potato",          // 3
        "contact.cotton",          // 4
        "contact.flax",            // 5
        "contact.spice",           // 6
        "contact.rubber",          // 7
        "contact.tin",             // 8
        "contact.maritime_vessel", // 9
        "contact.bast_fiber",      // 10
        "contact.medicinal_herb",  // 11
        "contact.copper",          // 12
        "contact.iron",            // 13
        "contact.coal",            // 14
        "contact.horse",           // 15
        "contact.clay",            // 16
        "contact.salt",            // 17
        "contact.oil",             // 18
    }};

// Shared single-source mapping from good id to TriggerResearchDefinitions.CONTACT_RULES index.
inline int32_t trade_contact_rule_for_good(std::string_view good_id) noexcept {
    if (good_id == "grain") return 1;
    if (good_id == "rice_grain") return 2;
    if (good_id == "potatoes") return 3;
    if (good_id == "cotton_fiber") return 4;
    if (good_id == "flax_fiber") return 5;
    if (good_id == "spices") return 6;
    if (good_id == "natural_rubber") return 7;
    if (good_id == "oceanic_vessels") return 9;
    if (good_id == "medicinal_herbs") return 11;
    if (good_id == "copper_ore" || good_id == "copper" ||
        good_id == "copper_tools") return 12;
    if (good_id == "iron_ore" || good_id == "wrought_iron" ||
        good_id == "steel" || good_id == "tools") return 13;
    if (good_id == "coal") return 14;
    if (good_id == "horses") return 15;
    if (good_id == "clay" || good_id == "adobe_brick" ||
        good_id == "pottery" || good_id == "bricks") return 16;
    if (good_id == "salt") return 17;
    if (good_id == "crude_oil" || good_id == "refined_fuel") return 18;
    return -1;
}

} // namespace pk
