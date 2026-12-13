"""Matched-support validation contrasts and a paired native spot check, never a release gate."""
import json
import sys
from pathlib import Path
import numpy as np
from annual import world_year
from audit import rows
from benchmark import check_origins,check_run,read_trial
from blind import paired_interval
from collect import atomic,digest,target_slot
from content_identity import source_bound
from food_context import decode,verify_predictions
from late_train import measure,profiles
from rank_panel import verified
from scoring import preferences,weights
from stable_train import verify
from train import lineage


def matched(control,stable):
    keys = ('seed','day','baseline','actual','outside','margin','arms')
    if (not control or len(control)!=len(stable) or len({r['seed'] for r in control})!=len(control)
            or any(a[k]!=b[k] for a,b in zip(control,stable) for k in keys)):
        raise ValueError('incomparable support, endpoints or world order')
    def diff(k):
        return paired_interval([a[k]-b[k] for a,b in zip(control,stable)])
    return dict(regret_reduction=diff('forced_regret'),mae_reduction=diff('mae'),
                optimism_reduction=diff('optimism'),
                gated_gain=paired_interval([b['realized_if_selected']-a['realized_if_selected'] for a,b in zip(control,stable)]),
                reversed=sum(a['forced']!=b['forced'] for a,b in zip(control,stable)),
                max_gap=max(r['gap'] for r in stable),margin=stable[0]['margin'])


def native(root,spec,groups):
    folder = root/'native'
    report = json.loads((folder/'paired.json').read_bytes())
    days = report['days']
    if (not source_bound(spec['build'],report) or days!=365 or spec['day']+90>days+5
            or [t['seed'] for t in report['trials']]!=spec['seeds'][:2]):
        raise ValueError('wrong native panel')
    result = []
    for trial in report['trials']:
        seed = trial['seed']
        g, = [g for g in groups if g.seed==seed]
        for name in ('rules','shadow','linear','tiny','small'):
            path = folder/str(seed)/name
            log = (path/'stdout.log').read_text(encoding='utf8',errors='replace')
            check_run(log,name,days,seed)
            table = preferences(log)
            if table!=spec['table'] or trial['preferences']!=table:
                raise ValueError('different country preferences')
            if name=='rules':
                stats,rules = read_trial(path,days,'RULES',table)
                if check_origins(root/'validation',seed,rules)!=[g.day]:
                    raise ValueError('missing restored window')
                reference = world_year(rules,rules,days)
                continue
            mode = 'SHADOW' if name=='shadow' else 'HYBRID'
            key = dict(shadow='tiny_stable',tiny='tiny_stable',small='small_stable',linear='linear_parent')[name]
            if trial[name]['model']!=spec['models'][key]['sha']:
                raise ValueError('different native model')
            model = decode((root/'locked'/(key+'.pkml')).read_bytes())
            stats,history = read_trial(path,days,mode,table,model[2],relative=name!='linear')
            if stats['traces']!=trial[name]['traces']:
                raise ValueError('different fallback counts')
            changes = [int(r['day']) for r in rows(path) if r['trace'].split(';')[0].split()[-1]=='hybrid']
            if len(changes)!=stats['traces'].get('hybrid',0):
                raise ValueError('unmatched change trace')
            if not changes and history!=rules:
                raise ValueError('changed simulation without policy switch')
            if changes and min(changes)<g.day:
                raise ValueError('reference invalidated by earlier switch')
            row, = [r for r in rows(path) if int(r['day'])==g.day and int(r['slot'])==target_slot(g.day)]
            profile = weights(table,row['personality'],row['agenda'])
            proof = verify_predictions(g.x,g.baseline,g.targets,row,profile,mode,model)
            expected = measure(g,model,profile)
            if (expected['scores']!=proof['scores'] or proof['best']!=expected['forced'] or
                    proof['selected']!=(g.baseline if mode=='SHADOW' else expected['chosen'])):
                raise ValueError('native decision mismatch')
            measured = world_year(history,rules,days)
            result.append(dict(name=name,seed=seed,proof=proof,changes=changes,traces=stats['traces'],
                               rules=reference['score'],policy=measured['score'],sampled_flags=measured['affected']))
    return result


def compare(root,sha):
    spec = verify(root/'locked',sha)
    groups,before = verified(root/'validation',spec)
    table = profiles(groups,root/'validation',spec['table'])
    result = dict(protocol=sha,groups=before,release_authorized=False,validation_only=True,models={})
    for name in ('tiny','small'):
        panels = []
        for variant in ('control','stable'):
            model = decode((root/'locked'/f'{name}_{variant}.pkml').read_bytes())
            if variant=='control':
                bounds = model[1]
            elif not np.array_equal(bounds,model[1]):
                raise ValueError('different feature limits')
            panels.append([measure(g,model,table[g.seed,g.day]) for g in groups])
        result['models'][name] = matched(*panels)
    result['native'] = native(root,spec,groups)
    if lineage(root/'validation')!=before or verify(root/'locked',sha)!=spec:
        raise ValueError('changed experiment sources')
    atomic(root/'comparison.json',result)


if __name__=='__main__':
    compare(Path(sys.argv[1]),sys.argv[2])