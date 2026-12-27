#include "economy_runtime.h"
#include "country_api.h"
#include "economy_runtime_variant_helpers.h"
#include "effect_runtime.h"
#include "trigger_runtime.h"

#include <algorithm>
#include <cmath>
#include <limits>
#include <numeric>
#include <map>
#include <tuple>
#include <set>

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/variant.hpp>

namespace pk {

using namespace godot;
using namespace variant_helpers;

#include "economy_runtime_queries_market_building_section_market.inc"

Dictionary NativeEconomyRuntime::fiscal_snapshot(int64_t country_handle) const {
    Dictionary out;
    const auto found = std::find(
        _epoch_country_handles.begin(), _epoch_country_handles.end(),
        static_cast<uint64_t>(country_handle));
    if (!_configured || found == _epoch_country_handles.end()) {
        out["ok"] = false;
        out["reason"] = !_configured ? "economy_not_configured" :
            "country_handle_invalid";
        return out;
    }
    const int32_t country = static_cast<int32_t>(
        found - _epoch_country_handles.begin());
    PackedStringArray kinds;
    for (const char *kind : {"income", "consumption", "business",
                             "import", "export"})
        kinds.push_back(kind);
    const auto pack = [&](const std::vector<int64_t> &source) {
        PackedInt64Array values;
        values.resize(CountryApi::TAX_KIND_COUNT);
        for (int32_t kind = 0;
             kind < CountryApi::TAX_KIND_COUNT; ++kind) {
            const size_t index = static_cast<size_t>(country) *
                CountryApi::TAX_KIND_COUNT + kind;
            values[kind] = index < source.size() ? source[index] : 0;
        }
        return values;
    };
    const PackedInt64Array bases = pack(_fiscal_last_bases);
    const PackedInt64Array assessed = pack(_fiscal_last_assessed);
    const PackedInt64Array collected = pack(_fiscal_last_collected);
    const PackedInt64Array requests = pack(_fiscal_last_requests);
    const PackedInt64Array reserved = pack(_fiscal_last_reserved);
    const PackedInt64Array paid = pack(_fiscal_last_paid);
    const PackedInt64Array unmet = pack(_fiscal_last_unmet);
    PackedInt32Array fulfillment_q16;
    fulfillment_q16.resize(CountryApi::TAX_KIND_COUNT);
    for (int32_t kind = 0;
         kind < CountryApi::TAX_KIND_COUNT; ++kind) {
        fulfillment_q16[kind] = requests[kind] <= 0
            ? (reserved[kind] <= 0 ? 0 : Q16_ONE)
            : static_cast<int32_t>(std::clamp<int64_t>(
                (paid[kind] * Q16_ONE) / requests[kind], 0, Q16_ONE));
    }
    out["ok"] = true;
    out["country_handle"] = country_handle;
    out["sample_day"] = _sample_day;
    // Presentation may carry the previous settlement forward on idle days.
    // Use committed cell dates, never zero amounts: a completed settlement can
    // legitimately collect/pay zero. This also survives save restoration.
    bool has_settlement = false;
    for (size_t cell = 0; cell < _cell_last_settlement_day.size() &&
            cell < _epoch_cell_country.size(); ++cell) {
        if (_epoch_cell_country[cell] == country && _sample_day >= 0 &&
                _cell_last_settlement_day[cell] == _sample_day) {
            has_settlement = true;
            break;
        }
    }
    out["has_settlement"] = has_settlement;
    out["tax_policy_version"] = static_cast<int64_t>(
        _epoch_tax_policy_version);
    out["tax_kinds"] = kinds;
    out["tax_base"] = bases;
    out["assessed"] = assessed;
    out["collected"] = collected;
    out["subsidy_requested"] = requests;
    out["subsidy_reserved"] = reserved;
    out["subsidy_paid"] = paid;
    out["subsidy_unmet"] = unmet;
    out["fulfillment_q16"] = fulfillment_q16;
    out["cumulative_tax_base"] = pack(_fiscal_cumulative_bases);
    out["cumulative_collected"] = pack(_fiscal_cumulative_collected);
    out["cumulative_subsidy_requested"] =
        pack(_fiscal_cumulative_requests);
    out["cumulative_subsidy_paid"] = pack(_fiscal_cumulative_paid);
    // Non-tax treasury outflows for the same batch, in NonTaxOutflow order:
    // research procurement, expedition cargo, construction materials, canal
    // materials. All pay treasury cash to local merchants without being a tax
    // kind, so the UI sums them into 支出 and the 国库收支 net stays equal to the
    // treasury the player actually owns.
    PackedStringArray non_tax_kinds;
    for (const char *kind : {"research_purchase", "expedition_procurement",
                             "construction", "canal", "era_procurement"})
        non_tax_kinds.push_back(kind);
    PackedInt64Array non_tax_outflow;
    non_tax_outflow.resize(NativeEconomyRuntime::NON_TAX_KIND_COUNT);
    for (int32_t kind = 0; kind < NativeEconomyRuntime::NON_TAX_KIND_COUNT;
         ++kind) {
        const size_t index = static_cast<size_t>(country) *
            NativeEconomyRuntime::NON_TAX_KIND_COUNT + static_cast<size_t>(kind);
        non_tax_outflow[kind] = index < _fiscal_last_non_tax_outflow.size()
            ? _fiscal_last_non_tax_outflow[index] : 0;
    }
    out["non_tax_outflow_kinds"] = non_tax_kinds;
    out["non_tax_outflow"] = non_tax_outflow;
    const size_t import_summary = static_cast<size_t>(country) *
        CountryApi::TAX_KIND_COUNT + CountryApi::TAX_IMPORT;
    const size_t export_summary = static_cast<size_t>(country) *
        CountryApi::TAX_KIND_COUNT + CountryApi::TAX_EXPORT;
    const int64_t tariff_events =
        import_summary < _fiscal_last_events.size()
            ? _fiscal_last_events[import_summary] : 0;
    const int64_t export_events =
        export_summary < _fiscal_last_events.size()
            ? _fiscal_last_events[export_summary] : 0;
    PackedInt64Array tariff_event_counts;
    tariff_event_counts.resize(CountryApi::TAX_KIND_COUNT);
    tariff_event_counts[CountryApi::TAX_IMPORT] = tariff_events;
    tariff_event_counts[CountryApi::TAX_EXPORT] = export_events;
    out["tariff_event_counts"] = tariff_event_counts;
    out["tariff_events"] = tariff_events + export_events;
    out["tariffs_active"] = tariff_events > 0 || export_events > 0;
    return out;
}

Dictionary NativeEconomyRuntime::country_trade_snapshot(
        int64_t country_handle, const String &view, int32_t offset,
        int32_t limit) const {
    Dictionary out;
    if (_country_runtime == nullptr ||
        !country_reads().valid_handle(country_handle)) {
        out["ok"] = false;
        out["reason"] = "country_handle_invalid";
        return out;
    }
    const auto found = std::find(_epoch_country_handles.begin(),
        _epoch_country_handles.end(), static_cast<uint64_t>(country_handle));
    if (!_configured || found == _epoch_country_handles.end()) {
        out["ok"] = false;
        out["reason"] = !_configured ? "economy_not_configured" :
            "country_handle_invalid";
        return out;
    }
    const int32_t country = static_cast<int32_t>(
        found - _epoch_country_handles.begin());
    const int32_t page_limit = std::clamp(limit, 1, 64);
    const int32_t page_offset = std::max(0, offset);
    out["ok"] = true;
    out["country_handle"] = country_handle;
    out["view"] = view;
    out["revision"] = static_cast<int64_t>(_country_trade_revision.get());
    if (view == "summary") {
        const auto fiscal_value = [&](int32_t kind, const std::vector<int64_t> &values) {
            const size_t index = static_cast<size_t>(country) *
                CountryApi::TAX_KIND_COUNT + kind;
            return index < values.size() ? values[index] : int64_t{0};
        };
        const int64_t imports = fiscal_value(CountryApi::TAX_IMPORT,
            _fiscal_last_bases);
        const int64_t exports = fiscal_value(CountryApi::TAX_EXPORT,
            _fiscal_last_bases);
        const int64_t tariff_income = fiscal_value(
            CountryApi::TAX_IMPORT, _fiscal_last_collected) +
            fiscal_value(CountryApi::TAX_EXPORT, _fiscal_last_collected) -
            fiscal_value(CountryApi::TAX_IMPORT, _fiscal_last_paid) -
            fiscal_value(CountryApi::TAX_EXPORT, _fiscal_last_paid);
        out["previous_import_base"] = imports;
        out["previous_export_base"] = exports;
        out["previous_net_export_base"] = exports - imports;
        out["previous_tariff_net_income"] = tariff_income;
        out["cumulative_import_base"] = fiscal_value(
            CountryApi::TAX_IMPORT, _fiscal_cumulative_bases);
        out["cumulative_export_base"] = fiscal_value(
            CountryApi::TAX_EXPORT, _fiscal_cumulative_bases);
        out["cumulative_tariff_net_income"] =
            fiscal_value(CountryApi::TAX_IMPORT,
                _fiscal_cumulative_collected) +
            fiscal_value(CountryApi::TAX_EXPORT,
                _fiscal_cumulative_collected) -
            fiscal_value(CountryApi::TAX_IMPORT,
                _fiscal_cumulative_paid) -
            fiscal_value(CountryApi::TAX_EXPORT,
                _fiscal_cumulative_paid);
        return out;
    }
    if (view == "goods") {
        std::vector<int32_t> fallback_rows;
        const std::vector<int32_t> *rows = nullptr;
        if (country < static_cast<int32_t>(_country_good_display_rows.size()) &&
            country < static_cast<int32_t>(_country_good_display_dirty.size()) &&
            _country_good_display_dirty[static_cast<size_t>(country)] == 0) {
            rows = &_country_good_display_rows[static_cast<size_t>(country)];
        } else {
            for (int32_t i = 0; i < static_cast<int32_t>(
                    _country_good_trade.countries.size()); ++i)
                if (_country_good_trade.countries[i] == country)
                    fallback_rows.push_back(i);
            std::sort(fallback_rows.begin(), fallback_rows.end(),
                [&](int32_t a, int32_t b) {
                    if (_country_good_trade.goods[a] !=
                            _country_good_trade.goods[b])
                        return _country_good_trade.goods[a] <
                            _country_good_trade.goods[b];
                    return a < b;
                });
            rows = &fallback_rows;
        }
        const int32_t total = static_cast<int32_t>(rows->size());
        const int32_t begin = std::min(page_offset, total);
        const int32_t end = std::min(total, begin + page_limit);
        PackedInt32Array goods;
        PackedInt64Array imports, exports, import_base, export_base,
            import_tariff, export_tariff, cumulative_imports,
            cumulative_exports, cumulative_import_base, cumulative_export_base,
            cumulative_import_tariff, cumulative_export_tariff;
        for (int32_t p = begin; p < end; ++p) {
            const int32_t i = (*rows)[static_cast<size_t>(p)];
            goods.push_back(_country_good_trade.goods[i]);
            const bool current_batch = i < static_cast<int32_t>(
                _country_good_trade.batch_epoch.size()) &&
                _country_good_trade.batch_epoch[i] == _epoch_id.get();
            imports.push_back(current_batch ?
                _country_good_trade.batch_import_quantity[i] : 0);
            exports.push_back(current_batch ?
                _country_good_trade.batch_export_quantity[i] : 0);
            import_base.push_back(current_batch ?
                _country_good_trade.batch_import_base[i] : 0);
            export_base.push_back(current_batch ?
                _country_good_trade.batch_export_base[i] : 0);
            import_tariff.push_back(current_batch ?
                _country_good_trade.batch_import_tariff[i] : 0);
            export_tariff.push_back(current_batch ?
                _country_good_trade.batch_export_tariff[i] : 0);
            cumulative_imports.push_back(_country_good_trade.import_quantity[i]);
            cumulative_exports.push_back(_country_good_trade.export_quantity[i]);
            cumulative_import_base.push_back(_country_good_trade.import_base[i]);
            cumulative_export_base.push_back(_country_good_trade.export_base[i]);
            cumulative_import_tariff.push_back(_country_good_trade.import_tariff[i]);
            cumulative_export_tariff.push_back(_country_good_trade.export_tariff[i]);
        }
        out["total"] = total;
        out["offset"] = begin;
        out["limit"] = page_limit;
        out["has_more"] = end < total;
        out["goods"] = goods;
        out["import_quantity"] = imports;
        out["export_quantity"] = exports;
        out["import_base"] = import_base;
        out["export_base"] = export_base;
        out["import_tariff"] = import_tariff;
        out["export_tariff"] = export_tariff;
        out["cumulative_import_quantity"] = cumulative_imports;
        out["cumulative_export_quantity"] = cumulative_exports;
        out["cumulative_import_base"] = cumulative_import_base;
        out["cumulative_export_base"] = cumulative_export_base;
        out["cumulative_import_tariff"] = cumulative_import_tariff;
        out["cumulative_export_tariff"] = cumulative_export_tariff;
        return out;
    }
    if (view == "partners") {
        std::vector<int32_t> fallback_rows;
        const std::vector<int32_t> *rows = nullptr;
        if (country < static_cast<int32_t>(
                _country_partner_display_rows.size()) &&
            country < static_cast<int32_t>(
                _country_partner_display_dirty.size()) &&
            _country_partner_display_dirty[static_cast<size_t>(country)] == 0) {
            rows = &_country_partner_display_rows[static_cast<size_t>(country)];
        } else {
            for (int32_t i = 0; i < static_cast<int32_t>(
                    _country_partner_trade.countries.size()); ++i)
                if (_country_partner_trade.countries[i] == country)
                    fallback_rows.push_back(i);
            std::sort(fallback_rows.begin(), fallback_rows.end(),
                [&](int32_t a, int32_t b) {
                    if (_country_partner_trade.partners[a] !=
                            _country_partner_trade.partners[b])
                        return _country_partner_trade.partners[a] <
                            _country_partner_trade.partners[b];
                    return a < b;
                });
            rows = &fallback_rows;
        }
        const int32_t total = static_cast<int32_t>(rows->size());
        const int32_t begin = std::min(page_offset, total);
        const int32_t end = std::min(total, begin + page_limit);
        PackedInt32Array partners;
        PackedInt64Array partner_handles;
        PackedInt64Array imports, exports, import_base, export_base, orders,
            cumulative_imports, cumulative_exports, cumulative_import_base,
            cumulative_export_base, cumulative_orders;
        for (int32_t p = begin; p < end; ++p) {
            const int32_t i = (*rows)[static_cast<size_t>(p)];
            partners.push_back(_country_partner_trade.partners[i]);
            const int32_t partner_slot = _country_partner_trade.partners[i];
            partner_handles.push_back(
                partner_slot >= 0 && partner_slot < static_cast<int32_t>(
                    _epoch_country_handles.size())
                    ? static_cast<int64_t>(_epoch_country_handles[partner_slot]) : 0);
            const bool current_batch = i < static_cast<int32_t>(
                _country_partner_trade.batch_epoch.size()) &&
                _country_partner_trade.batch_epoch[i] == _epoch_id.get();
            imports.push_back(current_batch ?
                _country_partner_trade.batch_import_quantity[i] : 0);
            exports.push_back(current_batch ?
                _country_partner_trade.batch_export_quantity[i] : 0);
            import_base.push_back(current_batch ?
                _country_partner_trade.batch_import_base[i] : 0);
            export_base.push_back(current_batch ?
                _country_partner_trade.batch_export_base[i] : 0);
            orders.push_back(current_batch ?
                _country_partner_trade.batch_order_count[i] : 0);
            cumulative_imports.push_back(_country_partner_trade.import_quantity[i]);
            cumulative_exports.push_back(_country_partner_trade.export_quantity[i]);
            cumulative_import_base.push_back(_country_partner_trade.import_base[i]);
            cumulative_export_base.push_back(_country_partner_trade.export_base[i]);
            cumulative_orders.push_back(_country_partner_trade.order_count[i]);
        }
        out["total"] = total;
        out["offset"] = begin;
        out["limit"] = page_limit;
        out["has_more"] = end < total;
        out["partners"] = partners;
        out["partner_handles"] = partner_handles;
        out["import_quantity"] = imports;
        out["export_quantity"] = exports;
        out["import_base"] = import_base;
        out["export_base"] = export_base;
        out["order_count"] = orders;
        out["cumulative_import_quantity"] = cumulative_imports;
        out["cumulative_export_quantity"] = cumulative_exports;
        out["cumulative_import_base"] = cumulative_import_base;
        out["cumulative_export_base"] = cumulative_export_base;
        out["cumulative_order_count"] = cumulative_orders;
        return out;
    }
    if (view == "partner_goods") {
        const int32_t partner_slot = offset;
        const int32_t good_count = market_store().good_count.get();
        if (partner_slot < 0 || partner_slot == country || good_count <= 0) {
            out["goods"] = PackedInt32Array();
            out["good_stable_ids"] = PackedStringArray();
            out["goods_scale"] = GOODS_SCALE;
            return out;
        }
        std::vector<int64_t> exp_qty(static_cast<size_t>(good_count), 0);
        std::vector<int64_t> imp_qty(static_cast<size_t>(good_count), 0);
        std::vector<int64_t> exp_val(static_cast<size_t>(good_count), 0);
        std::vector<int64_t> imp_val(static_cast<size_t>(good_count), 0);
        std::vector<int64_t> exp_tax(static_cast<size_t>(good_count), 0);
        std::vector<int64_t> imp_tax(static_cast<size_t>(good_count), 0);
        std::vector<int32_t> exp_ord(static_cast<size_t>(good_count), 0);
        std::vector<int32_t> imp_ord(static_cast<size_t>(good_count), 0);
        int64_t sat = 0;
        // Dispatch already includes orders still in transit. Count each line once.
        for (int32_t g = 0; g < good_count; ++g) {
            const auto it = _partner_good_display_ledger.find({country, partner_slot, g});
            if (it == _partner_good_display_ledger.end()) continue;
            const size_t gi = static_cast<size_t>(g);
            exp_qty[gi] = saturating_add(exp_qty[gi], it->second.export_quantity, sat);
            imp_qty[gi] = saturating_add(imp_qty[gi], it->second.import_quantity, sat);
            exp_val[gi] = saturating_add(exp_val[gi], it->second.export_base, sat);
            imp_val[gi] = saturating_add(imp_val[gi], it->second.import_base, sat);
            exp_tax[gi] = saturating_add(exp_tax[gi], it->second.export_tariff, sat);
            imp_tax[gi] = saturating_add(imp_tax[gi], it->second.import_tariff, sat);
            exp_ord[gi] += it->second.export_orders;
            imp_ord[gi] += it->second.import_orders;
        }
        PackedInt32Array goods, export_orders, import_orders;
        PackedStringArray stable_ids;
        PackedInt64Array export_quantity, import_quantity, export_base, import_base,
            export_tariff, import_tariff;
        for (int32_t g = 0; g < good_count; ++g) {
            const size_t gi = static_cast<size_t>(g);
            if (exp_ord[gi] <= 0 && imp_ord[gi] <= 0) continue;
            goods.push_back(g);
            stable_ids.push_back(g < static_cast<int32_t>(_good_ids.size())
                ? from_utf8(_good_ids[gi]) : String());
            export_quantity.push_back(exp_qty[gi]);
            import_quantity.push_back(imp_qty[gi]);
            export_base.push_back(exp_val[gi]);
            import_base.push_back(imp_val[gi]);
            export_tariff.push_back(exp_tax[gi]);
            import_tariff.push_back(imp_tax[gi]);
            export_orders.push_back(exp_ord[gi]);
            import_orders.push_back(imp_ord[gi]);
        }
        out["partner_slot"] = partner_slot;
        out["goods_scale"] = GOODS_SCALE;
        out["goods"] = goods;
        out["good_stable_ids"] = stable_ids;
        out["export_quantity"] = export_quantity;
        out["import_quantity"] = import_quantity;
        out["export_base"] = export_base;
        out["import_base"] = import_base;
        out["export_tariff"] = export_tariff;
        out["import_tariff"] = import_tariff;
        out["export_orders"] = export_orders;
        out["import_orders"] = import_orders;
        PackedInt64Array recent_days, recent_qty, recent_val, recent_tax;
        PackedInt32Array recent_dirs, recent_goods;
        PackedStringArray recent_stable_ids;
        const auto history = _partner_recent_trades.find(std::minmax(country, partner_slot));
        if (history == _partner_recent_trades.end()) return out;
        const auto &recent = history->second;
        for (auto it = recent.rbegin(); it != recent.rend(); ++it) {
            const bool is_exp = (it->source_country == country && it->destination_country == partner_slot);
            const bool is_imp = (it->source_country == partner_slot && it->destination_country == country);
            if (!is_exp && !is_imp) continue;
            recent_days.push_back(it->day);
            recent_dirs.push_back(is_exp ? 1 : -1);
            recent_goods.push_back(it->good);
            recent_stable_ids.push_back(it->good >= 0 && it->good < static_cast<int32_t>(_good_ids.size())
                ? from_utf8(_good_ids[static_cast<size_t>(it->good)]) : String());
            recent_qty.push_back(it->quantity);
            recent_val.push_back(it->base_value);
            recent_tax.push_back(is_exp ? it->export_transfer : it->import_transfer);
        }
        out["recent_days"] = recent_days;
        out["recent_directions"] = recent_dirs;
        out["recent_goods"] = recent_goods;
        out["recent_good_stable_ids"] = recent_stable_ids;
        out["recent_quantity"] = recent_qty;
        out["recent_base"] = recent_val;
        out["recent_tariff"] = recent_tax;
        return out;
    }
    out["ok"] = false;
    out["reason"] = "country_trade_view_invalid";
    return out;
}


#include "economy_runtime_queries_market_building_section_building.inc"

Dictionary NativeEconomyRuntime::building_visual_snapshot(
        const PackedInt32Array &requested_cells) const {
    Dictionary out;
    out["ok"] = false;
    out["building_generation"] = static_cast<int64_t>(_building_visual_generation);
    if (!_bootstrapped) {
        out["reason"] = "economy_not_bootstrapped";
        return out;
    }
    std::vector<int32_t> cells;
    cells.reserve(static_cast<size_t>(requested_cells.size()));
    for (int64_t i = 0; i < requested_cells.size(); ++i) {
        const int32_t cell = requested_cells[i];
        if (cell < 0 || cell >= _cell_count.get()) {
            out["reason"] = "cell_out_of_range";
            out["invalid_cell"] = cell;
            return out;
        }
        cells.push_back(cell);
    }
    std::sort(cells.begin(), cells.end());
    cells.erase(std::unique(cells.begin(), cells.end()), cells.end());
    PackedInt32Array cell_indices;
    PackedInt32Array type_offsets;
    PackedInt32Array type_indices;
    PackedInt64Array counts;
    type_offsets.push_back(0);
    for (const int32_t cell : cells) {
        cell_indices.push_back(cell);
        const int32_t begin = _building_visual_cell_offsets.empty()
            ? 0 : _building_visual_cell_offsets[static_cast<size_t>(cell)];
        const int32_t end = _building_visual_cell_offsets.empty()
            ? 0 : _building_visual_cell_offsets[static_cast<size_t>(cell + 1)];
        for (int32_t row = begin; row < end; ++row) {
            type_indices.push_back(_building_visual_type_indices[static_cast<size_t>(row)]);
            counts.push_back(_building_visual_counts[static_cast<size_t>(row)]);
        }
        type_offsets.push_back(type_indices.size());
    }
    out["ok"] = true;
    out["cell_indices"] = cell_indices;
    out["type_offsets"] = type_offsets;
    out["type_indices"] = type_indices;
    out["counts"] = counts;
    append_building_visual_social_rows(cells, out);
    PackedInt32Array anchors;
    for (const int32_t cell : cells) anchors.push_back(visual_market_anchor(cell));
    out["market_anchor_cells"] = anchors;
    return out;
}

Dictionary NativeEconomyRuntime::consume_building_visual_dirty_cells() {
    Dictionary out;
    std::vector<int32_t> merged;
    {
        std::lock_guard<std::mutex> lock(_building_visual_outbox_mutex);
        merged.swap(_building_visual_outbox);
    }
    merged.insert(merged.end(), _building_visual_dirty_cells.begin(),
                  _building_visual_dirty_cells.end());
    std::sort(merged.begin(), merged.end());
    merged.erase(std::unique(merged.begin(), merged.end()), merged.end());
    _building_visual_dirty_cells.clear();
    PackedInt32Array cells;
    cells.resize(static_cast<int64_t>(merged.size()));
    for (int64_t i = 0; i < cells.size(); ++i)
        cells.set(i, merged[static_cast<size_t>(i)]);
    out["ok"] = _bootstrapped;
    out["building_generation"] = static_cast<int64_t>(_building_visual_generation);
    out["dirty_cells"] = cells;
    if (!_bootstrapped) out["reason"] = "economy_not_bootstrapped";
    return out;
}

Dictionary NativeEconomyRuntime::treasury_construction_quotes(
        int64_t country_handle, int32_t cell_idx,
        const PackedInt32Array &requested_type_ids, int64_t count) const {
    Dictionary out;
    out["ok"] = false;
    out["cell_idx"] = cell_idx;
    out["country_handle"] = country_handle;
    out["snapshot_day"] = _current_day.get();
    out["nonbinding"] = true;
    if (!_bootstrapped || _fatal || _country_runtime == nullptr) {
        out["reason"] = !_bootstrapped ? "economy_not_bootstrapped" :
            (_fatal ? "economy_fatal" : "country_runtime_required");
        return out;
    }
    if (cell_idx < 0 || cell_idx >= _cell_count.get() ||
        !country_reads().valid_handle(country_handle)) {
        out["reason"] = "construction_target_invalid";
        return out;
    }

    PackedInt32Array type_ids;
    PackedByteArray eligible;
    PackedStringArray reason_codes;
    PackedInt64Array cash_required;
    PackedInt64Array treasury_goods_total;
    PackedInt64Array market_goods_total;
    PackedInt32Array material_offsets;
    PackedInt32Array material_good_ids;
    PackedInt64Array material_required;
    PackedInt64Array material_treasury;
    PackedInt64Array material_market;
    PackedInt32Array material_prices;
    material_offsets.push_back(0);

    if (!valid_construction_count(count)) {
        out["reason"] = "construction_target_invalid";
        return out;
    }
    // Project admitted orders in settlement order. Only these scratch balances change.
    std::vector<Command> orders;
    auto collect = [&](const auto &commands) {
        for (const Command &cmd : commands) {
            if (cmd.opcode == COMMAND_TREASURY_SPONSORED_BUILD &&
                cmd.target_handle == static_cast<uint64_t>(country_handle) &&
                cmd.i32_0 >= 0 && cmd.i32_0 < _cell_count.get() &&
                cmd.i32_1 >= 0 && cmd.i32_1 < static_cast<int32_t>(_building_types.size()) &&
                valid_construction_count(cmd.i64_0)) orders.push_back(cmd);
        }
    };
    collect(_pending_commands);
    {
        std::lock_guard<std::mutex> lock(_worker_command_inbox->mutex);
        collect(_worker_command_inbox->commands);
    }
    std::stable_sort(orders.begin(), orders.end(), [](const Command &a, const Command &b) {
        return std::tie(a.effective_day, a.sequence, a.i32_0, a.i32_1, a.i64_0, a.i64_1) <
               std::tie(b.effective_day, b.sequence, b.i32_0, b.i32_1, b.i64_0, b.i64_1);
    });
    const int64_t cash = country_reads().cash_for_handle(country_handle);
    int64_t available_cash = cash;
    int64_t sat = 0;
    std::vector<int64_t> treasury(_good_ids.size());
    for (size_t good = 0; good < treasury.size(); ++good)
        treasury[good] = std::max<int64_t>(0, country_reads().good_for_handle(
            country_handle, static_cast<int32_t>(good)));
    std::map<int32_t, std::vector<int64_t>> reserved_market;
    std::vector<int64_t> ordered(_building_types.size(), 0);
    // Keep the three displayed counts in the same published frame as the quote.
    std::vector<int64_t> existing(_building_types.size(), 0), pending(_building_types.size(), 0);
    if (_building_cell_offsets.size() == static_cast<size_t>(_cell_count.get() + 1)) {
        for (int32_t i = _building_cell_offsets[cell_idx]; i < _building_cell_offsets[cell_idx + 1]; ++i) {
            const auto group = building_view(static_cast<size_t>(i));
            if (group.count > 0)
                existing[group.type_id] = saturating_add(existing[group.type_id], group.count, sat);
        }
    }
    for (const auto lot : pending_construction()) {
        if (lot.cell == cell_idx)
            pending[lot.type_id] = saturating_add(pending[lot.type_id], lot.count, sat);
    }
    PackedInt64Array existing_counts, pending_counts, ordered_counts, order_sequences, material_available;
    int32_t military_orders = 0;
    const int32_t slot = country_reads().country_slot_for_cell(cell_idx);
    const int32_t factor = slot >= 0 && slot < static_cast<int32_t>(
            _epoch_country_construction_cost_factor_q16.size())
        ? _epoch_country_construction_cost_factor_q16[slot] : Q16_ONE;
    auto price = [&](int32_t cell, int32_t id, int64_t units, bool reserve) {
        const int32_t market = market_store().cell_to_market[cell];
        const bool valid = id >= 0 && id < static_cast<int32_t>(_building_types.size());
        const BuildingType *type = valid ? &_building_types[id] : nullptr;
        const bool state = valid && type->kind == 3;
        const bool allowed = state || country_controls_civil_buildings(cell);
        const bool single = state && (type->state_role == STATE_ROLE_FORTIFICATION ||
                                     type->state_role == STATE_ROLE_WAR_COLLEGE);
        const bool market_valid = market >= 0 && market < market_store().market_count.get();
        const char *reason = nullptr;
        if (!valid) reason = "construction_target_invalid";
        else if (country_reads().country_handle_for_cell(cell) != country_handle) reason = "construction_cell_not_owned";
        else if (!allowed) reason = "political_regime_lacks_treasury_construction";
        else if (single && units != 1) reason = "construction_single_only";
        else if (!building_available(cell, id, false)) reason = "construction_technology_locked";
        else if (!building_constructible(cell, id, false)) reason = "construction_obsolete";
        else if (!evaluate_building_conditions(id, cell)) reason = "construction_conditions_failed";
        else if (!family_free_building_resources_legal(cell, id, units)) reason = "construction_resource_unavailable";
        else if (!market_valid) reason = "construction_market_unavailable";
        if (reserve && reason) return;
        ConstructionMaterialPlan plan;
        int64_t total_cash = 0, from_country = 0, from_market = 0;
        if (valid && allowed && market_valid) {
            auto &used = reserved_market[market];
            if (used.empty()) used.resize(_good_ids.size(), 0);
            std::vector<int64_t> stock(treasury.size());
            for (int32_t good = 0; good < static_cast<int32_t>(stock.size()); ++good) {
                const auto lane = market_store().index(market, good);
                stock[good] = saturating_add(treasury[good],
                    std::max<int64_t>(0, market_store().stock[lane] - used[good]), sat);
            }
            if (!plan_construction_materials(cell, id, units, factor, plan, &treasury, &stock)) {
                if (reserve) return;
                if (!reason) reason = "construction_materials_insufficient";
                // A blocked card still shows the preferred recipe for the full batch.
                plan = ConstructionMaterialPlan{};
                for (int32_t edge = 0; edge < type->construction_count; ++edge) {
                    const auto &item = _building_construction_goods[type->construction_begin + edge];
                    const int64_t per_unit = std::max<int64_t>(1, mul_div_sat(
                        item.quantity, factor, Q16_ONE, sat));
                    const int64_t quantity = saturating_mul(units, per_unit, sat);
                    auto it = std::find(plan.good_ids.begin(), plan.good_ids.end(), item.good_id);
                    if (it == plan.good_ids.end()) {
                        plan.good_ids.push_back(item.good_id);
                        plan.quantities.push_back(quantity);
                    } else {
                        auto &required = plan.quantities[it - plan.good_ids.begin()];
                        required = saturating_add(required, quantity, sat);
                    }
                }
            }
            GoodsBill bill;
            for (size_t i = 0; i < plan.good_ids.size(); ++i) {
                const int32_t good = plan.good_ids[i];
                const auto lane = market_store().index(market, good);
                const int64_t available = std::max<int64_t>(0, market_store().stock[lane] - used[good]);
                const int64_t supplied = std::min(plan.quantities[i], treasury[good]);
                const int64_t purchase = plan.quantities[i] - supplied;
                const int32_t unit_price = market_store().price[lane];
                from_country = saturating_add(from_country, supplied, sat);
                from_market = saturating_add(from_market, purchase, sat);
                total_cash = saturating_add(total_cash, bill.add(purchase, unit_price, sat), sat);
                if (!reason && purchase > available) reason = "construction_materials_insufficient";
                if (!reserve) {
                    material_good_ids.push_back(good);
                    material_required.push_back(plan.quantities[i]);
                    material_treasury.push_back(supplied);
                    material_market.push_back(purchase);
                    material_available.push_back(available);
                    material_prices.push_back(unit_price);
                }
            }
            if (!reason && total_cash > 0 && (_merchant_offsets.size() != static_cast<size_t>(_cell_count.get() + 1) ||
                    _merchant_offsets[cell] >= _merchant_offsets[cell + 1])) reason = "construction_market_unavailable";
            if (!reason && total_cash > available_cash) reason = "construction_treasury_cash_insufficient";
            if (reserve && !reason) {
                available_cash -= total_cash;
                for (size_t i = 0; i < plan.good_ids.size(); ++i) {
                    const int32_t good = plan.good_ids[i];
                    const int64_t supplied = std::min(plan.quantities[i], treasury[good]);
                    treasury[good] -= supplied;
                    used[good] += plan.quantities[i] - supplied;
                }
            }
        }
        if (reserve) return;
        type_ids.push_back(id);
        existing_counts.push_back(valid ? existing[id] : 0);
        pending_counts.push_back(valid ? pending[id] : 0);
        ordered_counts.push_back(valid ? ordered[id] : 0);
        eligible.push_back(reason ? 0 : 1);
        reason_codes.push_back(String(reason ? reason : "ok"));
        cash_required.push_back(total_cash);
        treasury_goods_total.push_back(from_country);
        market_goods_total.push_back(from_market);
        material_offsets.push_back(material_good_ids.size());
    };
    for (const Command &cmd : orders) {
        order_sequences.push_back(cmd.sequence);
        if (cmd.i32_0 == cell_idx) {
            ordered[cmd.i32_1] = saturating_add(ordered[cmd.i32_1], cmd.i64_0, sat);
            if (cmd.military_construction()) ++military_orders;
        }
        price(cmd.i32_0, cmd.i32_1, cmd.i64_0, true);
    }
    for (int64_t i = 0; i < requested_type_ids.size(); ++i)
        price(cell_idx, requested_type_ids[i], count, false);
    out["order_sequences"] = order_sequences;
    out["existing_counts"] = existing_counts;
    out["pending_counts"] = pending_counts;
    out["ordered_counts"] = ordered_counts;
    out["military_orders"] = military_orders;
    out["reserved_cash"] = cash - available_cash;
    out["material_available"] = material_available;
    out["ok"] = true;
    out["type_ids"] = type_ids;
    out["eligible"] = eligible;
    out["reason_codes"] = reason_codes;
    out["cash_required"] = cash_required;
    out["treasury_goods_used"] = treasury_goods_total;
    out["market_goods_used"] = market_goods_total;
    out["material_offsets"] = material_offsets;
    out["material_good_ids"] = material_good_ids;
    out["material_required"] = material_required;
    out["material_treasury"] = material_treasury;
    out["material_market"] = material_market;
    out["material_prices"] = material_prices;
    return out;
}

Dictionary NativeEconomyRuntime::construction_command_receipts(
        int64_t after_receipt_id, int32_t limit, int64_t settled_day) const {
    Dictionary out;
    limit = std::clamp(limit, 1, 256);
    Array receipts;
    int64_t last_receipt_id = after_receipt_id;
    for (const ConstructionCommandReceipt &receipt :
         _committed_construction_receipts) {
        if (receipt.receipt_id <= after_receipt_id) continue;
        if (settled_day >= 0 && receipt.settled_day != settled_day) continue;
        Dictionary row;
        row["receipt_id"] = receipt.receipt_id;
        row["sequence"] = receipt.sequence;
        row["admitted"] = receipt.ok;
        if (receipt.ok) row["effective_day"] = receipt.effective_day;
        if (receipt.military_order) {
            row["command"] = receipt.demolishing
                ? "military.state.demolish" : "military.state.build";
            if (!receipt.ok) row["step"] = receipt.step;
        } else if (receipt.demolishing) {
            row["command"] = "construction.demolish";
        }
        row["settled_day"] = receipt.settled_day;
        row["country_handle"] = static_cast<int64_t>(receipt.country_handle);
        row["cell_idx"] = receipt.cell;
        row["type_id"] = receipt.type_id;
        row["ok"] = receipt.ok;
        row["code"] = String(receipt.code.c_str());
        row["cash_paid"] = receipt.cash_paid;
        row["treasury_goods_used"] = receipt.treasury_goods_used;
        row["market_goods_used"] = receipt.market_goods_used;
        receipts.push_back(row);
        last_receipt_id = receipt.receipt_id;
        if (settled_day < 0 && receipts.size() >= limit) break;
    }
    out["ok"] = true;
    out["receipts"] = receipts;
    out["count"] = receipts.size();
    out["last_receipt_id"] = last_receipt_id;
    return out;
}

#include "economy_runtime_queries_market_building_section_lineage.inc"

#include "economy_runtime_queries_market_building_section_notable_people.inc"



} // namespace pk
