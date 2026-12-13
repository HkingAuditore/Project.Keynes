"""Compare live predictions against same-build RULES inputs, never as outcome labels."""
import argparse
import json
from pathlib import Path

import numpy as np
from audit import rows
from food_context import FoodContext,decode,verify_predictions
from benchmark import check_run, check_trace, read_trial
from collect import atomic, digest, target_slot
from content_identity import source_bound
from scoring import preferences, weights
from survey import packets
from train import HoldRelative

RELATIVE_MODELS = (HoldRelative,FoodContext)


def check_series(inputs, rules, history, table, mode, model):
    by_day = {p['day']:p for p in inputs}
    if not inputs or len(by_day)!=len(inputs) or len(rules)!=len(history):
        raise ValueError('missing or duplicate observations')
    count = outputs = arms = 0
    first = None
    for reference, row in zip(rules,history):
        if any(reference[k]!=row[k] for k in ('day','slot','handle')):
            raise ValueError('changed decision schedule')
        day = int(row['day'])
        profile = weights(table,row['personality'],row['agenda'])
        reason = check_trace(row['trace'],mode,profile,model[2],relative=isinstance(model[0],RELATIVE_MODELS))
        if first is not None:
            # Later input states may no longer match the RULES reference.
            continue
        if reason!='hybrid' and reference!={k:v for k,v in row.items() if k!='trace'}:
            raise ValueError('changed history before policy switch')
        packet = by_day.pop(day,None)
        if not packet:
            if reason not in ('startup','missing'):
                raise ValueError('unexpected inference')
            continue
        if int(row['slot'])!=target_slot(day) or reason in ('startup','missing'):
            raise ValueError('missing scheduled inference')
        actions = packet['actions']
        x = np.array([a[4:] for a in actions],dtype=np.int64)
        checked = verify_predictions(x,packet['baseline'],[tuple(a[:3]) for a in actions],
                                     row,profile,mode,model)
        outputs += checked['verified_outputs']
        arms += len(actions)
        count += 1
        if reason=='hybrid':
            first = day
    if not count or any(first is None or day<=first for day in by_day):
        raise ValueError('incomplete inference comparison')
    return dict(packets=count,arms=arms,outputs=outputs,first_change=first,
                excluded_after_change=len(by_day),hold_relative=isinstance(model[0],RELATIVE_MODELS))


def audit_packets(scan,models,paired):
    survey = json.loads(scan.read_text())
    report = json.loads((paired/'paired.json').read_text())
    seeds = [t['seed'] for t in report['trials']]
    days = report['days']
    if (not seeds or seeds!=sorted(set(seeds)) or seeds!=survey['seeds'] or days+5!=survey['days'] or
            survey['build']!=report.get('native_build') or not source_bound(survey['revision'],report)):
        raise ValueError('different survey or paired trial inputs')
    if 'driver' in report and survey['revision']!=report['driver']:
        raise ValueError('different control driver')
    if 'survey' in report:
        from trajectory_guard import prepare
        if prepare(scan,seeds,report)!=report['survey']:
            raise ValueError('changed survey evidence')
    results = []
    verified = []
    for trial in report['trials']:
        seed = trial['seed']
        text = (scan.parent/str(seed)/'survey.log').read_text(encoding='utf8',errors='replace')
        if 'SCRIPT ERROR:' in text or ', 0 failures' not in text:
            raise ValueError('invalid RULES survey')
        records = [json.loads(line[10:]) for line in text.splitlines() if line.startswith('AI_SURVEY=')]
        inputs = packets(seed,days+5,records)
        verified.extend(inputs)
        rules = [{k:str(v) for k,v in r.items() if k!='trace'} for r in records]
        for name in ('rules','shadow','linear','tiny','small'):
            folder = paired/str(seed)/name
            log = (folder/'stdout.log').read_text(encoding='utf8',errors='replace')
            check_run(log,name,days,seed)
            table = preferences(log)
            if table!=trial['preferences']:
                raise ValueError('different catalog')
            if name=='rules':
                if read_trial(folder,days,'RULES',table)[1]!=rules:
                    raise ValueError('survey differs from RULES history')
                continue
            path = models/('tiny.pkml' if name=='shadow' else name+'.pkml')
            if digest(path)!=trial[name]['model']:
                raise ValueError('model mismatch')
            model = decode(path.read_bytes())
            mode = 'SHADOW' if name=='shadow' else 'HYBRID'
            summary,_ = read_trial(folder,days,mode,table,model[2],relative=isinstance(model[0],RELATIVE_MODELS))
            if summary['traces']!=trial[name]['traces']:
                raise ValueError('changed inference history')
            result = check_series(inputs,rules,rows(folder),table,mode,model)
            results.append(dict(seed=seed,model=name,sha256=trial[name]['model'],**result))
    if verified!=survey['packets']:
        raise ValueError('survey packet mismatch')
    return dict(release_authorized=False,diagnostic_only=True,labels_used=False,
                native_build=report['native_build'],survey_sha256=digest(scan),
                paired_sha256=digest(paired/'paired.json'),results=results)


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for key in ('scan','models','paired'):
        parser.add_argument(key,type=Path)
    args=parser.parse_args()
    atomic(args.paired/'packet_audit.json',audit_packets(**vars(args)))