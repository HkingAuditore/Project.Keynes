// Standalone planner regression. The fixture never supplies training data.
#include "country_ai_fixture.h"
#include "country_api.h"
#include <algorithm>
#include <iostream>
#include <stdexcept>

using namespace pk;

namespace {
struct Trial {
    CountryAiPlanOutput out;
    CountryAiMemory memory;
};

// Chain: owned cells 0 and 1; unowned 2,3,4. With vision 1, all
// observations and scores must be independent of the facts for 3 and 4.
Trial plan(int vision, int action, int value3, bool water3, int population=300,
           bool reinforce=false, int essentials=65536, int hungry=0) {
    CountryAiCatalog c;
    c.personalities.emplace_back();
    c.colonize_vision_radius=vision;
    c.colonize_target_ring=2;
    std::string error;
    if (!country_ai_validate_catalog(c,error)) throw std::runtime_error(error);
    RuntimeCountryPodSnapshot s;
    s.country_count=1; s.cell_count=5;
    s.country_active={1}; s.country_generation={1};
    s.country_cash={100000000}; s.territory_count={2};
    s.territory_offsets={0,2}; s.territory_cells={0,1};
    s.cell_country_slot={0,0,-1,-1,-1};
    s.is_water={0,0,0,uint8_t(water3),0};
    s.country_tax_defaults.assign(5,500);
    s.country_tax_default_modes.assign(5,0);
    s.research_queue_lengths.assign(4,0);
    s.research_weights_bp.assign(4,2500);
    std::vector<int32_t> neighbors(30,-1);
    for (int i=0;i<4;++i) {
        neighbors[6*i]=i+1;
        neighbors[6*(i+1)+1]=i;
    }
    std::vector<int32_t> values={1000,1000,1,value3,65536};
    std::vector<CountryAiMemory> memory(1);
    auto &m=memory[0];
    m.initialized=m.controlled=1; m.handle=uint64_t{1}<<32;
    m.last_research_day=m.last_strategy_day=m.last_tax_day=49;
    CountryAiEconomyDigest digest;
    digest.rows.emplace_back();
    auto &r=digest.rows[0];
    r.country_handle=m.handle; r.family_count=2; r.population=population;
    r.essentials_q16=essentials; r.hungry_share_q16=hungry;
    digest.cell_population={population-(reinforce?5:50),reinforce?5:50,0,0,0};
    CountryAiTechIndex tech;
    RuntimeCountryPodCatalog pod;
    AiExperiment e;
    if (action>=0) { e.slot=0; e.day=50; e.action=action; }
    CountryAiPlanInput input;
    input.experiment=&e; input.day=50; input.state=&s; input.catalog=&pod;
    input.tech=&tech; input.economy=&digest; input.neighbors=&neighbors;
    input.cell_value_q16=&values;
    uint64_t id=0;
    Trial trial;
    country_ai_plan(c,input,memory,id,trial.out);
    if (trial.out.records.size()!=1) throw std::runtime_error("missing record");
    trial.memory=m;
    return trial;
}

int target(const Trial &t) {
    if (t.out.colonization.empty()) return -1;
    const auto &a=t.out.colonization.front();
    if (t.out.colonization.size()!=1 || a.target_cell!=t.memory.colonize_last_target ||
        !std::binary_search(a.visible_cells.begin(),a.visible_cells.end(),a.target_cell))
        throw std::runtime_error("invalid or invisible committed target");
    return a.target_cell;
}
}

// The neighboring cell costs 30 to reach. Stone covers 25, agrarian 35.
static bool assigns_neighbor(uint64_t milestones, int radius) {
    pk::test::World world;
    auto &s = world.s;
    auto &pod = world.pod;
    s.cell_count = 2; s.is_water = {0, 0};
    s.territory_count = {2}; s.territory_offsets = {0, 2}; s.territory_cells = {0, 1};
    s.cell_country_slot = {0, 0}; s.cell_district_id = {1, -1};
    s.country_technologies = {milestones}; s.country_district_radii = {radius};
    auto &seat = s.admin_districts.emplace_back();
    seat.country_slot = 0; seat.district_id = 1; seat.center_cell = 0;
    pod.technology_era_milestone_indices = {0, 1};
    pod.district_topology_cell_count = 2;
    pod.district_topology_neighbors.assign(12, -1);
    pod.district_topology_neighbors[0] = 1; pod.district_topology_neighbors[9] = 0;
    pod.district_topology_is_land = {1, 1}; pod.district_topology_land_cost = {30, 30};
    pod.district_topology_has_river = {0, 0}; pod.district_topology_water_class = {0, 0};
    pod.district_topology_canal_mask = {0, 0};
    for (const auto &cmd : world.run(-1).commands)
        if (cmd.opcode == CountryApi::COMMAND_ASSIGN_CELL_TO_DISTRICT && cmd.cell == 1 && cmd.aux == 1)
            return true;
    return false;
}

int main() {
    if (assigns_neighbor(1, 25)) {
        std::cerr << "stone AI issued out-of-range assignment" << std::endl;
        return 20;
    }
    if (!assigns_neighbor(3, 25) || !assigns_neighbor(1, 30)) {
        std::cerr << "era or modifier radius was ignored" << std::endl;
        return 21;
    }
    for (int invalid : {-1,0,17}) {
        CountryAiCatalog c;
        c.personalities.emplace_back();
        std::string error;
        c.colonize_vision_radius=invalid;
        if (country_ai_validate_catalog(c,error) || error!="country_ai_colonize_radius_invalid") return 7;
        c.colonize_vision_radius=3; c.colonize_target_ring=invalid;
        if (country_ai_validate_catalog(c,error) || error!="country_ai_colonize_radius_invalid") return 8;
    }
    const auto near=plan(1,1,65536,false);
    const auto ocean=plan(1,1,65536,true);
    const auto poor=plan(1,1,1,false);
    const auto &trace=near.out.records[0].experiment_trace;
    if (trace!=ocean.out.records[0].experiment_trace || trace!=poor.out.records[0].experiment_trace) {
        std::cerr<<"unseen terrain changed the candidate trace, selected cells "
                 <<near.memory.colonize_last_target<<","<<ocean.memory.colonize_last_target<<","<<poor.memory.colonize_last_target<<"\n";
        return 1;
    }
    if (target(near)!=2 || target(plan(1,-1,65536,false))!=2) return 2;
    if (target(plan(2,1,65536,false))!=3 || target(plan(2,2,65536,false))!=2) return 3;
    if (target(plan(2,1,65536,false,300,true))!=1 || target(plan(2,2,65536,false,300,true))!=3) return 4;
    const auto hold=plan(2,0,65536,false);
    if (target(hold)!=-1 || hold.memory.colonize_intents || hold.memory.colonize_last_target!=-1) return 5;
    if (target(plan(2,-1,65536,false,149))!=-1 || target(plan(2,-1,65536,false,159))!=-1 ||
        target(plan(2,-1,65536,false,300,false,60000))!=-1 ||
        target(plan(2,-1,65536,false,300,false,65536,3000))!=-1) return 6;
    std::cout<<"AI land: vision, expansion, reinforcement, hold and eligibility PASS\n";
}
