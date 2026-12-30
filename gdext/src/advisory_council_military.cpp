#include "advisory_council.h"

namespace pk {
using namespace godot;
void AdvisoryCouncil::audit_forces(const Dictionary &forces) {
    const Array wars = forces.get("wars", Array());
    const Dictionary payments = forces.get("payments", Dictionary());
    const Dictionary replies = forces.get("envoy_answers", Dictionary());
    const Dictionary transfers = forces.get("envoy_payments", Dictionary());
    const Dictionary intents = forces.get("envoy_intents", Dictionary());
    const Dictionary assignments = forces.get("assigned", Dictionary());
    const Dictionary courses = forces.get("courses", Dictionary());
    const Dictionary completed = forces.get("completed", Dictionary());
    const Dictionary strength = forces.get("strength", Dictionary());
    for (int i = 0; i < wars.size(); ++i) {
        const Dictionary war = wars[i];
        for (const auto kind : {String("war"), String("peace")}) {
            const bool start = kind == "war";
            const bool refused = !start && !bool(war["ended"]) && bool(war.get("refused", false));
            if (!refused && !bool(war[start ? "began" : "ended"])) continue;
            const int64_t target = war[start ? "other" : "id"];
            Dictionary found;
            for (int j = records.size() - 1; j >= 0; --j) {
                Dictionary row = records[j];
                if (row["kind"] == kind && int64_t(row["subject"]) == target && bool(row["open"]) &&
                        int64_t(row.get("due", 0)) <= day) {
                    found = row;
                    break;
                }
            }
            if (refused) {
                if (!found.is_empty()) change(found, "refused");
                continue;
            }
            const String status = start ? "declared" : "ended";
            if (found.is_empty()) found = create(kind, status, 0, -1, target, true);
            else change(found, status);
            found["major"] = true;
            found["war_id"] = war["id"];
        }
    }
    for (int i = records.size() - 1; i >= 0; --i) {
        Dictionary row = records[i];
        if (!bool(row["open"]) || !row.has("action") || day < int64_t(row.get("due", 0))) continue;
        const String action = row["action"], kind = row["kind"];
        const String status = row["status"];
        auto update = [&](const String &next, bool open = false) {
            if (next != status || !open) change(row, next, open);
        };
        if (kind == "diplomacy" && action == "military.diplomacy.reply") {
            if (!row.has("payment_id")) {
                if (!replies.has(row["subject"])) {
                    if (day > int64_t(row["due"]) && bool(forces.get("settled", false))) update("unconfirmed");
                    continue;
                }
                const int64_t payment = replies[row["subject"]];
                if (payment < 0) { row["reason"] = "proposal_withdrawn"; update("rejected"); continue; }
                if (payment == 0) { update("effective"); continue; }
                if (!intents.has(payment)) { update("unconfirmed"); continue; }
                const Dictionary intent = intents[payment];
                row["payment_id"] = payment;
                row["payment"] = intent["amount"];
                row["outgoing"] = intent["outgoing"];
                update("payable", true);
            } else if (transfers.has(row["payment_id"])) {
                if (bool(transfers[row["payment_id"]])) update(bool(row["outgoing"]) ? "paid" : "received");
                else { row["reason"] = "diplomacy_payment_failed"; update("rejected"); }
            }
            continue;
        }
        if (kind == "peace" || kind == "war" || kind == "trade" || kind == "diplomacy") {
            if ((kind == "trade" || kind == "diplomacy") && payments.has(row["sequence"])) {
                const Dictionary intent = payments[row["sequence"]];
                row["payment"] = intent["amount"];
                row["outgoing"] = intent["outgoing"];
                if (status != "payable") change(row, "payable", true);
                continue;
            }
            // War declarations and player peace terms resolve on the military
            // step. Silence is never proof of a declaration or signed treaty.
            if ((kind == "peace" || kind == "war") && bool(forces.get("settled", false))) {
                if (action.ends_with("peace.respond") && int64_t(row.get("choice", -1)) == 0) update("declined");
                else update("unconfirmed");
            } else if (status == "submitted") change(row, kind == "peace" ? "proposed" : "pending", true);
            continue;
        }
        if (kind != "military") continue;
        if (!bool(forces.get("settled", true)) && status == "submitted") continue;
        if (assignments.has(row["sequence"])) row["subject"] = assignments[row["sequence"]];
        if (action.ends_with(".train")) {
            if (completed.has(row["subject"])) {
                row["trained"] = completed[row["subject"]];
                update(int64_t(row["trained"]) < int64_t(row.get("requested", 0)) ? "trained_part" : "trained");
            } else if (courses.has(row["subject"])) {
                const Dictionary course = courses[row["subject"]];
                for (const char *key : {"in_course", "days_done", "days_total"}) row[key] = course[key];
                update(bool(course["equipped"]) ? "training" : "equipping", true);
            } else update("course_lost");
            continue;
        }
        if (!strength.is_empty() && (action.contains(".force.set_") || action.ends_with("set_mobilization"))) {
            for (const char *key : {"soldiers", "training", "target_heads", "enlisting"}) row[key] = strength[key];
            if (action.ends_with("auto_discharge") || !row.has("choice") ||
                    (action.ends_with("set_target") && !row.has("policy_value"))) { update("issued"); continue; }
            const bool same = action.ends_with("set_mobilization") ? row["choice"] == strength["mobilization"] :
                action.ends_with("set_levy") ? row["choice"] == strength["levy"] :
                row["choice"] == strength["target_mode"] && row["policy_value"] == strength["target_value"];
            if (!same) update("replaced");
            else if (int64_t(row["soldiers"]) >= int64_t(row["target_heads"]) ||
                (action.ends_with("set_levy") && !int64_t(row["choice"]))) update("effective");
            else if (int64_t(row["enlisting"]) > 0) update("recruiting", true);
            else update("shortfall", true);
            continue;
        }
        const bool corps = action.contains("corps.");
        const Dictionary units = forces.get(corps ? "corps" : "army", Dictionary());
        const Dictionary unit = units.get(row["subject"], Dictionary());
        if (!unit.is_empty()) {
            if (unit.has("supply")) {
                if (!row.has("initial_supply")) row["initial_supply"] = unit["supply"];
                row["supply"] = unit["supply"];
            }
            for (const char *key : {"heads", "quota", "rally"}) if (unit.has(key)) row[key] = unit[key];
            if (unit.has("cell")) row["location"] = unit["cell"];
        }
        if (action.ends_with(".explore")) {
            const String phase = unit.get("exploration", "");
            const int64_t start = unit.get("exploration_day", -1);
            if (unit.is_empty()) update("unavailable");
            else if (phase.is_empty() || start < int64_t(row["due"]) || start != int64_t(row.get("exploration_day", start))) update("redirected");
            else {
                row["exploration_day"] = start;
                update(phase, phase == "exploring" || phase == "explore_paused" || phase == "scout_returning");
            }
        } else if (action.ends_with(".assign_front") || action.ends_with(".deploy_batch") || action.ends_with(".assign_war")) {
            const bool war = action.ends_with(".assign_war");
            if (unit.is_empty()) update("unavailable");
            else if (!row.has("destination") || unit.get(war ? "assigned_war" : "front", -1) != row["destination"]) update("redirected");
            else if (bool(unit.get("deployed", false))) update("deployed");
            else if (bool(unit.get("blocked", false))) update("route_blocked", true);
            else update(int64_t(unit.get("heads", 0)) > 0 ? "deploying" : "assembling", true);
        } else if (action.ends_with(".recall")) {
            if (unit.is_empty()) update("unavailable");
            else if (bool(unit.get("blocked", false))) update("route_blocked", true);
            else if (bool(unit.get("recalling", false))) update("withdrawing", true);
            else if (int64_t(unit.get("rally", -1)) >= 0 && unit.get("cell", -1) == unit["rally"]) update("arrived");
            else update("withdrawal_ended");
        } else if (action.ends_with(".hold") || action.ends_with(".area_control") || action.ends_with(".stance")) {
            if (unit.is_empty()) update("unavailable");
            else if (action.ends_with(".hold") && bool(unit.get("holding", false))) update("holding");
            else if (action.ends_with(".area_control") && bool(unit.get("patrol", false))) update("patrolling");
            else if (action.ends_with(".stance") && unit.get("stance", -1) == row.get("choice", -2)) update("effective");
            else update("issued");
        } else if (action.ends_with(".create") || action.ends_with(".apply_template") || action.ends_with(".edit")) {
            if (unit.is_empty()) update("unavailable");
            else if (corps && bool(unit.get("assembling", false))) update("assembling", true);
            else if (corps && int64_t(unit.get("heads", 0)) < int64_t(unit.get("quota", 0))) update("shortfall", true);
            else update("formed");
        } else if (action.ends_with(".move") && int64_t(row["cell"]) >= 0) {
            const int64_t destination = row["cell"];
            if (unit.is_empty()) change(row, "unavailable");
            else if (int64_t(unit.get("cell", -1)) == destination) change(row, "arrived");
            else if (int64_t(unit.get("target", -1)) == destination) {
                if (status != "moving") change(row, "moving", true);
            } else if (status == "moving") change(row, "redirected");
            else update("unconfirmed");
        } else if (status == "submitted") {
            // Non-movement orders may have no success receipt. Preserve the admission
            // as such. Do not infer recruitment or combat outcomes from silence.
            change(row, "issued");
        }
    }
}
} // namespace pk
