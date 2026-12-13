"""PKML v1/v2/v3, feature schema 3: interpret the exact integer packets produced by country_ai_policy.inc."""
from collections import Counter
import numpy as np

SCHEMA = 3
Q = 4096
SIZE = 160
NAMES = {}


def _block(start, fields):
    for i, name in enumerate(fields.split(), start):
        if i in NAMES or i >= SIZE or name in NAMES.values():
            raise ValueError('invalid feature layout')
        NAMES[i] = name


_block(0, 'population families_per_capita satisfaction essentials hunger carrying_load')
_block(16, 'treasury reserves cash_trend net_cash tax_paid subsidy_received income_tax consumption_tax business_tax')
_block(32, 'household_income household_expense')
_block(34, 'research_stock research_purchased research_consumed has_stock')
_block(38, 'research_offered_daily research_market_stock research_requested research_delivered research_demand research_markets research_fulfillment')
_block(52, 'carrying_effective carrying_geographic')
_block(68, 'milestones milestone_gap research_share queue0 queue1 queue2 queue3 weight0 weight1 weight2 weight3 progress')
_block(80, 'head_progress0 head_progress1 head_progress2 head_progress3')
_block(84, 'territory frontier expeditions failures started')
_block(100, 'satisfaction_ema pressure risk develop expand accumulate era_push stabilize affinity0 affinity1 affinity2 affinity3')
_block(112, 'has_economy has_progress has_values has_neighbors has_research_supply has_head_progress has_research_market')
_block(120, 'food_rate planned_share delta_income delta_consumption delta_business planned0 planned1 planned2 planned3')
_block(129, 'domain0 domain1 domain2 domain3 cost closure_cost goal invested queue_commands')
_block(138, 'has_target reinforce value distance land_score')
for j in range(8):
    _block(143+2*j, f'cost{j} domain_code{j}')
_block(159, 'first_queue_operation')
RESERVED = sorted(set(range(SIZE))-NAMES.keys())


def validate_packet(x, targets):
    if (x.shape != (len(targets), SIZE) or not len(x) or x.dtype.kind != 'i'
            or x.min() < -32768 or x.max() > 32767 or x[:,RESERVED].any()
            or (x[:,:120] != x[0,:120]).any()):
        raise ValueError('invalid state or reserved feature')
    flags = x[:, [*range(103,108), 37, *range(112,119), *range(129,133), 135,138,139]]
    if (not np.isin(flags,[0,Q]).all() or x[0,103:108].sum()!=Q or x[0,112]!=Q
            or (not x[0,113] and x[0,79]) or (not x[0,116] and x[0,34:38].any())
            or (not x[0,37] and x[0,34]) or (not x[0,117] and x[0,80:84].any())
            or ((x[0,71:75]==0)&(x[0,80:84]!=0)).any()):
        raise ValueError('invalid feature flags')
    if ((x[0,38:45]<0).any() or (not x[0,118] and x[0,38:45].any())
            or x[0,41]>x[0,40] or x[0,44]>Q or (x[0,43]!=32767 and x[0,43]%512)
            or (not x[0,43] and (x[0,39:42].any() or x[0,44]))):
        raise ValueError('invalid research market')
    for row, (kind,tech,cell) in zip(x,targets):
        n,rem = divmod(int(row[137]),512)
        if (rem or not 0<=n<=8 or (tech>=0)!=(n>0) or row[143+2*n:159].any()
                or row[159] not in (0,2048,4096) or (not n and row[159])
                or (kind==4 and not (row[116] and row[117]))
                or (row[159]==4096 and (kind!=4 or n!=1 or row[144] not in (1024,2048,3072,4096)
                                         or row[70+row[144]//1024]<1024))
                or (not n and row[129:137].any()) or (n and not row[129:133].any())
                or any(v not in (1024,2048,3072,4096) for v in row[144:143+2*n:2])):
            raise ValueError('inconsistent research features')
        if ((cell>=0)!=bool(row[138]) or (cell<0 and row[139:143].any())
                or (cell>=0 and not row[115]) or (not row[114] and row[140])):
            raise ValueError('inconsistent land features')


def cross_world_coverage(groups):
    # Only training seeds. Never choose the next sampling date from test labels.
    from collect import split
    if not groups or any(split(g.seed)!='train' for g in groups):
        raise ValueError('coverage requires training worlds')
    seeds = sorted({g.seed for g in groups})
    if len(seeds)<2:
        return {'worlds':len(seeds), 'supported':None}
    failures, details = Counter(), []
    for seed in seeds:
        others = np.concatenate([g.x for g in groups if g.seed!=seed])
        lo, hi = others.min(0), others.max(0)
        for g in groups:
            if g.seed!=seed:
                continue
            indices = np.flatnonzero(((g.x<lo)|(g.x>hi)).any(0))
            names = [NAMES[i] for i in indices]
            failures.update(names)
            details.append(dict(seed=seed,day=g.day,outside=names))
    return dict(worlds=len(seeds),supported=sum(not d['outside'] for d in details),
                outside_by_feature=dict(failures.most_common()), groups=details)
