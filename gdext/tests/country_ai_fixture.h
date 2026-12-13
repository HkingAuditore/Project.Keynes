#pragma once
#include "country_ai_core.h"
#include <stdexcept>

namespace pk::test {
struct World {
    CountryAiCatalog ai;
    RuntimeCountryPodCatalog pod;
    RuntimeCountryPodSnapshot s;
    CountryAiEconomyDigest digest;
    CountryAiTechIndex index;
    World() {
        ai.personalities.emplace_back();
        ai.research_min_share_bp=50;
        ai.research_max_share_bp=200;
        pod.technology_count=s.technology_count=5;
        pod.technology_words=s.technology_words=1;
        pod.technology_points_good_id=0;
        pod.research_conditions_complete=true;
        pod.technology_costs={12000000,6000000,4000000,100000,100000};
        pod.technology_domains.assign(5,0);
        pod.technology_flags.assign(5,0);
        pod.prerequisite_offsets={0,0,0,0,0,1}; pod.prerequisites={0};
        pod.research_condition_offsets={0,0,0,0,0,1};
        pod.research_condition_ops={1}; pod.research_condition_refs={0};
        pod.research_condition_values={0};
        if (!index.build(pod)) throw std::runtime_error("tech index");
        s.country_count=s.cell_count=s.good_count=1;
        s.country_active={1}; s.country_generation={1}; s.country_state_version={1};
        s.country_cash={100000000}; s.country_goods={1000000};
        s.territory_count={1}; s.territory_offsets={0,1}; s.territory_cells={0};
        s.cell_country_slot={0}; s.is_water={0};
        s.country_tax_defaults.assign(5,500); s.country_tax_default_modes.assign(5,0);
        // 0 is active, 1 waiting, 2 available, 3 hidden, 4 unmet prerequisite.
        s.country_discovered={23}; s.country_technologies={0}; s.country_pending_technologies={0};
        s.research_queue_lengths={2,0,0,0}; s.research_queues.assign(32,-1);
        s.research_queues[0]=0; s.research_queues[1]=1;
        s.research_progress={3000000,1000000,0,0,0}; s.research_progress_total={4000000};
        s.research_purchased_total={5000000}; s.research_consumed_total={4000000};
        s.research_weights_bp={10000,0,0,0}; s.research_auto_purchase={1};
        s.research_deferred_points={0};
        digest.rows.emplace_back(); auto &r=digest.rows.back();
        r.country_handle=uint64_t{1}<<32; r.population=40; r.essentials_q16=65536;
    }
    CountryAiPlanOutput run(int action, uint64_t *hash=nullptr, bool tax=false, bool survey=false) const {
        std::vector<CountryAiMemory> memory(1);
        auto &m=memory.front(); m.initialized=m.controlled=1; m.handle=digest.rows[0].country_handle;
        m.last_tax_day=m.last_strategy_day=m.last_colonize_day=49; m.research_share_bp=50;
        if (tax) m.last_tax_day=0;
        AiExperiment e; e.survey=survey;
        if (action>=0) { e.slot=0; e.day=50; e.action=action; }
        CountryAiPlanInput input;
        input.experiment=&e; input.day=50; input.state=&s; input.catalog=&pod;
        input.tech=&index; input.economy=&digest;
        uint64_t id=0; CountryAiPlanOutput out;
        country_ai_plan(ai,input,memory,id,out);
        if (out.records.size()!=1) throw std::runtime_error("missing decision");
        if (hash) *hash=country_ai_hash_memory(memory);
        return out;
    }
};
}
