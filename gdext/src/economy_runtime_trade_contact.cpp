#include "economy_runtime.h"
#include "economy_runtime_trade_contact.h"

#include <algorithm>
#include <array>
#include <cstdint>
#include <utility>
#include <vector>

namespace pk {

namespace {

struct ContactGoodEntry {
    int32_t good = -1;
    int32_t rule = -1;
    int32_t signal_id = -1;
};

struct ForeignMarketStock {
    int32_t market = -1;
    int32_t country = -1;
    int32_t anchor = -1;
    int32_t cell_begin = 0;
    int32_t cell_end = 0;
    std::vector<ContactGoodEntry> stocked_goods;
};

} // namespace

void NativeEconomyRuntime::publish_trade_market_contact_facts() {
    if (!_bootstrapped || _country_runtime == nullptr || !_trade_topology.ready)
        return;
    const int32_t country_count = std::min(
        _epoch_country_count,
        static_cast<int32_t>(_epoch_country_handles.size()));
    const int32_t market_count = market_store().market_count.get();
    const int32_t good_count = market_store().good_count.get();
    const int32_t cell_count = _cell_count.get();
    if (country_count <= 1 || market_count <= 1 || good_count <= 0 ||
        cell_count <= 0 ||
        _epoch_cell_country.size() != static_cast<size_t>(cell_count))
        return;

    std::vector<ContactGoodEntry> contact_goods;
    contact_goods.reserve(32);
    const int32_t limit_goods = std::min(
        good_count, static_cast<int32_t>(_good_ids.size()));
    for (int32_t good = 0; good < limit_goods; ++good) {
        const int32_t rule = trade_contact_rule_for_good(_good_ids[static_cast<size_t>(good)]);
        if (rule < 0 || static_cast<size_t>(rule) >= _contact_signal_ids.size())
            continue;
        const int32_t sig_id = _contact_signal_ids[static_cast<size_t>(rule)];
        if (sig_id < 0) continue;
        contact_goods.push_back({good, rule, sig_id});
    }
    if (contact_goods.empty()) return;

    const bool has_market_cells =
        _market_cell_offsets.size() == static_cast<size_t>(market_count + 1);
    const bool fog_gated = _epoch_trade_vision_gated &&
        _epoch_cell_visible.size() == static_cast<size_t>(cell_count) &&
        _epoch_cell_explored.size() == static_cast<size_t>(cell_count);

    // Pre-collect foreign markets that currently hold at least one contact good.
    std::vector<ForeignMarketStock> active_markets;
    std::vector<std::vector<int32_t>> country_markets(static_cast<size_t>(country_count));
    for (int32_t market = 0; market < market_count; ++market) {
        const int32_t anchor = market_anchor_cell(market);
        if (anchor < 0 || anchor >= cell_count) continue;
        const int32_t owner = _epoch_cell_country[static_cast<size_t>(anchor)];
        if (owner < 0 || owner >= country_count ||
            _epoch_country_handles[static_cast<size_t>(owner)] == 0)
            continue;
        country_markets[static_cast<size_t>(owner)].push_back(market);

        ForeignMarketStock entry;
        entry.market = market;
        entry.country = owner;
        entry.anchor = anchor;
        if (has_market_cells) {
            entry.cell_begin = _market_cell_offsets[static_cast<size_t>(market)];
            entry.cell_end = _market_cell_offsets[static_cast<size_t>(market + 1)];
        }
        for (const ContactGoodEntry &cg : contact_goods) {
            const int64_t stock = market_store().stock[market_store().index(market, cg.good)];
            if (stock > 0) entry.stocked_goods.push_back(cg);
        }
        if (!entry.stocked_goods.empty()) active_markets.push_back(std::move(entry));
    }
    if (active_markets.empty()) return;

    auto market_cell_visible_or_explored = [&](const ForeignMarketStock &m) -> int32_t {
        if (!fog_gated) return m.anchor;
        if (has_market_cells && m.cell_end > m.cell_begin) {
            for (int32_t k = m.cell_begin; k < m.cell_end; ++k) {
                const int32_t cell = _market_cells[static_cast<size_t>(k)];
                if (cell >= 0 && cell < cell_count &&
                    (_epoch_cell_explored[static_cast<size_t>(cell)] != 0 ||
                     _epoch_cell_visible[static_cast<size_t>(cell)] != 0)) {
                    return cell;
                }
            }
            return -1;
        }
        return (_epoch_cell_explored[static_cast<size_t>(m.anchor)] != 0 ||
                _epoch_cell_visible[static_cast<size_t>(m.anchor)] != 0)
            ? m.anchor : -1;
    };

    auto market_shares_component = [&](const ForeignMarketStock &m, uint8_t cap,
                                       const std::vector<int32_t> &own_components) -> bool {
        auto matches = [&](int32_t comp) {
            return comp >= 0 &&
                std::binary_search(own_components.begin(), own_components.end(), comp);
        };
        if (matches(trade_component_for(m.anchor, cap))) return true;
        if (has_market_cells && m.cell_end > m.cell_begin) {
            for (int32_t k = m.cell_begin; k < m.cell_end; ++k) {
                if (matches(trade_component_for(_market_cells[static_cast<size_t>(k)], cap)))
                    return true;
            }
        }
        return false;
    };

    std::vector<int32_t> own_components;
    for (int32_t country = 0; country < country_count; ++country) {
        const uint64_t country_handle = _epoch_country_handles[static_cast<size_t>(country)];
        if (country_handle == 0) continue;
        const auto &own_markets = country_markets[static_cast<size_t>(country)];
        if (own_markets.empty()) continue;

        uint32_t already_known_mask = 0;
        bool has_unknown = false;
        for (const ContactGoodEntry &cg : contact_goods) {
            const uint32_t bit = uint32_t{1} << cg.rule;
            if ((already_known_mask & bit) != 0) continue;
            if (cg.signal_id >= 0 &&
                country_reads().has_research_signal(country, cg.signal_id)) {
                already_known_mask |= bit;
            } else {
                has_unknown = true;
            }
        }
        if (!has_unknown) continue;

        const uint8_t cap = water_capability_for_country(country, true);
        own_components.clear();
        int32_t own_anchor = -1;
        for (const int32_t m : own_markets) {
            const int32_t anchor = market_anchor_cell(m);
            if (anchor < 0 || anchor >= cell_count) continue;
            if (own_anchor < 0) own_anchor = anchor;
            const int32_t comp = trade_component_for(anchor, cap);
            if (comp >= 0) own_components.push_back(comp);
            if (has_market_cells) {
                const int32_t begin = _market_cell_offsets[static_cast<size_t>(m)];
                const int32_t end = _market_cell_offsets[static_cast<size_t>(m + 1)];
                for (int32_t k = begin; k < end; ++k) {
                    const int32_t c_comp = trade_component_for(_market_cells[static_cast<size_t>(k)], cap);
                    if (c_comp >= 0) own_components.push_back(c_comp);
                }
            }
        }
        if (own_components.empty() || own_anchor < 0) continue;
        std::sort(own_components.begin(), own_components.end());
        own_components.erase(
            std::unique(own_components.begin(), own_components.end()), own_components.end());

        uint32_t emitted_mask = 0;
        const bool is_player = country == _epoch_player_country_slot;
        for (const ForeignMarketStock &fm : active_markets) {
            if (fm.country == country) continue;
            if (_epoch_diplomacy_trade_policy.is_embargoed(country, fm.country)) continue;
            int32_t witness_cell = fm.anchor;
            if (is_player) {
                witness_cell = market_cell_visible_or_explored(fm);
                if (witness_cell < 0) continue;
            } else if (!trade_vision_allows_pair(own_anchor, fm.anchor)) {
                continue;
            }
            if (!market_shares_component(fm, cap, own_components)) continue;
            for (const ContactGoodEntry &cg : fm.stocked_goods) {
                const uint32_t bit = uint32_t{1} << cg.rule;
                if ((already_known_mask & bit) != 0 || (emitted_mask & bit) != 0)
                    continue;
                emitted_mask |= bit;
                CommittedGameplayFact contact;
                contact.kind = GAMEPLAY_FACT_TECHNOLOGY_CONTACT;
                contact.cell = witness_cell;
                contact.entity_handle = country_handle;
                contact.entity_id = country;
                contact.value = 1;
                contact.payload = {cg.rule, fm.country, country, cg.good};
                _staging_gameplay_facts.push_back(contact);
            }
        }
    }
}

} // namespace pk
