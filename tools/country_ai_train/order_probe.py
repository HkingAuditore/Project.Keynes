"""Diagnostic RULES/Tiny/Tiny/RULES timing block. No replacement runs or trimming."""
import argparse
import csv
import json
import os
from pathlib import Path
import subprocess

import numpy as np
from audit import check_lineage, decode, rows
from benchmark import check_run, commit_intervals, compare_cost, perf_identity, read_trial
from collect import atomic, digest
from content_identity import fingerprint, live_build, source_bound
from packet_audit import check_series
from scoring import preferences
from survey import packets
from train import AccumulatorRelative


ORDER = ('rules','tiny','tiny','rules')


def summarize(times, history, network='tiny'):
    if network not in ('tiny','small'):
        raise ValueError('unknown timing network')
    if len(history)!=4 or history[0]!=history[3] or history[1]!=history[2]:
        raise ValueError('missing or divergent repeated decisions')
    data = np.asarray(times,dtype=float)
    if (data.ndim!=2 or data.shape[0]!=4 or data.shape[1]<10
            or not np.isfinite(data).all() or (data<0).any()):
        raise ValueError('incomplete timing block')
    def stats(x):
        return dict(mean_ms=float(x.mean()),p95_ms=float(np.percentile(x,95)))
    first,second = compare_cost(stats(data[0]),stats(data[1])),compare_cost(stats(data[3]),stats(data[2]))
    rules,net = stats(data[[0,3]]),stats(data[[1,2]])
    return dict(rules=rules,**{network:net},forward=first,reverse=second,pooled=compare_cost(rules,net),
                all_pairs_within_budget=first['within_timing_budget'] and second['within_timing_budget'])


def design(project,groups,models,scan):
    check_lineage(groups,models)
    survey = json.loads(scan.read_bytes())
    seed, = survey['seeds']
    build = dict(native_build=live_build(project),source_sha256=fingerprint(project))
    if (survey['build']!=build['native_build'] or not source_bound(survey['revision'],build)
            or type(survey['days']) is not int or survey['days']<15):
        raise ValueError('incompatible timing survey')
    model = models/'tiny.pkml'
    if not isinstance(decode(model.read_bytes())[0],AccumulatorRelative):
        raise ValueError('expected PKML 3 Tiny')
    return dict(diagnostic_only=True,release_authorized=False,order=list(ORDER),seed=seed,
                days=survey['days']-5,model=digest(model),report=digest(models/'report.json'),
                scan=digest(scan),history=digest(scan.parent/str(seed)/'survey.log'),
                runner=digest(Path(__file__)),perf_driver=perf_identity(project),**build)


def run(godot,project,groups,models,scan,out):
    return run_block(godot,project,models/'tiny.pkml',scan,out,
                     lambda: design(project,groups,models,scan), 'tiny')


def run_block(godot,project,path,scan,out,freeze,network):
    plan = freeze()
    if network not in ('tiny','small') or plan['order']!=['rules',network,network,'rules']:
        raise ValueError('invalid crossover order')
    days,seed = plan['days'],plan['seed']
    text = (scan.parent/str(seed)/'survey.log').read_text(encoding='utf8',errors='replace')
    records = [json.loads(line[10:]) for line in text.splitlines() if line.startswith('AI_SURVEY=')]
    inputs = packets(seed,days+5,records)
    if 'SCRIPT ERROR:' in text or ', 0 failures' not in text or inputs!=json.loads(scan.read_bytes())['packets']:
        raise ValueError('changed or invalid survey')
    rules = [{k:str(v) for k,v in row.items() if k!='trace'} for row in records]
    out.mkdir(parents=True,exist_ok=False)
    atomic(out/'plan.json',plan)
    model = decode(path.read_bytes())
    times,history,trials = [],[],[]
    catalog = None
    for i,name in enumerate(plan['order']):
        folder = (out/f'{i}_{name}').resolve()
        folder.mkdir()
        mode = 'RULES' if name=='rules' else 'HYBRID'
        env = {k:v for k,v in os.environ.items() if not k.startswith(('PK_AI_','PK_COUNTRY_AI_'))}
        env.pop('PK_RUNTIME_WATERFALL_CSV',None)
        env.update(PK_AI_MODEL=str(path.resolve()),PK_AI_POLICY=mode,PK_COUNTRY_AI_MODE='ACTIVE')
        cmd = [godot,'--headless','--path',str(project),'--script','res://tests/game/country_ai_perf.gd',
               '--','economy_auto_pod=true',f'days={days}',f'seed={seed}','width=40','height=28',
               'speed=50','foreign_count=3','population_scale=0',f'label={name}',f'output_dir={folder}',
               'country_ai=ACTIVE']
        if plan!=freeze() or plan!=json.loads((out/'plan.json').read_bytes()):
            raise ValueError('changed timing protocol before run')
        with (folder/'stdout.log').open('wb') as f:
            subprocess.run(cmd,env=env,stdout=f,stderr=subprocess.STDOUT,check=True,timeout=600)
        if plan!=freeze() or plan!=json.loads((out/'plan.json').read_bytes()):
            raise ValueError('changed timing protocol')
        log = (folder/'stdout.log').read_text(encoding='utf8',errors='replace')
        check_run(log,name,days,seed)
        table = preferences(log)
        if catalog is not None and table!=catalog:
            raise ValueError('changed catalog')
        catalog = table
        stats,observed = read_trial(folder,days,mode,table,model[2],relative=True)
        if name=='rules':
            if observed!=rules:
                raise ValueError('divergent rules reference')
        else:
            checked = check_series(inputs,rules,rows(folder),table,mode,model)
            if checked['first_change'] is not None or observed!=rules:
                raise ValueError('different simulated workload')
            stats['checked'] = checked
        with (folder/'perf.csv').open(encoding='utf-8-sig') as f:
            times.append(commit_intervals(log,csv.DictReader(f),days))
        recording, = folder.glob('country_ai_record_*.csv')
        history.append(digest(recording))
        trials.append(dict(name=name,recording=history[-1],log=digest(folder/'stdout.log'),
                           intervals=digest(folder/'perf.csv'),**stats))
        atomic(out/'progress.json',dict(plan_sha256=digest(out/'plan.json'),trials=trials))
    atomic(out/'order.json',dict(**plan,trials=trials,**summarize(times,history,network)))


if __name__=='__main__':
    cli = argparse.ArgumentParser()
    for field in ('godot','project','groups','models','scan','out'):
        cli.add_argument(field,type=Path)
    run(**vars(cli.parse_args()))