// Planner-only stress test. Timing is diagnostic, never a correctness gate.
#include "country_ai_fixture.h"
#include <algorithm>
#include <chrono>
#include <iostream>
using namespace pk;

static uint64_t fingerprint(const test::World &w) {
    uint64_t hash=14695981039346656037ULL;
    auto mix=[&](uint64_t v){hash=(hash^v)*1099511628211ULL;};
    uint64_t rules_hash, survey_hash;
    const auto rules=w.run(-1,&rules_hash,true);
    const auto survey=w.run(-1,&survey_hash,true,true);
    const auto &packet=survey.records.front().experiment_trace;
    const auto trace=w.run(0,nullptr,true).records.front().experiment_trace;
    if (rules_hash!=survey_hash || rules.commands.size()!=survey.commands.size() ||
        rules.decisions.size()!=survey.decisions.size() || packet.find(" survey3;")==std::string::npos ||
        packet.substr(packet.find(';'))!=trace.substr(trace.find(';')))
        throw std::runtime_error("survey drift");
    const auto count=std::count(trace.begin(),trace.end(),';');
    if (count<6 || count>16) throw std::runtime_error("candidate count");
    for (int i=-1;i<count;++i) {
        uint64_t memory;
        auto out=w.run(i,&memory,true);
        mix(memory);
        auto bytes=out.records.front().experiment_trace;
        if (i>=0) {
            const auto version=bytes.find(" branch3;");
            if (version==std::string::npos) throw std::runtime_error("missing branch3");
            // Compare all payload bytes with the frozen feature-2 fixture.
            bytes[version+7]='2';
        }
        for (unsigned char ch:bytes) mix(ch);
        for (const auto &c:out.commands) {
            mix(c.opcode); mix(c.module); mix(c.slot); mix(c.target_handle); mix(c.cell);
            mix(c.aux); mix(c.domain); mix(c.position); mix(c.tax_kind); mix(c.tax_rate_bp);
            mix(c.tax_mode); mix(c.value); mix(c.tax_item);
            for (auto v:c.weights_bp) mix(v);
        }
        for (const auto &d:out.decisions) {
            mix(d.id); mix(d.day); mix(d.slot); mix(d.handle); mix(d.module); mix(d.outcome);
            mix(d.agenda); mix(d.subject); mix(d.value); mix(d.amount); mix(d.score_q16);
            for (auto v:d.alt_subject) mix(v);
            for (auto v:d.alt_score_q16) mix(v);
            for (auto v:d.reason) mix(v);
        }
        for (const auto &p:out.procurement) {
            mix(p.day); mix(p.country_handle); mix(p.research_share_bp); mix(p.sequence);
        }
        if (!out.colonization.empty()) throw std::runtime_error("unexpected expansion");
    }
    return hash;
}

int main() {
    test::World w;
    auto &s=w.s; auto &p=w.pod;
    constexpr unsigned n=512;
    s.technology_count=p.technology_count=n;
    s.technology_words=p.technology_words=n/64;
    p.technology_costs.resize(n,2000000); p.technology_flags.resize(n);
    p.technology_domains.resize(n); p.prerequisite_offsets.resize(n+1,1);
    p.research_condition_offsets.resize(n+1,1);
    s.country_discovered.assign(n/64,~uint64_t{0}); s.research_progress.resize(n);
    s.country_technologies.resize(n/64); s.country_pending_technologies.resize(n/64);
    if (!w.index.build(p)) return 1;
    w.ai.personalities.front().tax_max_bp.fill(2000);
    w.digest.rows.front().satisfaction_q16=65536;
    w.digest.rows.front().hungry_share_q16=5000;
    s.building_type_count=256; s.country_business_tax_overrides.resize(256);
    w.digest.food_building_types.resize(256);
    for (int i=0;i<256;i+=4) w.digest.food_building_types[i]=1;
    auto off=fingerprint(w);
    s.country_business_tax_overrides[0]=w.ai.subsidy_food_rate_bp;
    auto partial=fingerprint(w);
    w.digest.rows.front().hungry_share_q16=0;
    auto clear=fingerprint(w);
    std::cout<<"policy fingerprints "<<off<<" "<<partial<<" "<<clear<<"\n";
    // Frozen before sharing speculative work: all branch features, authority
    // commands, memory, decisions and procurement, including partial overrides.
    if (off!=13094265774741248572ULL || partial!=17381507037085160241ULL ||
        clear!=10954202855222015492ULL) return 2;
    std::vector<double> us;
    for (int i=0;i<101;++i) {
        auto start=std::chrono::steady_clock::now();
        auto out=w.run(1,nullptr,true);
        auto elapsed=std::chrono::steady_clock::now()-start;
        if (i) us.push_back(std::chrono::duration<double,std::micro>(elapsed).count());
    }
    std::sort(us.begin(),us.end());
    std::cout<<"policy branch us median="<<us[49]<<" p95="<<us[94]<<"\n";
}
