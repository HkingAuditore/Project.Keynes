// Only selected plans reach the authority queues. Speculative calls have local
// memory, queue bits, output arrays and decision IDs; the selected plan is recomputed.
void plan_modules(ThinkContext &c, TechView &v, bool first) {
    const auto day=c.input.day;
    if (first || day-c.mem.last_research_day>=c.catalog.research_days) {
        if (c.action.research==-2) c.mem.last_research_day=day;
        else think_research(c,v);
    }
    if (first || day-c.mem.last_tax_day>=c.catalog.tax_days) {
        if (c.action.tax==9) c.mem.last_tax_day=day;
        else think_tax(c);
    }
    if (!first && day-c.mem.last_colonize_day>=c.catalog.colonize_days) think_colonize(c);
}

int16_t feature(int64_t v,int64_t scale) {
    const int64_t n=clamp64(v,-CASH_EMA_LIMIT,CASH_EMA_LIMIT);
    return int16_t(clamp64(n*4096/std::max<int64_t>(1,scale),-32768,32767));
}
// Exact floor(4096 * delivered / requested) without overflowing even at INT64_MAX.
int16_t fulfillment_q12(uint64_t delivered, uint64_t requested) {
    if (!requested) return 0;
    if (delivered==requested) return 4096;
    int16_t result=0;
    for (int i=0;i<12;++i) {
        delivered*=2;
        result=2*result+(delivered>=requested);
        if (delivered>=requested) delivered-=requested;
    }
    return result;
}
CountryAiFeatureVector state_features(const ThinkContext &c) {
    CountryAiFeatureVector x{};
    const auto &o=c.obs;
    const auto &r=*o.economy;
    const auto &s=*c.input.state;
    const size_t slot=o.slot;
    const int64_t pop=clamp64(r.population,1,1000000000);
    x[0]=feature(pop,10000); x[1]=feature(r.family_count,pop);
    x[2]=feature(o.satisfaction_q16,65536); x[3]=feature(o.essentials_q16,65536);
    x[4]=feature(r.hungry_share_q16,65536); x[5]=feature(r.carrying_load_q16,65536);
    x[16]=feature(o.cash,pop*1000000); x[17]=feature(o.reserve_days,3650);
    x[18]=feature(o.cash_trend_bp,10000); x[19]=feature(c.mem.cash_delta_ema,pop*10000);
    x[20]=feature(r.tax_paid,pop*10000); x[21]=feature(r.subsidy_received,pop*10000);
    for (int k=0;k<3;++k) x[22+k]=feature(s.country_tax_defaults[slot*COUNTRY_AI_TAX_KIND_COUNT+k],10000);
    x[32]=feature(r.income,pop*100000); x[33]=feature(r.expense,pop*100000);
    // Zero stock is an observation only if the committed goods lane exists.
    const auto &pod=*c.input.catalog;
    const int32_t points=pod.technology_points_good_id;
    if (points>=0 && uint32_t(points)<s.good_count && slot*s.good_count+points<s.country_goods.size() &&
        slot<s.research_purchased_total.size() && slot<s.research_consumed_total.size()) {
        x[116]=4096;
        x[34]=feature(s.country_goods[slot*s.good_count+points],10000000);
        x[37]=s.country_goods[slot*s.good_count+points]>0 ? 4096 : 0;
        x[35]=feature(s.research_purchased_total[slot],10000000);
        x[36]=feature(s.research_consumed_total[slot],10000000);
    }
    const auto &market=r.research_market;
    if (market.observed && market.valid()) {
        x[118]=4096;
        x[38]=feature(market.offered_daily,100000);
        x[39]=feature(market.stock,100000);
        x[40]=feature(market.requested,100000);
        x[41]=feature(market.delivered,100000);
        x[42]=feature(market.demand,100000);
        x[43]=feature(market.markets,8);
        x[44]=fulfillment_q12(market.delivered,market.requested);
    }
    x[52]=feature(r.carrying_k_eff,pop); x[53]=feature(r.carrying_k_geo,pop);
    x[68]=feature(c.mem.completed_milestones,16); x[69]=feature(c.mem.milestone_gap,10);
    x[70]=feature(c.mem.research_share_bp,1000);
    for (size_t i=0;i<4;++i) {
        x[71+i]=feature(s.research_queue_lengths[slot*4+i],COUNTRY_AI_QUEUE_SLOTS);
        x[75+i]=feature(s.research_weights_bp[slot*4+i],10000);
    }
    if (slot<s.research_progress_total.size()) x[79]=feature(s.research_progress_total[slot],10000000);
    if (pod.technology_count && s.research_progress.size()>=(slot+1)*pod.technology_count) {
        x[117]=4096;
        for (size_t d=0;d<4;++d) {
            const size_t lane=slot*4+d;
            if (!s.research_queue_lengths[lane]) continue;
            const auto head=s.research_queues[lane*COUNTRY_AI_QUEUE_SLOTS];
            if (head<0 || uint32_t(head)>=pod.technology_count) { x[117]=0; break; }
            x[80+d]=feature(s.research_progress[slot*pod.technology_count+head],pod.technology_costs[head]);
        }
        if (!x[117]) std::fill_n(x.begin()+80,4,0);
    }
    x[84]=feature(o.territory,100); x[85]=feature(o.frontier,100);
    x[86]=feature(r.expeditions_active,4); x[87]=feature(r.ai_colonization_failures,10);
    x[88]=feature(r.ai_colonization_started,10);
    x[100]=feature(c.mem.satisfaction_ema_q16,65536); x[101]=feature(c.mem.tax_pressure,8);
    x[102]=feature(c.personality.risk_bp,10000); x[103+c.mem.agenda]=4096;
    for (size_t i=0;i<4;++i) x[108+i]=feature(c.personality.domain_affinity_bp[i],10000);
    x[112]=4096; x[113]=slot<s.research_progress_total.size()?4096:0;
    x[114]=c.input.cell_value_q16?4096:0; x[115]=c.input.neighbors?4096:0;
    // 119 reserved.
    return x;
}

struct CountryAiCandidate {
    CountryAiActionPlan plan;
    CountryAiFeatureVector x;
    CountryAiPrediction y{};
    int64_t score=0;
    int kind=0, tech=-1, cell=-1;
    std::vector<int32_t> effects;
};

int64_t policy_score(const ThinkContext &c,const CountryAiPrediction &y) {
    const auto &bias=c.personality.agenda_bias_bp;
    int64_t w[]={25,20,15,15,15,10};
    const int agenda[]={4,4,2,0,3,1};
    int64_t total=0,score=0;
    for (int k=0;k<6;++k) {
        w[k]*=int64_t(std::clamp(bias[agenda[k]],1,100000))*(c.mem.agenda==agenda[k]?12:10);
        total+=w[k];
    }
    for (int t=0;t<2;++t) {
        const auto *v=y.data()+16*t;
        const int g[]={ (v[0]-v[1])/2,(v[2]+v[3])/2,(v[4]+v[5])/2,
            (v[8]+v[9]+v[10])/3,(v[11]+v[12]+v[13])/3,(v[14]+v[15])/2 };
        for (int k=0;k<6;++k) score+=(t?6:4)*w[k]*g[k];
    }
    return score/(10*total);
}

// Experimental reserve-buffer rule. A Tiny forecast may veto this single
// optional step, never replace a nonempty rule package or select another arm.
bool guarded_window(const ThinkContext &c) {
    const auto &a=c.catalog.agendas[c.mem.agenda];
    const int64_t target=int64_t(c.catalog.reserve_target_days)*(10000+a.tax_bias_bp)/10000;
    const auto floor=clamp_q16(int64_t(c.catalog.satisfaction_floor_q16)+a.satisfaction_floor_shift_q16);
    return c.input.day-c.mem.last_tax_day>=c.catalog.tax_days && c.mem.tax_pressure==0 &&
        c.catalog.tax_step_bp>0 && c.catalog.tax_step_bp<=100 && c.mem.cash_delta_ema<0 &&
        c.obs.cash>c.catalog.reserve_floor_cash && target>0 && c.obs.reserve_days>=target &&
        c.obs.reserve_days<RESERVE_DAYS_CAP && c.obs.reserve_days<=2*target &&
        c.obs.satisfaction_q16>=floor+c.catalog.tax_deadband_q16 &&
        c.obs.essentials_q16>=COUNTRY_AI_HUNGRY_ESSENTIALS_Q16 &&
        c.obs.economy->hungry_share_q16<=c.catalog.subsidy_off_hungry_share_q16;
}

CountryAiActionPlan choose_policy(ThinkContext &c,const TechView &initial,std::string &trace) {
    const auto &e=*c.input.experiment;
    const auto &s=*c.input.state;
    const auto &pod=*c.input.catalog;
    const bool guarded=e.policy==AiPolicy::GUARDED;
    if (guarded && !guarded_window(c)) {
        trace="0 0 0 0 guard_closed";
        return {};
    }
    const auto base=state_features(c);
    const bool tax=c.input.day-c.mem.last_tax_day>=c.catalog.tax_days;
    const bool research=c.input.day-c.mem.last_research_day>=c.catalog.research_days;
    std::vector<LandChoice> land;
    CountryAiMemory test=c.mem;
    CountryAiPlanOutput result;
    uint64_t id=0;
    ThinkContext probe{c.catalog,c.input,test,c.personality,c.obs,c.milestones,id,result};
    probe.land_choices=&land;
    if (c.input.day-test.last_colonize_day>=c.catalog.colonize_days) think_colonize(probe);
    const int default_cell=result.colonization.empty()?-1:result.colonization.front().target_cell;
    std::vector<CountryAiCandidate> options;
    options.reserve(16);
    // Scope all scratch data to one country and one committed observation.
    // Only the encoded research prefix is shared, never memory or authority IDs.
    TechView view=initial;
    CountryAiCandidate standard;
    int standard_share=c.mem.research_share_bp;
    bool have_research=false, have_subsidy=false;
    int standard_subsidy=0;
    std::vector<int32_t> subsidy_effects;
    int baseline=0;
    auto add=[&](int kind,CountryAiActionPlan plan) {
        test=c.mem; id=0;
        result.commands.clear(); result.decisions.clear();
        result.procurement.clear(); result.colonization.clear();
        ThinkContext q{c.catalog,c.input,test,c.personality,c.obs,c.milestones,id,result};
        q.action=plan;
        const bool reuse=research && plan.research==-1 && have_research;
        CountryAiCandidate a{};
        if (reuse) {
            a=standard;
            test.research_share_bp=standard_share;
        } else {
            a.x=base;
            if (research && plan.research!=-2) {
                view.queued=initial.queued;
                think_research(q,view);
            }
        }
        auto &x=a.x;
        x[121]=feature(test.research_share_bp,1000);
        auto append=[](std::vector<int32_t> &effects,const CountryAiCommand &cmd) {
            effects.insert(effects.end(),{cmd.opcode,cmd.aux,cmd.tax_kind,cmd.tax_rate_bp,cmd.tax_item});
        };
        for (const auto &cmd:result.commands) {
            append(a.effects,cmd);
            if (cmd.opcode==5) for (int j=0;j<4;++j) {
                x[125+j]=feature(cmd.weights_bp[j],10000); a.effects.push_back(cmd.weights_bp[j]);
            }
            if (cmd.opcode==6 || cmd.opcode==8) {
                a.effects.push_back(cmd.position);
                const int tech=cmd.aux;
                if (a.tech<0) {
                    a.tech=tech;
                    x[159]=cmd.opcode==8 ? 4096 : cmd.position==0 ? 2048 : 0;
                }
                x[129+cmd.domain]=4096;
                const int64_t cost=pod.technology_costs[tech];
                x[133]=feature(cost,10000000); x[134]=feature(view.remaining_closure_cost(*c.input.tech,tech),10000000);
                x[135]=tech==c.milestones.goal?4096:0;
                const size_t i=size_t(c.obs.slot)*pod.technology_count+tech;
                if (i<s.research_progress.size()) x[136]=feature(s.research_progress[i],cost);
                x[137]+=512;
                const auto index=size_t(143+2*(x[137]/512-1));
                x[index]=feature(cost,10000000);
                x[index+1]=feature(cmd.domain+1,4);
            }
        }
        if (research && plan.research==-1 && !have_research) {
            standard=a; standard_share=test.research_share_bp; have_research=true;
        }
        a.kind=kind; a.plan=plan;
        if (plan.research>=0) {
            if (!x[116] || !x[117] || !pod.research_conditions_complete) return;
            if (plan.research==4) {
                if (result.commands.size()!=1 || result.commands.front().opcode!=5) return;
            } else if (plan.research==3) {
                // The effect comparison below removes unchanged budget plans.
                if (!q.obs.queued_techs) return;
            } else {
                if (a.tech<0) return;
                // Even one point advances work. Without stock, only consider
                // a funded purchase; Economy still owns quotes and reservations.
                const int64_t burn=clamp64(-c.mem.cash_delta_ema,0,CASH_EMA_LIMIT);
                const auto floor=c.catalog.reserve_floor_cash+burn*c.catalog.reserve_target_days/4;
                if (!x[37] && (test.research_share_bp<=0 || c.obs.cash<=floor)) return;
            }
        }
        result.commands.clear();
        if (tax && plan.tax!=9) think_tax(q);
        if (plan.tax!=0 && plan.tax!=9 && result.commands.empty()) return;
        for (const auto &cmd:result.commands) {
            append(a.effects,cmd);
            if (cmd.opcode==11 && cmd.tax_kind>=0 && cmd.tax_kind<3)
                x[122+cmd.tax_kind]=feature(cmd.tax_rate_bp,10000)-x[22+cmd.tax_kind];
        }
        // Subsidy reads committed overrides, not the proposed tax defaults.
        if (plan.subsidy==-1) {
            if (!have_subsidy) {
                result.commands.clear();
                standard_subsidy=think_subsidy(q);
                for (const auto &cmd:result.commands) append(subsidy_effects,cmd);
                have_subsidy=true;
            }
            x[120]=feature(standard_subsidy,10000);
            a.effects.insert(a.effects.end(),subsidy_effects.begin(),subsidy_effects.end());
        } else {
            result.commands.clear();
            x[120]=feature(think_subsidy(q),10000);
            for (const auto &cmd:result.commands) append(a.effects,cmd);
        }
        a.cell=plan.land==-1 ? default_cell : std::max(-1,plan.land);
        a.effects.insert(a.effects.end(),{test.research_share_bp,a.cell});
        if (a.cell>=0) {
            x[138]=4096; x[139]=s.cell_country_slot[a.cell]==c.obs.slot?4096:0;
            if (c.input.cell_value_q16) x[140]=feature((*c.input.cell_value_q16)[a.cell],65536);
            for (const auto &t:land) if (t.cell==a.cell) {
                x[141]=feature(t.distance,10); x[142]=feature(t.score,65536);
            }
        }
        for (size_t i=0;i<options.size();++i) if (options[i].effects==a.effects) {
            if (kind==1) baseline=int(i);
            return;
        }
        if (kind==1) baseline=int(options.size());
        options.push_back(std::move(a));
    };
    add(0,{9,2,-2,-2}); add(1,{});
    if (guarded && (baseline!=0 || standard_subsidy!=0)) {
        trace="0 0 0 0 guard_busy";
        return {};
    }
    if (tax) for (int change:{1,-1,-2}) add(2,{change});
    for (int on:{0,1}) add(3,{0,on});
    if (research) {
        const size_t start=options.size();
        for (int i=0;i<4;++i) add(4,{0,-1,i});
        // Never replace an existing research, fiscal or territorial package.
        // A funding change that deduplicated can leave one of the four slots free.
        const bool supply=base[37] || (base[118] && (base[38]>0 || base[39]>0) &&
            c.mem.research_share_bp>0 && s.research_auto_purchase[c.obs.slot] &&
            c.obs.cash>c.catalog.reserve_floor_cash+clamp64(-c.mem.cash_delta_ema,0,CASH_EMA_LIMIT)*
                       c.catalog.reserve_target_days/4);
        if (baseline==0 && options.size()-start<4 && base[116] && base[117] && supply)
            add(4,{0,-1,4});
    }
    if (!land.empty()) {
        add(5,{0,-1,-1,-2});
        for (const auto &t:land) if (t.cell!=default_cell && options.size()<15) add(5,{0,-1,-1,t.cell});
    }
    if (tax && c.obs.economy->hungry_share_q16>=c.catalog.subsidy_on_hungry_share_q16)
        add(6,{-1,1,-1,-2});
    else if (tax && standard_subsidy!=0 &&
             c.obs.economy->hungry_share_q16>c.catalog.subsidy_off_hungry_share_q16) {
        // Inside the hysteresis band, compare replacing food-specific relief
        // with a lower general business rate. Both standalone alternatives
        // must already exist. Reuse the normal legality and deduplication path.
        bool cut=false,clear=false;
        for (const auto &a:options) {
            cut |= a.kind==2 && a.x[124]<0 && a.x[124]!=options[baseline].x[124];
            clear |= a.kind==3 && a.plan.subsidy==0;
        }
        if (cut && clear && options.size()<16) add(6,{-2,0});
    }
    const bool branch=e.day==c.input.day && e.slot==c.obs.slot;
    // Compare only scored candidates. A later baseline still has its default
    // score of zero and would incorrectly beat every earlier negative score.
    const bool features_only=branch || e.survey;
    int best=features_only ? baseline : 0, chosen=baseline;
    if (!features_only && (options.empty() || options.front().kind!=0 ||
            !e.model.predict_packet(options.data(),options.size()))) {
        trace="0 0 0 0 missing";
        return CountryAiActionPlan{};
    }
    bool supported=!research || !pod.technology_count || (base[116] && base[117]);
    for (int i=0;i<int(options.size());++i) {
        auto &a=options[i];
        if (!features_only) {
            supported &= e.model.supports(a.x);
            a.score=policy_score(c,a.y);
            auto &b=options[best];
            if (a.score>b.score || (a.score==b.score && std::tie(a.kind,a.tech,a.cell)<std::tie(b.kind,b.tech,b.cell))) best=i;
        }
    }
    const bool improves=supported && options[best].score-options[baseline].score>e.model.margin;
    if (branch) chosen=e.action>=0 && e.action<int(options.size()) ? e.action : -1;
    else if (e.policy==AiPolicy::HYBRID && improves) chosen=best;
    if (guarded) {
        const auto &arm=options[best];
        const bool approved=supported && arm.kind==2 && arm.plan.tax==1 &&
            country_ai_guarded_forecast(arm.score,arm.y);
        if (approved) chosen=best;
        trace=std::to_string(baseline)+" "+std::to_string(chosen)+" "+std::to_string(best)+
            " 0 "+(!supported?"unsupported":approved?"guarded":"guard_veto");
    }
    // Compact diagnostic rows only, never consumed by subsequent simulation days.
    else trace=std::to_string(baseline)+" "+std::to_string(chosen)+" "+std::to_string(best)+" "+
        std::to_string(e.model.margin)+" "+(e.survey?"survey3":branch?"branch3":!supported?"unsupported":!improves?"margin":e.policy==AiPolicy::SHADOW?"shadow":"hybrid");
    for (const auto &a:options) {
        trace+=";"+std::to_string(a.kind)+" "+std::to_string(a.tech)+" "+std::to_string(a.cell)+" "+std::to_string(a.score);
        if (features_only) for (auto v:a.x) trace+=" "+std::to_string(v);
        else for (auto v:a.y) trace+=" "+std::to_string(v);
    }
    return chosen<0 || chosen==baseline ? CountryAiActionPlan{} : options[chosen].plan;
}
