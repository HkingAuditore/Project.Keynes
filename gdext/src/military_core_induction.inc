// Included by military_core_personnel_recruitment.cpp. A seat is capacity,
// never a population claim. Only Economy can confirm an actual induction.
void MilitaryCore::plan_inductions(const MilitaryWorldDigest &d, std::vector<MilitaryIntent> &out) {
    std::vector<QuotaCell> posts;
    for (size_t index = 0; index < _policy_handle.size(); ++index) {
        const int owner = int(index);
        const auto country = _policy_handle[index];
        if (!country || index >= d.country_handle.size() || d.country_handle[index] != country) continue;
        auto &policy = _policies[index];
        std::vector<MilitaryCorps *> groups;
        for (auto &g : _corps) if (g.country == country && !g.is_template && !g.closing) groups.push_back(&g);
        std::stable_sort(groups.begin(), groups.end(), [](auto a, auto b) { return a->priority > b->priority; });
        const auto heads = country_soldiers(owner);
        auto capacity = std::max<int64_t>(0, policy.effective_target - heads);
        std::map<std::pair<uint64_t,int>,int64_t> need;
        std::set<uint64_t> pending;
        for (auto *g : groups) {
            for (size_t i = 0; i < g->quotas.size(); i += 2) need[{g->id,g->quotas[i]}] = quota_heads(*g,i);
            for (auto *list : {&g->armies, &g->incoming}) for (auto handle : *list) {
                int slot = -1;
                if (resolve_army(handle,slot)) military_for_each_lot(*this, MILITARY_LOT_ARMY, slot, [&](int lot) {
                    need[{g->id,_lots.unit_type[lot]}] -= _lots.count[lot];
                });
            }
            for (const auto &move : g->transfers) {
                if (move.course) pending.insert(move.course);
                else need[{g->id,move.unit}] -= move.heads;
            }
        }
        std::map<int,int64_t> used;
        std::vector<MilitaryTrainingOrder *> scheduled;
        for (auto &o : _training) if (o.corps && o.country_slot == owner && o.count) scheduled.push_back(&o);
        std::stable_sort(scheduled.begin(), scheduled.end(), [&](const auto *a, const auto *b) {
            if (pending.count(a->id) != pending.count(b->id)) return pending.count(a->id) != 0;
            const auto diff = int64_t(a->days_done) * b->days_total - int64_t(b->days_done) * a->days_total;
            return diff ? diff > 0 : a->id < b->id;
        });
        for (auto *order : scheduled) {
            auto &o = *order;
            auto &gap = need[{o.corps,o.to_unit}];
            const int controller = controller_of(o.cell);
            const bool occupied = controller >= 0 && controller != owner;
            if (!pending.count(o.id) && (!occupied || gap <= 0)) resize_training_claim(o, _catalog.units[o.to_unit],
                std::max<int64_t>(0, std::min(gap,capacity)));
            gap -= o.count;
            capacity = std::max<int64_t>(0,capacity-o.count);
            used[o.cell] += o.count;
        }
        if (groups.empty()) continue;
        collect_posts(*this,d,owner,heads,posts);
        for (auto &p : posts) {
            const auto pop = d.cell_population[p.cell];
            const auto room = std::max<int64_t>(0, pop-kMinCellPopulationAfterLevy);
            p.volunteers = std::clamp<int64_t>(d.cell_unemployed[p.cell],0,room);
            const auto rate = clamp32(stat_bp(d, owner, MSTAT_LEVY_RATE),0,10000);
            p.levy = policy.levy_enabled ? std::min(room-p.volunteers, std::max<int64_t>(1,mul_div(pop,rate,10000))) : 0;
        }
        for (auto *group : groups) {
            auto &g = *group;
            if (!g.returns.empty() || corps_holds_other_service(g)) continue;
            if (g.armies.empty() && corps_rally(g,d) < 0) continue;
            for (size_t k = 0; k < g.quotas.size(); k += 2) {
                const int unit = g.quotas[k];
                const auto &type = _catalog.units[unit];
                if (!unlocked(d,owner,type.unlock_bit)) continue;
                auto &gap = need[{g.id,unit}];
                for (auto &p : posts) {
                    if (capacity <= 0 || gap <= 0) break;
                    if (p.local_limit && unit != _catalog.militia_unit && !type.mobilized) continue;
                    const auto seats = std::min({capacity,gap,p.open-used[p.cell]});
                    if (seats <= 0) continue;
                    const auto *state = cell_state(p.cell,false);
                    const auto speed = cell_training_speed_q16(_catalog,state);
                    const auto kind = kind_factor_q16(MILITARY_CLASS_LINE,type.unit_class,false);
                    const auto days = ceil_div_pos(int64_t(type.training_days)*kind,MILITARY_Q16);
                    MilitaryTrainingOrder o;
                    o.id = _next_id++; o.corps = g.id; o.country_slot = owner; o.cell = p.cell;
                    o.to_unit = int16_t(unit); o.count = seats;
                    o.days_total = int32_t(std::clamp<int64_t>(mul_div(days,stat_q16(d,owner,MSTAT_TRAINING_TIME),speed),1,100000));
                    // Wartime local militia has no professional school requirement.
                    if (p.local_limit && type.mobilized && type.is_default_militia) o.days_total = 1;
                    o.quality_q8 = policy.quality_policy == 0 ? 1280 : 256;
                    _training.push_back(o);
                    used[p.cell] += seats; gap -= seats; capacity -= seats;
                }
            }
            for (auto &o : _training) {
                if (o.corps != g.id || !o.count || o.days_done != o.days_total || pending.count(o.id)) continue;
                auto p = std::find_if(posts.begin(),posts.end(),[&](const auto &post){return post.cell == o.cell;});
                if (p == posts.end() || _next_id >= INT32_MAX) continue;
                const bool levy = !p->volunteers;
                auto &available = levy ? p->levy : p->volunteers;
                const auto take = std::min(o.count,available);
                if (take <= 0) continue;
                const auto &type = _catalog.units[o.to_unit];
                MilitaryTransfer m;
                m.course = o.id; m.lane = (_next_id++ << 32) | UINT32_MAX;
                m.heads = take; m.origin = m.cell = o.cell; m.unit = o.to_unit;
                m.quality = type.slot_count ? o.delivered_quality_q8 : o.quality_q8;
                m.condition = MILITARY_Q16; m.equipment = training_partial_equipment(type,o);
                m.kit = m.equipment ? MILITARY_Q16 : training_kit_factor_q16(type,o);
                g.transfers.push_back(m);
                MilitaryIntent in;
                in.kind = MILITARY_INTENT_ARMY_EMBARK; in.country_a = country; in.cell = o.cell;
                in.source_id = m.lane; in.count = take; in.reserved = levy ? 2 : 1;
                out.push_back(in);
                available -= take;
            }
        }
    }
    _training.erase(std::remove_if(_training.begin(),_training.end(),[](const auto &o){return !o.count;}),_training.end());
}
