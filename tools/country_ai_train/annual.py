"""World-paired development diagnostics from audited, scheduled Country AI records.

These are sampled economic warning indicators, NOT authoritative extinction,
famine or bankruptcy events. No release can be authorized from this tool.
"""
import argparse
import json
from pathlib import Path
from statistics import fmean

from audit import rows
from blind import MODELS, evaluate, evaluation_sources, paired_interval
from collect import atomic, digest, target_slot
from compare_runs import recording


WEIGHTS = dict(survival=25, living=20, fiscal=15, economy=15, research=15, land=10)
RISKS = ('zero_territory', 'severe_hunger', 'empty_treasury')
FIELDS = ('population', 'territory', 'cash', 'reserve_days', 'household_income', 'completed',
          'completed_milestones', 'progress', 'hungry_share_q16', 'satisfaction_q16', 'essentials_q16')


def observation(row):
    values = {k: int(row[k]) for k in FIELDS}
    if (values['population'] <= 0 or any(v < 0 for k, v in values.items() if k != 'cash')
            or any(v > 65536 for k, v in values.items() if k.endswith('_q16'))
            or values['reserve_days'] > 3650 or int(row['commands_rejected'])):
        raise ValueError('missing or invalid committed country observation')
    return values


def relative(value, reference):
    # Bounded, increasing score; the RULES opening level maps to one half.
    return value / (value + reference)


def country_year(records, opening):
    base = observation(opening)
    if min(base['cash'], base['territory'], base['household_income']) <= 0:
        raise ValueError('missing positive RULES reference scale')
    income = base['household_income'] / base['population']
    samples = []
    flags = dict.fromkeys(RISKS, False)
    for row in records:
        r = observation(row)
        flags['zero_territory'] |= r['territory'] == 0
        flags['severe_hunger'] |= r['hungry_share_q16'] >= 16384
        flags['empty_treasury'] |= r['cash'] <= 0
        samples.append(dict(
            survival=(relative(r['population'], base['population']) + 1 - r['hungry_share_q16']/65536)/2,
            living=(r['essentials_q16'] + r['satisfaction_q16'])/131072,
            fiscal=(relative(max(0, r['cash']), base['cash']) + min(1, r['reserve_days']/360))/2,
            economy=relative(r['household_income']/r['population'], income),
            research=(relative(r['completed'], 1) + relative(r['completed_milestones'], 1)
                      + relative(r['progress'], 10000000))/3,
            land=relative(r['territory'], base['territory'])))
    if not samples:
        raise ValueError('no measured country observations')
    axes = {k:fmean(sample[k] for sample in samples) for k in WEIGHTS}
    return dict(axes=axes, score=sum(WEIGHTS[k]*v for k,v in axes.items()),
                observations=len(samples), flags=flags)


def world_year(history, rules, days):
    if days < 365:
        raise ValueError('short annual observation')
    # Five warm-up days. Each of the three foreign countries thinks every
    # fifth day; day one has no economy digest and must not count as death.
    expected = [(1,s) for s in (1,2,3)] + [(d,target_slot(d)) for d in range(2, days+6)
                                          if d%5 in (2,3,4)]
    for data in (history, rules):
        if [(int(r['day']), int(r['slot'])) for r in data] != expected:
            raise ValueError('incomplete or reordered decision history')
    handles = {int(r['slot']):int(r['handle']) for r in rules[:3]}
    if len(set(handles.values())) != 3 or min(handles.values()) <= 0:
        raise ValueError('invalid foreign country handles')
    for data in (history, rules):
        if any(int(r['handle']) != handles[int(r['slot'])] for r in data):
            raise ValueError('changed country identity')
    countries = {}
    for slot in handles:
        opening, = [r for r in rules if int(r['slot'])==slot and 1 < int(r['day']) <= 5]
        measured = [r for r in history if int(r['slot'])==slot and int(r['day']) > 5]
        countries[str(slot)] = country_year(measured, opening)
    return dict(countries=countries, score=fmean(c['score'] for c in countries.values()),
                observations=sum(c['observations'] for c in countries.values()),
                affected={k:sum(c['flags'][k] for c in countries.values()) for k in RISKS})


def compare_worlds(pairs):
    if not pairs or len({seed for seed, _, _ in pairs}) != len(pairs):
        raise ValueError('need unique paired worlds')
    if any(a['score'] <= 0 for _,a,b in pairs):
        raise ValueError('invalid reference score')
    pct = paired_interval([100*(b['score']-a['score'])/a['score'] for _,a,b in pairs])
    rates = {key:dict(rules=sum(a['affected'][key] for _,a,b in pairs)/(3*len(pairs)),
                      policy=sum(b['affected'][key] for _,a,b in pairs)/(3*len(pairs))) for key in RISKS}
    return dict(paired_pct=pct, affected_country_rates=rates,
                no_proxy_increase=all(v['policy'] <= v['rules'] for v in rates.values()),
                development_threshold_met=(pct['ci95'] is not None and pct['mean'] >= 5
                                           and pct['ci95'][0] > 0))


def report(groups, models, root, expected):
    spec = json.loads((root/'protocol.json').read_text())
    if digest(root/'protocol.json') != expected:
        raise ValueError('different annual protocol')
    modes = ('rules','shadow',*MODELS)
    def signatures():
        return {f'{s}/{m}':recording(root/'paired'/str(s)/m)[0] for s in spec['seeds'] for m in modes}
    instrumented = json.loads((root/'paired/paired.json').read_text()).get('waterfall', False)
    before = signatures()
    audit = evaluate(groups, models, root, expected, annual=True)
    worlds = []
    for seed in spec['seeds']:
        folder = root/'paired'/str(seed)
        rules = rows(folder/'rules')
        scores = {name:world_year(rows(folder/name), rules, spec['days']) for name in modes}
        if scores['rules'] != scores['shadow']:
            raise ValueError('shadow development drift')
        worlds.append(dict(seed=seed, **scores))
    if before != signatures() or digest(root/'protocol.json') != expected:
        raise ValueError('annual evidence changed')
    comparisons = {name:compare_worlds([(w['seed'],w['rules'],w[name]) for w in worlds])
                   for name in modes[1:]}
    sources = evaluation_sources()
    registered = spec.get('evaluation_sha256') == sources
    if 'evaluation_sha256' in spec and not registered:
        raise ValueError('annual estimator changed')
    return dict(version=1, release_authorized=False, authoritative_safety_verified=False,
                estimator_preregistered=registered, evaluation_sha256=sources, instrumented=instrumented,
                source_bound=audit['source_bound'], protocol_sha256=expected, recordings=before,
                days=spec['days'], cadence_days=5, weights=WEIGHTS, worlds=worlds,
                comparisons=comparisons, runtime=audit['summary'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('groups', 'models', 'root'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--verify', required=True)
    args = parser.parse_args()
    atomic(args.root/'development.json', report(args.groups, args.models, args.root, args.verify.lower()))