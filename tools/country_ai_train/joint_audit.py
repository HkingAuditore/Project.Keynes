"""Compare real fiscal and research branches at completion boundaries. Training only."""
import argparse
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from audit import check_lineage,decode
from collect import atomic,digest,split
from joint_windows import freeze,instruments
from risk import explain
from tax_audit import attribution
from train import dataset,infer,lineage,utility,Q


def evaluate(g, window, packet, prediction):
    if (split(g.seed)!='train' or (g.seed,g.day)!=(window['seed'],window['day']) or g.baseline!=0
            or instruments(packet)!={key:window[key] for key in ('business','food')}
            or not np.array_equal(g.x,[a[4:] for a in packet['actions']]) or np.isinf(g.y).any()
            or not np.isfinite(g.y[:,[12,28]]).all() or prediction.shape!=g.y.shape):
        raise ValueError('unmatched completion window')
    reference = [window['rules_counts'][i] for i in (0,6,18)]
    if [r['completed'] for r in packet['arms'][0]]!=reference:
        raise ValueError('completion reference drift')
    actual = utility(g.y)*Q
    forecast = utility(np.where(np.isfinite(g.y),prediction,np.nan))
    best,pick = int(actual.argmax()),int(forecast.argmax())
    rows = []
    for i,kind in enumerate(g.kinds):
        effects = attribution(g.y,prediction.astype(np.int64),(i,0,i))['cut']
        tech = sum(v['actual'] for k,v in effects.items() if k.endswith(('_research','_tech','_milestones')))
        if not np.isclose(sum(v['actual'] for v in effects.values()),actual[i]-actual[0],rtol=0,atol=1e-8):
            raise ValueError('inconsistent opportunity decomposition')
        label = ('business' if i==window['business'] else 'food' if i==window['food'] else
                 'rules' if i==0 else 'research' if kind==4 else 'other')
        rows.append(dict(index=i,kind=kind,role=label,target=list(g.targets[i]),
                         completed_vs_rules=g.y[i,[12,28]].tolist(),
                         predicted_completed_q12=prediction[i,[12,28]].tolist(),
                         actual=float(actual[i]-actual[0]),forecast=float(forecast[i]-forecast[0]),
                         research_contribution=tech,components=effects))
    return dict(seed=g.seed,day=g.day,first_observed=window['first_observed'],reference=reference,
                best=best,forced=pick,forced_loss=float(actual[best]-actual[pick]),arms=rows)


def run(original,models,root,sha):
    combined = root/'combined'
    plan = root/'plan.json'
    scan = root/'scan/survey.json'
    with TemporaryDirectory() as tmp:
        rebuilt = Path(tmp)/'replay'
        freeze(scan,original,models,plan,root/'branches',rebuilt,sha)
        expected = lineage(rebuilt)
        if lineage(combined)!=expected or digest(combined/'extension.json')!=digest(rebuilt/'extension.json'):
            raise ValueError('changed training extension')
    spec = json.loads(plan.read_bytes())
    parts = dataset(original)
    train = np.vstack([g.x for g in parts['train']])
    data = {(g.seed,g.day):g for g in dataset(combined)['train']}
    result = dict(training_only=True,release_authorized=False,interaction_identified=False,
                  protocol=sha,models={})
    for name in ('linear','tiny','small'):
        path = models/(name+'.pkml')
        q,bounds,margin = decode(path.read_bytes())
        if not np.array_equal(bounds,[train.min(0),train.max(0)]):
            raise ValueError('wrong parent bounds')
        explain(parts['validation'],q,margin)
        cases = []
        for window in spec['selected']:
            g = data[window['seed'],window['day']]
            packet = json.loads((combined/f'{g.seed}-{g.day}'/'group.json').read_bytes())
            case = evaluate(g,window,packet,infer(q,g.x))
            case['unsupported'] = np.flatnonzero(((g.x<bounds[0])|(g.x>bounds[1])).any(0)).tolist()
            cases.append(case)
        result['models'][name] = dict(sha256=digest(path),windows=cases)
    check_lineage(original,models)
    if (digest(plan)!=sha or digest(models/'report.json')!=spec['parent'] or lineage(combined)!=expected
            or lineage(root/'branches')!={k:v for k,v in expected.items() if k not in spec['original']}):
        raise ValueError('changed experiment during evaluation')
    return result


if __name__=='__main__':
    cli = argparse.ArgumentParser()
    for key in ('original','models','root'):
        cli.add_argument(key,type=Path)
    cli.add_argument('sha')
    args = cli.parse_args()
    atomic(args.root/'joint_audit.json',run(**vars(args)))