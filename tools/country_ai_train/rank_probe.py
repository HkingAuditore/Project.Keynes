"""Check the actual planner against the registered conditional trajectory, not just a model file."""
import json
from pathlib import Path
import sys
from audit import decode,rows,verify
from benchmark import check_origins,check_run,read_trial
from collect import atomic,digest,parse_survey,target_slot
from content_identity import source_bound
from packet_audit import check_series
from rank_matched import first,selection
from rank_panel import lock
from scoring import preferences,weights
from train import HoldRelative,Q,infer,lineage,paired_groups,utility
from tax_audit import attribution
import numpy as np


def compare(case,live):
    pairs = [('scores','scores'),('reason','reason'),('winner','best'),('pick','selected'),
             ('baseline','baseline'),('margin','margin'),('unsupported','outside'),('day','day')]
    if any(case[a]!=live[b] for a,b in pairs):
        raise ValueError('native policy differs from integer replay')


def decompose(group,model,winner):
    truth = utility(group.y)*Q
    best = int(truth.argmax())
    pred = infer(model,group.x)
    terms = attribution(group.y,pred,(best,winner,best))['cut']
    gap = float(truth[best]-truth[winner])
    if not np.isclose(sum(t['actual'] for t in terms.values()),gap,rtol=0,atol=1e-8):
        raise ValueError('inconsistent policy loss')
    return dict(best=best,winner=winner,forced_regret=gap,terms=terms)


def check(root,conditional,sha,plan_sha,seed):
    spec = lock(root/'locked',sha)
    protocol = conditional/'protocol.json'
    plan = conditional/'selection.json'
    selected = selection(conditional,protocol)
    report = json.loads((conditional/'report.json').read_bytes())
    extra = conditional/'branches'
    if (digest(plan)!=plan_sha or selected!=json.loads(plan.read_bytes()) or report['plan']!=plan_sha
            or report['protocol']!=digest(protocol) or report['added']!=lineage(extra)
            or json.loads(protocol.read_bytes())['parent']!=sha):
        raise ValueError('validation proof mismatch')
    choice, = [p for p in selected['selected'] if p['seed']==seed]
    group, = [g for g in paired_groups(extra)['validation'] if g.seed==seed and g.day==choice['day']]
    text = (conditional/'scan'/str(seed)/'survey.log').read_text(encoding='utf8',errors='replace')
    reference = [json.loads(l[10:]) for l in text.splitlines() if l.startswith('AI_SURVEY=')]
    horizon = json.loads(protocol.read_bytes())['days']
    if first(seed,horizon,reference)!=choice:
        raise ValueError('not the first registered packet')
    inputs = []
    for r in reference:
        if r['trace']:
            base,actions = parse_survey(r['trace'])
            inputs.append(dict(day=r['day'],actions=actions,baseline=base))
    rules = [{k:str(v) for k,v in r.items() if k!='trace'} for r in reference]
    strategy = json.loads((root/'rank_strategy.json').read_bytes())['conditional']
    result = dict(seed=seed,day=group.day,plan=plan_sha,release_authorized=False,posthoc=True,variants={})
    for folder,variant in [('probe_joint','joint'),('probe_vectors','rank')]:
        trial = root/folder
        data = json.loads((trial/'paired.json').read_bytes())
        run, = data['trials']
        days = data['days']
        if days+5!=horizon or run['seed']!=seed or not source_bound(spec['build'],data):
            raise ValueError('mismatched native scenario')
        table = run['preferences']
        output = {}
        for name in ('rules','shadow','linear','tiny','small'):
            directory = trial/str(seed)/name
            log = (directory/'stdout.log').read_text(encoding='utf8',errors='replace')
            check_run(log,name,days,seed)
            if preferences(log)!=table:
                raise ValueError('personality catalog changed')
            if name=='rules':
                if read_trial(directory,days,'RULES',table)[1]!=rules:
                    raise ValueError('changed RULES trajectory')
                check_origins(extra,seed,rules)
                continue
            key = 'linear_parent' if name=='linear' else ('tiny' if name=='shadow' else name)+'_'+variant
            if run[name]['model']!=spec['models'][key]['sha']:
                raise ValueError('wrong model used in game')
            q = decode((root/'locked'/(key+'.pkml')).read_bytes())
            mode = 'SHADOW' if name=='shadow' else 'HYBRID'
            summary,_ = read_trial(directory,days,mode,table,q[2],relative=isinstance(q[0],HoldRelative))
            history = rows(directory)
            series = check_series(inputs,rules,history,table,mode,q)
            if summary['traces']!=run[name]['traces'] or series['first_change'] is not None:
                raise ValueError('cannot compare diverged trajectory')
            row, = [r for r in history if int(r['day'])==group.day and int(r['slot'])==target_slot(group.day)]
            live = verify(group,row,weights(table,row['personality'],row['agenda']),mode,q)
            case, = [case for case in strategy[key] if case['seed']==seed]
            compare(case,live)
            output[name] = dict(series=series,decision=live,effects=decompose(group,q[0],live['best']))
        result['variants'][variant] = output
    if lock(root/'locked',sha)!=spec or report['added']!=lineage(extra):
        raise ValueError('probe data changed')
    return result


if __name__=='__main__':
    root,conditional,sha,plan,seed = sys.argv[1:]
    atomic(Path(root)/'rank_probe.json',check(Path(root),Path(conditional),sha,plan,int(seed)))