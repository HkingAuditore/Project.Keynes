#include "advisory_council.h"

namespace pk {
using namespace godot;

Dictionary run_council_tests() {
    Dictionary report;
    Array failures;
    auto check = [&](bool condition, const char *message) { if (!condition) failures.push_back(message); };
    auto mission = [](int64_t sequence, int64_t handle, const char *code, int64_t owner = 11) {
        Dictionary event;
        event["country_handle"] = owner;
        event["sequence"] = sequence;
        event["expedition_handle"] = handle;
        event["target_cell"] = handle + 2;
        event["code"] = code;
        return event;
    };
    auto order = [](const char *kind, int64_t sequence, bool ok = true) {
        Dictionary event;
        event["kind"] = kind;
        event["sequence"] = sequence;
        event["ok"] = ok;
        return event;
    };
    auto rows = [](const AdvisoryCouncil &c) -> Array { return c.snapshot()["records"]; };
    AdvisoryCouncil first;
    first.observe(order("expedition", 1));
    first.observe(order("expedition", 2));
    first.commit(11, 1, 10, {}, Array::make(mission(1, 31, "PREPARING"), mission(2, 32, "STARTED"),
        mission(3, 33, "CLAIMED", 12)), {});
    check(rows(first).size() == 2 && !bool(first.snapshot()["politics"]), "admission and foreign claim");
    const auto saved = first.capture();
    AdvisoryCouncil loaded;
    check(loaded.restore(saved, 11), "restore");
    AdvisoryCouncil delayed;
    auto retry = mission(0, 80, "colonization_payload_retry"); retry["kind"] = 2;
    auto denied = mission(6, 80, "colonization_settlement_already_committed"); denied["target_cell"] = -1; denied["kind"] = 7;
    delayed.commit(11, 1, 10, {}, Array::make(mission(5, 80, "PREPARING"), retry, denied, denied), {});
    check(rows(delayed).size() == 2 && Dictionary(rows(delayed)[0])["status"] == "PREPARING_RETRY" &&
        Dictionary(rows(delayed)[1])["kind"] == "cancel" && delayed.restore(delayed.capture(), 11), "delayed departure and rejected recall preserve original mission");
    delayed.commit(11, 2, 10, {}, Array::make(mission(0, 80, "STARTED"), mission(0, 80, "CLAIMED")), {});
    check(rows(delayed).size() == 2 && Dictionary(rows(delayed)[0])["status"] == "CLAIMED" && bool(delayed.snapshot()["politics"]),
        "a delayed party can still found a settlement");
    delayed.commit(11, 3, 10, {}, Array::make(mission(7, 81, "PREPARING"), mission(0, 81, "TARGET_LOST_RETURNING")), {});
    check(!bool(Dictionary(rows(delayed)[2])["open"]) && Dictionary(rows(delayed)[2])["status"] == "PREPARING_TARGET_LOST" &&
        delayed.restore(delayed.capture(), 11), "no return journey when a preparing party never departed");
    for (auto *session : {&first, &loaded}) {
        session->commit(11, 2, 10, {}, Array::make(mission(1, 31, "CLAIMED"),
            mission(2, 32, "TARGET_LOST_RETURNING")), {});
        if (rows(*session).size() == 2) {
            check(bool(session->snapshot()["politics"]) && bool(Dictionary(rows(*session)[0])["major"]), "first claim");
            check(bool(Dictionary(rows(*session)[1])["open"]), "other expedition still in progress");
        } else check(false, "independent parties");
        session->commit(11, 3, 10, {}, Array::make(mission(2, 32, "RETURNED"), mission(1, 31, "CLAIMED")), {});
        check(rows(*session).size() == 2 && !bool(Dictionary(rows(*session)[1])["open"]), "return and deduplication");
    }
    check(first.capture().recursive_equal(loaded.capture(), 0), "continuation");
    const auto before = loaded.capture();
    auto wrong = before.duplicate(true);
    wrong["version"] = 5;
    check(!loaded.restore(wrong, 11) && !loaded.restore(before, 12), "version and owner rejection");
    wrong = before.duplicate(true);
    Dictionary(Array(wrong["records"])[1])["id"] = 1;
    check(!loaded.restore(wrong, 11) && before.recursive_equal(loaded.capture(), 0), "atomic rejection");
    wrong = before.duplicate(true);
    Dictionary(Array(wrong["records"])[1])["status"] = "unknown";
    check(!loaded.restore(wrong, 11), "unknown terminal rejected");
    loaded.observe(order("research_policy", 3));
    loaded.observe(order("tax", 4));
    loaded.commit(11, 4, 10, {}, {}, {});
    check(loaded.keep(3) && !loaded.keep(999), "keep only existing records");
    loaded.commit(11, 90, 10, {}, {}, {});
    check(rows(loaded).size() == 3 && Array(loaded.snapshot()["summaries"]).size() == 1,
        "preserve major, pinned and open across eight years");
    check(loaded.restore(loaded.capture(), 11), "restore archive");
    wrong = loaded.capture();
    wrong["summaries"] = Array();
    check(!loaded.restore(wrong, 11), "lost annual totals rejected");
    const Array buckets = loaded.snapshot()["summaries"];
    loaded.commit(11, 100, 10, {}, {}, {});
    check(buckets == Array(loaded.snapshot()["summaries"]), "closed details enter annual counts only once");
    auto broken = loaded.capture();
    Dictionary(Array(broken["records"])[2])["status"] = "settled";
    check(!loaded.restore(broken, 11), "settled record cannot remain open");
    AdvisoryCouncil false_claim;
    auto bad_claim = mission(1, 42, "CLAIMED");
    bad_claim["ok"] = false;
    false_claim.commit(11, 1, 10, {}, Array::make(bad_claim), {});
    check(!bool(false_claim.snapshot()["politics"]) && String(Dictionary(rows(false_claim)[0])["status"]) == "rejected",
        "failed receipt cannot announce a claim");
    AdvisoryCouncil tax;
    tax.observe(order("tax", 1)); tax.observe(order("tax", 2, false));
    tax.commit(11, 1, 10, {}, {}, {});
    check(bool(Dictionary(rows(tax)[0])["open"]), "failed adjustment cannot replace effective policy");
    tax.observe(order("tax", 3));
    tax.commit(11, 2, 10, {}, {}, {});
    check(String(Dictionary(rows(tax)[0])["status"]) == "replaced", "superseded policy");
    AdvisoryCouncil districts;
    auto rate = order("tax", 1);
    rate["scope"] = "district/2/1/-1"; districts.observe(rate);
    rate["sequence"] = 2; rate["scope"] = "district/21/1/-1"; districts.observe(rate);
    districts.commit(11, 1, 10, {}, {}, {});
    check(bool(Dictionary(rows(districts)[0])["open"]) && bool(Dictionary(rows(districts)[1])["open"]), "distinct district scopes");
    rate["sequence"] = 3; rate["scope"] = "district/2/-1/-1"; rate["clear_scope"] = "district/2/";
    districts.observe(rate);
    check(districts.restore(districts.capture(), 11), "pending district reset");
    districts.commit(11, 2, 10, {}, {}, {});
    check(!bool(Dictionary(rows(districts)[0])["open"]) && bool(Dictionary(rows(districts)[1])["open"]) &&
        !bool(Dictionary(rows(districts)[2])["open"]), "clear only the specified district");
    auto fiscal = [](int64_t date, int64_t amount, int64_t base) {
        Dictionary lane, lanes, frame;
        lane["amount"] = amount; lane["base"] = base; lanes[0] = lane;
        frame["tax_day"] = date; frame["lanes"] = lanes;
        return frame;
    };
    AdvisoryCouncil periods;
    periods.commit(11, 1, 10, fiscal(1, 100, 1000), {}, {});
    periods.commit(11, 3, 10, fiscal(3, 120, 1200), {}, {});
    auto policy = order("tax", 7); policy["subject"] = 0;
    periods.observe(policy);
    periods.commit(11, 4, 10, {}, {}, {});
    periods.commit(11, 5, 10, fiscal(5, 0, 0), {}, {});
    check(bool(Dictionary(rows(periods)[0])["open"]), "discard partial observation");
    periods.commit(11, 7, 10, fiscal(7, 90, 1600), {}, {});
    const Dictionary result = rows(periods)[0];
    check(bool(result.get("comparable", false)) && int64_t(result["base_before"]) == 1200 &&
          int64_t(result["base_after"]) == 1600 && int64_t(result["actual"]) == 90, "equal period and tax base");
    check(periods.restore(periods.capture(), 11), "restore tax observations");
    auto invalid = periods.capture();
    Dictionary invalid_facts = invalid["facts"];
    invalid_facts["frontier"] = Array::make(12);
    check(!periods.restore(invalid, 11), "malformed frontier rejected");
    for (const char *field : {"war_status", "era_status"}) {
        auto corrupt = periods.capture();
        Dictionary corrupt_facts = corrupt["facts"];
        corrupt_facts[field] = "unknown";
        check(!periods.restore(corrupt, 11), "unknown unlock state refused");
    }
    auto hidden = periods.capture();
    Dictionary hidden_facts = hidden["facts"];
    hidden_facts["war_status"] = "available";
    check(!periods.restore(hidden, 11), "availability without a revealed technology refused");
    AdvisoryCouncil sites;
    auto frontier = [](std::initializer_list<int> cells, int days) {
        Dictionary frame;
        Array places;
        for (int cell : cells) {
            Dictionary site;
            site["source"] = 9; site["cell"] = cell; site["travel"] = days; site["maximum"] = 5;
            places.push_back(site);
        }
        frame["frontier"] = places;
        return frame;
    };
    sites.commit(11, 1, 10, frontier({10, 11}, 6), {}, {});
    sites.commit(11, 2, 10, frontier({11, 10}, 5), {}, {});
    check(rows(sites).size() == 1 && sites.restore(sites.capture(), 11), "route price or ordering is not a new destination");
    sites.commit(11, 3, 10, frontier({11, 12, 13}, 4), {}, {});
    sites.commit(11, 4, 10, frontier({12}, 4), {}, {});
    check(rows(sites).size() == 2 && int64_t(Dictionary(rows(sites)[1])["cell"]) == 12 &&
        int64_t(Dictionary(rows(sites)[1]).get("estimate", -1)) == 4 && sites.restore(sites.capture(), 11),
        "one notice for newly quoted destinations while older routes are still available");
    auto damaged_notice = sites.capture();
    Dictionary(Array(damaged_notice["records"])[1]).erase("estimate");
    check(!sites.restore(damaged_notice, 11), "an identified destination requires its original travel quote");
    auto member = [](int id, int age, int year_start = 0) {
        Dictionary d;
        d["stable_id"] = id; d["family_handle"] = id; d["profession_id"] = 1;
        d["age"] = age; d["building_type_id"] = 2; d["job_kind"] = 1;
        d["birth_day"] = year_start - 10 * age; d["retirement_day"] = year_start + 10 * (65 - age);
        d["surname"] = "A"; d["given_name"] = "B"; d["work"] = "mill";
        PackedInt32Array held; held.push_back(2); d["holdings"] = held;
        return d;
    };
    AdvisoryCouncil staff, resumed;
    Dictionary residents;
    residents["people"] = Array::make(member(1, 64, 250), member(2, 50, 250));
    staff.commit(11, 259, 10, residents, Array::make(mission(10, 74, "STARTED")), {});
    check(resumed.restore(staff.capture(), 11), "restore on eve of retirement");
    auto no_birth = staff.capture();
    Dictionary(Array(no_birth["people"])[0]).erase("birth_day");
    Dictionary(Array(no_birth["people"])[0]).erase("retirement_day");
    check(!resumed.restore(no_birth, 11), "v2 roster must include birthdays");
    no_birth["version"] = 1; no_birth.erase("birth_rule");
    AdvisoryCouncil old_roster;
    check(old_roster.restore(no_birth, 11) && old_roster.restore(old_roster.capture(), 11), "legacy roster can be saved before the next day");
    for (auto *book : {&staff, &resumed}) {
        residents["people"] = Array::make(member(1, 65, 260), member(2, 51, 260));
        book->commit(11, 260, 10, residents, {}, {});
        check(int64_t(Dictionary(book->snapshot()["state"])["stable_id"]) == 2, "age retirement and succession");
        check(rows(*book).size() > 1 && String(Dictionary(rows(*book)[1])["status"]) == "retired" &&
            int64_t(Dictionary(Dictionary(rows(*book)[0])["handler"])["stable_id"]) == 2,
            "one retirement notice, successor follows the open mission");
        residents["people"] = Array();
        book->commit(11, 261, 10, residents, Array::make(mission(10, 74, "RELOCATED")), {});
        const Dictionary original = rows(*book)[0];
        check(Dictionary(book->snapshot()["state"]).is_empty() && !bool(book->snapshot()["politics"]) &&
            int64_t(Dictionary(original["speaker"])["stable_id"]) == 1 && !bool(original["open"]),
            "vacancy preserves signatures and relocation grants no politics");
    }
    check(staff.capture().recursive_equal(resumed.capture(), 0), "succession parity");
    AdvisoryCouncil policies;
    residents["people"] = Array::make(member(3, 39), member(5, 39));
    policies.commit(11, 1, 10, residents, {}, {});
    check(Dictionary(policies.snapshot()["industry_advisor"])["stable_id"] != Dictionary(policies.snapshot()["finance"])["stable_id"],
        "equally qualified residents share duties");
    Dictionary item_tax = order("tax", 11);
    item_tax["tax_item"] = 2; item_tax["subject"] = 2; item_tax["rate"] = 600;
    policies.observe(item_tax);
    auto other_job = member(5, 39); other_job["building_type_id"] = 3;
    residents["people"] = Array::make(member(3, 39), other_job);
    policies.commit(11, 2, 10, residents, {}, {});
    Dictionary author = Dictionary(rows(policies)[0])["speaker"];
    check(bool(author["job_interest"]) && bool(author["family_interest"]) &&
        int64_t(Dictionary(policies.snapshot()["finance"])["building_type_id"]) == 3, "tax opinion keeps the old job and family interest");
    Dictionary reward = order("reward", 0);
    reward["action"] = "era_reward.choose"; reward["subject"] = 3; reward["choice"] = 1;
    policies.observe(reward);
    policies.commit(11, 3, 10, residents, {}, {});
    check(policies.restore(policies.capture(), 11) && Dictionary(rows(policies)[1])["status"] == "selected", "pending reward survives save");
    reward["action"] = "era_reward.settled"; reward["label"] = "granary";
    policies.observe(reward);
    policies.commit(11, 4, 10, residents, {}, {});
    check(Dictionary(rows(policies)[1])["status"] == "effective" && Dictionary(rows(policies)[1])["label"] == "granary",
        "only a modifier commit resolves the reward");
    AdvisoryCouncil deceased;
    residents["people"] = Array::make(member(13, 55));
    deceased.commit(11, 1, 10, residents, {}, {});
    residents["people"] = Array();
    PackedInt64Array deaths; deaths.push_back(13); residents["deaths"] = deaths;
    deceased.commit(11, 2, 10, residents, {}, {});
    deceased.commit(11, 3, 10, residents, {}, {});
    check(rows(deceased).size() == 1 && String(Dictionary(rows(deceased)[0])["status"]) == "died" &&
        deceased.restore(deceased.capture(), 11), "one confirmed death for three offices");
    auto legacy = before.duplicate(true);
    legacy["version"] = 1;
    legacy.erase("birth_rule");
    AdvisoryCouncil upgraded;
    check(upgraded.restore(legacy, 11) && int64_t(upgraded.capture()["version"]) == 4 &&
        rows(upgraded) == rows(first), "version one opinions retained on upgrade");
    auto wrong_calendar = upgraded.capture();
    wrong_calendar["birth_rule"] = 87;
    check(!upgraded.restore(wrong_calendar, 11), "unknown birth rule refused");
    AdvisoryCouncil mills;
    auto workshop = [&](int owner, int count, int stamp, int next_order) {
        Dictionary input, cells, types, stats, schedule, local, deadlines;
        stats["count"] = count; stats["stamp"] = stamp; stats["filled"] = count * 2;
        stats["id"] = "mill"; stats["output"] = 3000; stats["sold"] = 2000; stats["retained"] = 1000;
        types[2] = stats; cells[10] = types;
        input["industry"] = cells; input["capital"] = 10; input["people"] = Array::make(member(owner, 40));
        input["unemployed"] = 8 - count; input["vacancies"] = 2;
        for (int i = next_order; i <= 2; ++i) deadlines[i] = 2 + i;
        local[2] = deadlines; schedule[10] = local; input["schedule"] = schedule;
        Dictionary done, finished_types, finished_units;
        if (stamp == 3 || stamp == 4) finished_units[stamp - 2] = 1;
        finished_types[2] = finished_units; done[10] = finished_types;
        input["completed_orders"] = done;
        return input;
    };
    auto build = [](int seq) {
        Dictionary event;
        event["country_handle"] = 11; event["sequence"] = seq; event["cell_idx"] = 10; event["type_id"] = 2;
        event["ordered_units"] = 1; event["accepted_units"] = 1;
        event["ok"] = true; event["cash_paid"] = 5000; event["treasury_goods_used"] = 2000; event["market_goods_used"] = 1000;
        return event;
    };
    mills.commit(11, 1, 10, workshop(1, 1, 1, 3), {}, {});
    mills.commit(11, 2, 10, workshop(2, 1, 2, 1), {}, Array::make(build(1), build(2)));
    check(mills.restore(mills.capture(), 11), "two building sites persisted");
    auto old_builds = mills.capture();
    old_builds["version"] = 2;
    for (int i = 0; i < 2; ++i) {
        Dictionary old_row = Array(old_builds["records"])[i];
        old_row.erase("ordered_units"); old_row.erase("accepted_units");
    }
    AdvisoryCouncil legacy_builds;
    check(legacy_builds.restore(old_builds, 11) && legacy_builds.restore(legacy_builds.capture(), 11) &&
        !Dictionary(rows(legacy_builds)[0]).has("ordered_units"), "v2 orders keep unknown quantities through resave");
    old_builds["version"] = 3;
    check(!legacy_builds.restore(old_builds, 11), "v3 cannot lose both receipt quantities");
    legacy_builds.commit(11, 3, 10, workshop(2, 2, 3, 2), {}, {});
    check(!Dictionary(rows(legacy_builds)[0]).has("ordered_units") &&
        int64_t(Dictionary(rows(legacy_builds)[0]).get("completed_units", -1)) == 1 &&
        legacy_builds.restore(legacy_builds.capture(), 11), "a new delivery can settle a legacy order with no original quantity");
    auto wrong_type = mills.capture();
    Dictionary(Array(wrong_type["records"])[0])["ordered_units"] = "1";
    check(!mills.restore(wrong_type, 11), "string quantity rejected");
    mills.commit(11, 3, 10, workshop(2, 2, 3, 2), {}, {});
    const Dictionary mill = rows(mills)[0], other = rows(mills)[1];
    check(int64_t(mill["paid"]) == 5000 && int64_t(mill["goods"]) == 2000 && int64_t(mill["market_goods"]) == 1000 &&
        String(mill["status"]) == "operating" && String(other["status"]) == "started" && int64_t(other["due"]) == 4,
        "construction cost and each completion checked separately");
    check(String(mill["opinion"]) == "match" && int64_t(Dictionary(mill["speaker"])["stable_id"]) == 1 &&
        int64_t(Dictionary(mills.snapshot()["industry_advisor"])["stable_id"]) == 2, "earlier advice keeps its actual author");
    check(int64_t(mill.get("completed_units", -1)) == 1 && !other.has("completed_units"), "only the completed order has delivered units");
    auto contradictory = mills.capture();
    Dictionary(Array(contradictory["records"])[0])["completed_units"] = 3;
    check(!mills.restore(contradictory, 11), "a batch cannot complete more units than accepted");
    mills.commit(11, 4, 10, workshop(2, 3, 4, 3), {}, {});
    mills.commit(11, 5, 10, workshop(2, 3, 5, 3), {}, {});
    check(String(Dictionary(rows(mills)[0])["status"]) == "check_sales" && bool(Dictionary(rows(mills)[1])["open"]) &&
        mills.restore(mills.capture(), 11), "separate observation windows for local sales");
    auto malformed = mills.capture();
    Dictionary(Array(malformed["records"])[0])["opinion"] = 1;
    check(!mills.restore(malformed, 11), "malformed opinion rejected");
    mills.commit(11, 6, 10, workshop(2, 3, 6, 3), {}, {});
    const auto reviewed = rows(mills);
    const Dictionary review = reviewed[reviewed.size() - 1];
    check(review["kind"] == "sales" && review["status"] == "sales_reviewed" &&
        Dictionary(reviewed[0])["followup"] == review["id"] && Dictionary(reviewed[1])["followup"] == review["id"] &&
        mills.restore(mills.capture(), 11), "overlapping expansions share one separate market review");
    malformed = mills.capture();
    Dictionary(Array(malformed["records"])[reviewed.size() - 1])["cell"] = 122;
    check(!mills.restore(malformed, 11), "market follow-up cannot point to another place");
    AdvisoryCouncil choices;
    Dictionary alternatives = workshop(1, 2, 1, 3);
    alternatives["vacancies"] = 0;
    Dictionary types = Dictionary(alternatives["industry"])[10];
    for (int id : {2, 3, 4}) {
        auto option = Dictionary(types[2]).duplicate();
        option["seats"] = id == 2 ? 8 : 2;
        option["quote"] = id == 2 ? 900 : id == 3 ? 200 : 0;
        option["eligible"] = true; option["materials"] = 0;
        option["sold"] = id == 4 ? 0 : 3000;
        option["retained"] = 0;
        if (id == 4) option["filled"] = 0;
        types[id] = option;
    }
    choices.commit(11, 1, 10, alternatives, {}, {});
    const Dictionary goal = Array(choices.snapshot()["goals"])[1];
    check(goal.has("employment_plan") && int64_t(Dictionary(goal["employment_plan"])["type"]) == 2 &&
        int64_t(Dictionary(goal["finance_plan"])["type"]) == 3, "affordable and staffing options exclude a dormant industry");
    AdvisoryCouncil crowded;
    Dictionary many_quotes = alternatives.duplicate(true);
    Dictionary expanded = Dictionary(many_quotes["industry"])[10];
    for (int id : {5, 6, 7, 8}) {
        auto option = Dictionary(types[3]).duplicate();
        option["seats"] = id == 7 ? 12 : 4;
        option["quote"] = id == 8 ? 100 : 750;
        expanded[id] = option;
    }
    crowded.commit(11, 1, 10, many_quotes, {}, {});
    const Dictionary shortlist = Array(crowded.snapshot()["goals"])[1];
    const Array options = shortlist["sectors"];
    PackedInt32Array offered;
    for (int i = 0; i < options.size(); ++i) offered.push_back(Dictionary(options[i])["type"]);
    check(int64_t(Dictionary(shortlist["employment_plan"])["type"]) == 7 && int64_t(Dictionary(shortlist["finance_plan"])["type"]) == 8 &&
        offered.size() == 3 && offered.has(7) && offered.has(8) && offered.has(2), "compare every quote before trimming to three actionable rows");
    const auto short_view = crowded.snapshot();
    check(crowded.restore(crowded.capture(), 11) && crowded.snapshot().recursive_equal(short_view, 0), "same shortlist after restore");
    alternatives["vacancies"] = 8;
    choices.commit(11, 2, 10, alternatives, {}, Array::make(build(1)));
    check(!Dictionary(Array(choices.snapshot()["goals"])[1]).has("finance_plan") &&
        Dictionary(rows(choices)[0]).has("employment_plan") && choices.restore(choices.capture(), 11), "prior dissent is frozen when posts open");
    malformed = choices.capture();
    Dictionary bad_price = Dictionary(Array(malformed["records"])[0])["finance_plan"];
    bad_price["quote"] = -1;
    check(!choices.restore(malformed, 11), "malformed advice price rejected");
    AdvisoryCouncil remote;
    alternatives["vacancies"] = 0;
    remote.commit(11, 1, 10, alternatives, {}, {});
    auto remote_order = build(9); remote_order["cell_idx"] = 30;
    auto outside = workshop(1, 3, 2, 3);
    Dictionary outside_types = outside["industry"];
    outside_types[30] = types;
    Dictionary remote_work, remote_orders;
    remote_orders[11] = 1; remote_work[2] = remote_orders;
    Dictionary outside_deliveries = outside["completed_orders"];
    outside_deliveries[30] = remote_work;
    remote.commit(11, 2, 10, outside, {}, Array::make(remote_order));
    const Dictionary result_elsewhere = rows(remote)[0];
    check(!result_elsewhere.has("opinion") && !result_elsewhere.has("employment_plan") &&
        !result_elsewhere.has("prior_quote") && !result_elsewhere.has("completed_units") &&
        result_elsewhere["status"] == "unobserved", "another settlement inherits neither capital advice nor an unrelated completion");
    AdvisoryCouncil simultaneous;
    simultaneous.commit(11, 1, 10, workshop(1, 4, 1, 3), {}, {});
    auto demolish = build(55); demolish["command"] = "construction.demolish";
    demolish["ordered_units"] = 10; demolish["accepted_units"] = 4;
    simultaneous.commit(11, 3, 10, workshop(1, 1, 3, 3), {}, Array::make(build(1), demolish));
    check(Dictionary(rows(simultaneous)[0])["status"] == "operating" && Dictionary(rows(simultaneous)[1])["status"] == "removed" &&
        int64_t(Dictionary(rows(simultaneous)[1]).get("accepted_units", -1)) == 4 && simultaneous.restore(simultaneous.capture(), 11),
        "a real completion survives simultaneous demolition and the removal keeps the actual amount");
    Dictionary after_decade;
    // Both founders were 40 on day zero. At day 100 their birth days
    // must still be -400 on the ten-day test calendar.
    after_decade["people"] = Array::make(member(1, 50, 100));
    simultaneous.commit(11, 100, 10, after_decade, {}, {});
    auto archived = simultaneous.capture();
    Dictionary year_totals = Array(archived["summaries"])[0];
    check(int64_t(year_totals.get("demolished", 0)) == 4,
        "annual demolition count is the quantity removed, not the amount requested");
    check(simultaneous.restore(archived, 11), "archived demolition with an open delivery review restores");
    year_totals["demolished"] = -1;
    check(!simultaneous.restore(archived, 11), "negative annual removals refused");
    after_decade["people"] = Array::make(member(2, 50, 100));
    mills.commit(11, 100, 10, after_decade, {}, {});
    check(int64_t(Dictionary(Array(mills.snapshot()["years"])[0]).get("built", 0)) == 2,
        "archiving two completed orders and a linked sales review counts only the delivered buildings");
    check(mills.restore(mills.capture(), 11), "archived deliveries and linked sales review restore");
    AdvisoryCouncil science;
    auto research = order("research", 1);
    research["subject"] = 6;
    science.observe(research);
    Dictionary queue, study, studies;
    study["domain"] = 1; study["cost"] = 100; study["points"] = 13; study["position"] = 2;
    studies[6] = study; queue["studies"] = studies;
    science.commit(11, 1, 10, queue, {}, {});
    check(int64_t(Dictionary(Dictionary(rows(science)[0])["study"])["points"]) == 13 && science.restore(science.capture(), 11),
        "queued technology has real progress");
    malformed = science.capture();
    Dictionary bad_study = Dictionary(Dictionary(malformed["facts"])["studies"])[6];
    bad_study["position"] = 0;
    check(!science.restore(malformed, 11), "invalid queue position refused");
    PackedInt32Array selected; selected.push_back(6);
    queue["studies"] = Dictionary(); queue["activating"] = selected;
    science.commit(11, 2, 10, queue, {}, {});
    check(Dictionary(rows(science)[0])["status"] == "activating" && !bool(science.snapshot()["military"]), "pending study does not unlock army");
    queue["learned"] = selected; queue["military"] = true;
    science.commit(11, 3, 10, queue, {}, {});
    check(Dictionary(rows(science)[0])["status"] == "learned" && bool(science.snapshot()["military"]), "confirmed technology unlocks army");
    AdvisoryCouncil trade, saved_trade;
    auto offer = order("trade", 9);
    offer["admission"] = true; offer["status"] = "submitted"; offer["due"] = 1; offer["action"] = "military.diplomacy.propose_trade";
    trade.observe(offer);
    auto invalid_offer = trade.capture();
    Dictionary(Array(invalid_offer["pending"])[0]).erase("due");
    check(!saved_trade.restore(invalid_offer, 11), "undated admission refused");
    invalid_offer = trade.capture();
    Dictionary(Array(invalid_offer["pending"])[0]).erase("action");
    check(!saved_trade.restore(invalid_offer, 11), "admission without command refused");
    Dictionary intent, payments, foreign, market;
    intent["amount"] = 12000; intent["outgoing"] = true; payments[9] = intent;
    foreign["payments"] = payments; market["forces"] = foreign;
    trade.commit(11, 1, 10, market, {}, {});
    check(String(Dictionary(rows(trade)[0])["status"]) == "payable" && saved_trade.restore(trade.capture(), 11), "unpaid transfer restored");
    for (auto *book : {&trade, &saved_trade}) {
        book->observe(order("trade", 9));
        book->commit(11, 2, 10, {}, {}, {});
        check(rows(*book).size() == 1 && String(Dictionary(rows(*book)[0])["status"]) == "paid", "confirmed payment once");
    }
    check(trade.capture().recursive_equal(saved_trade.capture(), 0), "payment continuation parity");
    AdvisoryCouncil envoy, resumed_envoy;
    auto answer = order("diplomacy", 0);
    answer["action"] = "military.diplomacy.reply"; answer["subject"] = 5; answer["admission"] = true;
    answer["choice"] = 1; answer["status"] = "submitted"; answer["due"] = 2;
    envoy.observe(answer);
    Dictionary replies, incoming, cash, envoy_day, deals, settled;
    replies[5] = 82; cash["outgoing"] = false; cash["amount"] = 34000; incoming[82] = cash;
    deals["envoy_answers"] = replies; deals["envoy_intents"] = incoming; envoy_day["forces"] = deals;
    envoy.commit(11, 2, 10, envoy_day, {}, {});
    check(Dictionary(rows(envoy)[0])["status"] == "payable" && resumed_envoy.restore(envoy.capture(), 11), "envoy payment survives reload");
    auto orphan = envoy.capture();
    Dictionary(Array(orphan["records"])[0]).erase("payment_id");
    check(!resumed_envoy.restore(orphan, 11), "envoy cash promise requires its own payment ID");
    deals.clear(); settled[5] = true; deals["envoy_payments"] = settled;
    for (auto *book : {&envoy, &resumed_envoy}) {
        book->commit(11, 3, 10, envoy_day, {}, {});
        check(Dictionary(rows(*book)[0])["status"] == "payable", "unrelated payment cannot close an envoy decision");
    }
    settled[82] = true;
    for (auto *book : {&envoy, &resumed_envoy}) {
        book->commit(11, 4, 10, envoy_day, {}, {});
        book->commit(11, 5, 10, envoy_day, {}, {});
        check(rows(*book).size() == 1 && Dictionary(rows(*book)[0])["status"] == "received" &&
            int64_t(book->snapshot()["serial"]) == 3, "incoming foreign payment confirmed once");
    }
    check(envoy.capture().recursive_equal(resumed_envoy.capture(), 0), "envoy transfer parity");
    for (int date = 3; date <= 12; ++date) {
        trade.commit(11, date, 10, {}, {}, {});
        saved_trade.snapshot();
        saved_trade.commit(11, date, 10, {}, {}, {});
        check(saved_trade.capture().recursive_equal(trade.capture(), 0), "daily payment and cross-year continuation parity");
    }
    AdvisoryCouncil failed_trade;
    failed_trade.observe(offer);
    failed_trade.commit(11, 1, 10, market, {}, {});
    failed_trade.observe(order("trade", 9, false));
    failed_trade.observe(order("trade", 9, false));
    failed_trade.commit(11, 2, 10, {}, {}, {});
    check(rows(failed_trade).size() == 1 && Dictionary(rows(failed_trade)[0])["status"] == "rejected" &&
        int64_t(failed_trade.snapshot()["serial"]) == 3, "failed payment is terminal exactly once");
    AdvisoryCouncil army;
    auto move = order("military", 6);
    move["action"] = "military.corps.move"; move["due"] = 1; move["cell"] = 4; move["subject"] = 8;
    move["admission"] = true; move["status"] = "submitted";
    army.observe(move);
    Dictionary unit, groups, forces, day;
    unit["cell"] = 3; unit["target"] = 4; unit["supply"] = 32768;
    groups[8] = unit; forces["corps"] = groups; day["forces"] = forces;
    army.commit(11, 1, 10, day, {}, {});
    check(String(Dictionary(rows(army)[0])["status"]) == "moving" && army.restore(army.capture(), 11), "movement restored");
    unit["cell"] = 4;
    army.commit(11, 2, 10, day, {}, {});
    check(String(Dictionary(rows(army)[0])["status"]) == "arrived", "actual arrival");
    const auto immutable = army.snapshot();
    army.commit(11, 2, 10, {}, {}, {});
    check(immutable.recursive_equal(army.snapshot(), 0), "duplicate publication ignored");
    AdvisoryCouncil batch;
    auto deploy = move.duplicate();
    deploy["action"] = "military.corps.deploy_batch"; deploy["destination"] = 99;
    for (int id : {8, 9}) { deploy["subject"] = id; batch.observe(deploy); }
    batch.observe(order("military", 6, false));
    batch.commit(11, 1, 10, day, {}, {});
    check(rows(batch).size() == 2 && Dictionary(rows(batch)[0])["status"] == "rejected" &&
        Dictionary(rows(batch)[1])["status"] == "rejected", "atomic batch refusal applies to each corps");
    unit["front"] = 99; unit["deployed"] = true; unit["heads"] = 15;
    Dictionary second_group = unit.duplicate(); second_group["deployed"] = false;
    groups[9] = second_group;
    deploy["sequence"] = 7;
    for (int id : {8, 9}) { deploy["subject"] = id; batch.observe(deploy); }
    batch.commit(11, 2, 10, day, {}, {});
    check(Dictionary(rows(batch)[2])["status"] == "deployed" && Dictionary(rows(batch)[3])["status"] == "deploying" &&
        batch.restore(batch.capture(), 11), "same batch tracks separate actual deployments");
    second_group["deployed"] = true; second_group["supply"] = 16000;
    batch.commit(11, 3, 10, day, {}, {});
    check(Dictionary(rows(batch)[3])["status"] == "deployed" && int64_t(Dictionary(rows(batch)[3])["initial_supply"]) == 32768 &&
        int64_t(Dictionary(rows(batch)[3])["supply"]) == 16000, "deployment and supply update");
    AdvisoryCouncil drill;
    auto train = move.duplicate(); train["action"] = "military.train"; train["requested"] = 10;
    drill.observe(train);
    Dictionary assigned, courses, course, completed;
    assigned[6] = 83; course["days_total"] = 3; course["days_done"] = 1; course["in_course"] = 7; course["equipped"] = true;
    courses[83] = course; forces["courses"] = courses; forces["assigned"] = assigned;
    drill.commit(11, 1, 10, day, {}, {});
    check(Dictionary(rows(drill)[0])["status"] == "training" && drill.restore(drill.capture(), 11), "partial training by order ID");
    malformed = drill.capture(); Dictionary(Array(malformed["records"])[0])["days_done"] = 5;
    check(!drill.restore(malformed, 11), "invalid training progress refused");
    assigned.clear(); courses.clear(); completed[83] = 5; forces["completed"] = completed;
    drill.commit(11, 3, 10, day, {}, {});
    check(Dictionary(rows(drill)[0])["status"] == "trained_part" && int64_t(Dictionary(rows(drill)[0])["trained"]) == 5,
        "only count confirmed training transfers");
    auto explore = move.duplicate(); explore["action"] = "military.corps.explore"; explore["sequence"] = 8;
    drill.observe(explore); unit["exploration_day"] = 4; unit["exploration"] = "scout_returning";
    drill.commit(11, 4, 10, day, {}, {});
    check(bool(Dictionary(rows(drill)[1])["open"]) && drill.restore(drill.capture(), 11), "returning explorers remain active");
    unit["exploration"] = "partly_explored";
    drill.commit(11, 5, 10, day, {}, {});
    check(!bool(Dictionary(rows(drill)[1])["open"]), "exploration finishes on confirmed return");
    {
        AdvisoryCouncil treasury, resumed;
        Dictionary policy;
        policy["treasury_share_bp"] = 340; policy["research_share_bp"] = 5000;
        policy["era_share_bp"] = -1; policy["colonization_share_bp"] = -1;
        auto purchase = order("budget", 37);
        purchase["budget_day"] = 5; purchase["allocation"] = policy; purchase["status"] = "budget_wait";
        treasury.observe(purchase);
        check(resumed.restore(treasury.capture(), 11), "pending budget survives before publication");
        Dictionary order_proof, sample, frame;
        order_proof["sequence"] = 38; order_proof["effective_day"] = 5;
        PackedInt64Array limits, previous_paid;
        for (int n : {20000, 10000, 10000, 0}) limits.push_back(n);
        for (int n : {10, 20, 30}) previous_paid.push_back(n);
        sample["orders"] = Array::make(order_proof); sample["applied"] = policy;
        sample["daily"] = limits; sample["previous_paid"] = previous_paid; sample["sample"] = 5;
        frame["procurement"] = sample;
        treasury.commit(11, 5, 365, frame, {}, {});
        check(Dictionary(rows(treasury)[0])["status"] == "budget_wait" && resumed.restore(treasury.capture(), 11),
            "a different request with identical shares proves nothing");
        order_proof["sequence"] = 37; sample["sample"] = 7;
        resumed.commit(11, 7, 365, frame, {}, {});
        auto active = resumed.capture();
        check(Dictionary(rows(resumed)[0])["status"] == "budget_active" && !Dictionary(rows(resumed)[0]).has("budget_paid") &&
            treasury.restore(active, 11), "do not charge prior period to a newly applied policy");
        auto tamper = active.duplicate(true);
        Dictionary bad_row = Array(tamper["records"])[0]; bad_row["budget_paid"] = previous_paid;
        check(!treasury.restore(tamper, 11), "refuse partial budget masquerading as final");
        tamper = active.duplicate(true);
        Dictionary bad_facts = tamper["facts"]; bad_facts.erase("budget_report");
        check(!treasury.restore(tamper, 11), "active budget needs matching sample");
        tamper = active.duplicate(true); bad_row = Array(tamper["records"])[0];
        Dictionary bad_policy = bad_row["applied"]; bad_policy["research_share_bp"] = 4999;
        check(!treasury.restore(tamper, 11) && treasury.capture() == active, "refuse misattributed request without partial install");
        treasury.observe(order("budget", 38, false));
        treasury.commit(11, 8, 365, frame, {}, {});
        check(Dictionary(rows(treasury)[0])["status"] == "budget_active", "same sample and a refusal do not close observation");
        previous_paid.set(0, 3021); sample["previous_paid"] = previous_paid; sample["sample"] = 9; sample["orders"] = Array();
        treasury.commit(11, 9, 365, frame, {}, {});
        const Dictionary actual_budget = rows(treasury)[0];
        check(actual_budget["status"] == "budget_settled" && actual_budget["budget_paid"] == previous_paid &&
            resumed.restore(treasury.capture(), 11), "one finalized cash result after save and refusal");
        tamper = treasury.capture(); bad_row = Array(tamper["records"])[0]; bad_row["next_sample"] = 7;
        check(!resumed.restore(tamper, 11), "refuse zero-length procurement window");
        bad_row["next_sample"] = 9; previous_paid.set(0, -1); bad_row["budget_paid"] = previous_paid;
        check(!resumed.restore(tamper, 11), "refuse negative procurement spend");
        Dictionary source;
        source["type"] = 51; source["cell"] = 825; source["good"] = 9; source["missing"] = 10700;
        tamper = treasury.capture(); bad_row = Array(tamper["records"])[0]; bad_row["research_source"] = source;
        check(!resumed.restore(tamper, 11), "a purchase cannot also claim zero research spend");
        previous_paid.set(0, 0); sample["previous_paid"] = previous_paid; sample["source"] = source;
        AdvisoryCouncil shortage;
        check(shortage.restore(active, 11), "restore before supply check");
        shortage.commit(11, 9, 365, frame, {}, {});
        check(Dictionary(rows(shortage)[0]).get("research_source", Dictionary()) == source &&
            resumed.restore(shortage.capture(), 11), "confirmed zero spending links to actual building requirements");
        tamper = shortage.capture(); bad_row = Array(tamper["records"])[0]; Dictionary bad_source = bad_row["research_source"];
        bad_source["missing"] = 0;
        check(!resumed.restore(tamper, 11), "no fictitious zero deficit");
        auto v3 = active.duplicate(true); v3["version"] = 3; v3["facts"] = Dictionary();
        check(!resumed.restore(v3, 11), "do not allow active orders under a legacy tag");
        Dictionary old_row = Array(v3["records"])[0]; old_row["open"] = false; old_row["status"] = "effective";
        for (auto key : {"budget_day", "applied_day", "daily", "applied"}) old_row.erase(key);
        check(resumed.restore(v3, 11) && resumed.restore(resumed.capture(), 11) && Dictionary(rows(resumed)[0])["status"] == "budget_legacy",
            "v3 records preserve only the original request");
        Dictionary hint, blocked;
        hint["key"] = "tech"; hint["current"] = 5; hint["target"] = 24; hint["missing"] = 19;
        blocked["era_hint"] = hint; blocked["era_status"] = "locked"; blocked["required"] = 3; blocked["met"] = 3;
        treasury.commit(11, 10, 365, blocked, {}, {});
        const Array goals = treasury.snapshot()["goals"];
        check(Array(Dictionary(goals[2])["actions"]).has("technology") && resumed.restore(treasury.capture(), 11),
            "mandatory research still blocks advancement at the numeric quota");
        tamper = treasury.capture(); bad_facts = tamper["facts"]; Dictionary bad_hint = bad_facts["era_hint"]; bad_hint["missing"] = 1;
        check(!resumed.restore(tamper, 11), "inconsistent advancement hint refused");
    }
    report["ok"] = failures.is_empty();
    report["failures"] = failures;
    return report;
}
} // namespace pk
