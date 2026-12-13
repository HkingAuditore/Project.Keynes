// Exercise the production planner and authoritative POD command application.
// No fixture observations are exported for training.
#include "country_ai_core.h"
#include "country_core_apply.h"
#include <iostream>
#include <sstream>
#include <stdexcept>

#include "country_ai_fixture.h"
using namespace pk;
namespace {
using test::World;
int main_test() {
    World w;
    auto &market=w.digest.rows[0].research_market;
    if (!market.valid()) return 18;
    market.requested=1;
    if (market.valid()) return 19;
    market={1,2,50000,25000,100000,50000,250000};
    if (!market.valid()) return 20;
    auto invalid=market;
    invalid.delivered=100001;
    if (invalid.valid()) return 21;
    invalid=market;
    invalid.stock=-1;
    if (invalid.valid()) return 22;
    const auto observed=market;
    market.requested=INT64_MAX;
    market.delivered=INT64_MAX-1;
    std::istringstream extreme(w.run(0).records.front().experiment_trace);
    std::string prefix;
    std::getline(extreme,prefix,';');
    int v;
    for (int i=0;i<=44+4;++i) if (!(extreme>>v)) return 24;
    if (v!=4095) return 25;
    market=observed;
    auto hold=w.run(0), rules=w.run(-1), base=w.run(1);
    if (!hold.commands.empty() || !hold.procurement.empty() || rules.commands.size()!=1 ||
        base.commands.size()!=1 || base.commands[0].position!=-1 || rules.commands[0].position!=-1 ||
        rules.commands[0].aux!=2 || base.commands[0].aux!=2) return 1;
    const auto &trace=hold.records[0].experiment_trace;
    bool moved=false, inserted=false;
    std::istringstream stream(trace); std::string block; std::getline(stream,block,';');
    int arm=-1;
    while (std::getline(stream,block,';')) {
        ++arm;
        std::istringstream row(block); int kind,tech,cell,score;
        if (!(row>>kind>>tech>>cell>>score)) return 2;
        int x[160];
        for (auto &v:x) if (!(row>>v)) return 11;
        if (x[34]!=409 || x[35]!=2048 || x[36]!=1638 || x[37]!=4096 ||
            x[80]!=1024 || x[116]!=4096 || x[117]!=4096) return 12;
        if (x[118]!=4096 || x[38]!=2048 || x[39]!=1024 || x[40]!=4096 || x[41]!=2048 ||
            x[42]!=10240 || x[43]!=1024 || x[44]!=2048) return 23;
        if (kind!=4) continue;
        if (x[159]!=(tech==1 ? 4096 : 2048) || x[137]!=512) return 13;
        if (tech!=1 && tech!=2) return 3;
        auto result=w.run(arm);
        if (result.commands.size()!=1) return 4;
        const auto &c=result.commands[0];
        if (c.aux!=tech || c.position!=0 || c.opcode!=(tech==1 ? 8 : 6)) return 5;
        RuntimeCountryCommand cmd;
        cmd.target_handle=c.target_handle; cmd.opcode=c.opcode; cmd.domain=c.domain;
        cmd.aux=c.aux; cmd.position=c.position;
        auto state=w.s;
        RuntimeCountryPodPlan plan; std::string error;
        if (!country_core_apply_command(state,w.pod,cmd,plan,error)) throw std::runtime_error(error);
        if (state.research_queues[0]!=tech || state.research_queues[1]!=0 ||
            state.research_progress!=w.s.research_progress || state.research_queue_lengths[0]!=(tech==1?2:3)) return 6;
        moved |= tech==1; inserted |= tech==2;
    }
    if (!moved || !inserted) {
        std::cerr<<"no executable priority alternatives: move="<<moved<<" insert="<<inserted<<"\n";
        return 7;
    }
    // Authored zero-cost heads need the first delivered point. A MOVE or
    // front insert must not replace one, even with no current national stock.
    World opening;
    opening.pod.technology_costs[0]=0;
    opening.s.research_progress[0]=0;
    opening.s.country_goods[0]=0;
    if (!opening.index.build(opening.pod)) return 26;
    for (int stock : {0,1}) {
        opening.s.country_goods[0]=stock;
        const auto original=opening.run(-1);
        const auto surveyed=opening.run(-1,nullptr,false,true);
        if (original.commands.size()!=1 || original.commands[0].position!=-1 ||
            surveyed.commands.size()!=1 || surveyed.commands[0].aux!=original.commands[0].aux ||
            surveyed.commands[0].position!=-1) return 27;
        if (surveyed.records[0].experiment_trace.find(";4 ")!=std::string::npos) return 28;
    }
    // A different domain still admits its own legal queue changes.
    // Give that domain a head: without it an insert is exactly the RULES
    // append, and is correctly deduplicated before the trace is produced.
    opening.pod.technology_domains[2]=opening.pod.technology_domains[3]=1;
    opening.s.country_discovered[0]|=8;
    opening.s.research_queue_lengths[1]=1;
    opening.s.research_queues[8]=3;
    if (!opening.index.build(opening.pod)) return 29;
    auto independent=opening.run(0).records[0].experiment_trace;
    if (independent.find(";4 1 ")!=std::string::npos || independent.find(";4 2 ")==std::string::npos) return 30;
    // Never displace an active milestone or act on missing supply observations.
    w.index.is_milestone[0]=1;
    if (w.run(0).records[0].experiment_trace.find(";4 ")!=std::string::npos) return 14;
    w.index.is_milestone[0]=0;
    w.s.research_consumed_total.clear();
    if (w.run(0).records[0].experiment_trace.find(";4 ")!=std::string::npos) return 15;
    w.s.research_consumed_total={4000000};
    // An occupied second domain permits a weight-only comparison without
    // moving the current heads, issuing a purchase or raising total funding.
    World lanes;
    lanes.pod.technology_domains[1]=1;
    lanes.s.country_discovered={3};
    lanes.s.research_queue_lengths={1,1,0,0};
    lanes.s.research_queues[1]=-1;
    lanes.s.research_queues[8]=1;
    lanes.s.research_weights_bp={6667,3333,0,0};
    if (!lanes.index.build(lanes.pod)) return 31;
    uint64_t before=0,after=0;
    auto standard=lanes.run(-1,&before);
    auto alternatives=lanes.run(-1,&after,false,true);
    if (before!=after || !standard.commands.empty() || !alternatives.commands.empty()) return 32;
    const auto find_weights=[](const CountryAiPlanOutput &out) {
        std::istringstream input(out.records.front().experiment_trace);
        std::string part; std::getline(input,part,';');
        int i=0;
        while (std::getline(input,part,';')) {
            std::istringstream row(part); int kind,tech,cell,score;
            if (!(row>>kind>>tech>>cell>>score)) throw std::runtime_error("bad trace");
            int x[160];
            for (auto &v:x) if (!(row>>v)) throw std::runtime_error("missing feature");
            if (kind==4 && tech==-1 && x[125] && x[126] && !x[137]) return i;
            ++i;
        }
        return -1;
    };
    const int lane_arm=find_weights(alternatives);
    if (lane_arm<0) return 33;
    const auto adjusted=lanes.run(lane_arm);
    if (adjusted.commands.size()!=1 || !adjusted.procurement.empty() || adjusted.commands.front().opcode!=5) return 34;
    const auto weights=adjusted.commands.front().weights_bp;
    if (weights[0]!=5001 || weights[1]!=4999 || weights[2] || weights[3]) return 35;
    auto applied=lanes.s;
    RuntimeCountryCommand allocation;
    allocation.target_handle=adjusted.commands.front().target_handle;
    allocation.opcode=5; allocation.weights_bp=weights;
    RuntimeCountryPodPlan allocation_plan; std::string allocation_error;
    if (!country_core_apply_command(applied,lanes.pod,allocation,allocation_plan,allocation_error) ||
        applied.research_queues!=lanes.s.research_queues || applied.research_progress!=lanes.s.research_progress ||
        applied.research_weights_bp[1]!=4999) return 36;
    lanes.s.country_goods[0]=0;
    if (find_weights(lanes.run(0))>=0) return 37;
    lanes.digest.rows[0].research_market=observed;
    if (find_weights(lanes.run(0))<0) return 39;
    lanes.s.research_auto_purchase[0]=0;
    if (find_weights(lanes.run(0))>=0) return 40;
    lanes.s.research_auto_purchase[0]=1;
    lanes.s.country_cash[0]=0;
    if (find_weights(lanes.run(0))>=0) return 41;
    lanes.s.country_cash[0]=100000000;
    lanes.s.country_goods[0]=1;
    lanes.ai.research_weight_threshold_bp=3333;
    if (find_weights(lanes.run(0))>=0) return 42;
    lanes.ai.research_weight_threshold_bp=1500;
    lanes.s.country_pending_technologies[0]=2;
    if (find_weights(lanes.run(0))>=0) return 43;
    lanes.s.country_pending_technologies[0]=0;
    lanes.pod.technology_costs[1]=0;
    if (!lanes.index.build(lanes.pod) || find_weights(lanes.run(0))>=0) return 44;
    lanes.pod.technology_costs[1]=6000000;
    if (!lanes.index.build(lanes.pod)) return 45;
    lanes.index.is_milestone[0]=1;
    if (find_weights(lanes.run(0))>=0) return 38;
    // A separate, budget-only package must not substitute a different target.
    World rich;
    rich.ai.research_budget_horizon_days=1;
    rich.ai.research_per_capita_budget=100000;
    const auto full=rich.run(1);
    if (full.procurement.size()!=1 || full.procurement[0].research_share_bp!=200) return 16;
    const auto budget=rich.run(4);
    if (budget.commands.size()!=1 || budget.commands[0].aux!=full.commands[0].aux ||
        budget.commands[0].position!=full.commands[0].position || !budget.procurement.empty() ||
        budget.records[0].research_share_bp!=50) return 17;
    w.s.country_cash[0]=0; w.s.country_goods[0]=0;
    if (w.run(0).records[0].experiment_trace.find(";4 ")!=std::string::npos) return 8;
    w.s.country_goods[0]=1;
    if (w.run(0).records[0].experiment_trace.find(";4 ")==std::string::npos) return 9;
    w.s.country_pending_technologies[0]=6;
    if (w.run(0).records[0].experiment_trace.find(";4 ")!=std::string::npos) return 10;
    return 0;
}
}
int main() {
    const int code=main_test();
    if (code) std::cerr<<"research failure "<<code<<"\n";
    else std::cout<<"AI research: queue priority, authority, prerequisites, stock and hold PASS\n";
    return code;
}
