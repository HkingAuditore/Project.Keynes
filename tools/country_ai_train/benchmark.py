"""Paired production-path smoke/soak. Never changes the shipped default."""
import argparse
import csv
from collections import Counter
import json
import os
from pathlib import Path
import subprocess
import numpy as np
from collect import ROOT, atomic, digest, revision
from trajectory_guard import check_driver, prepare, verify
from continuity import check_proof
from content_identity import fingerprint, source_bound, live_build
from scoring import preferences, weights, policy_score


PERF_FILES = ('country_ai_perf.gd', 'headless_perf_record.gd')


def perf_identity(project):
    return {name: digest(project/'tests/game'/name) for name in PERF_FILES}


def check_perf_identity(project, expected):
    if perf_identity(project) != expected:
        raise ValueError('performance driver changed during experiment')


def check_trace(trace, mode, profile=None, expected_margin=None, *, relative=False):
    head, *blocks = trace.split(';')
    base, chosen, best, margin, reason = head.split()
    base, chosen, best, margin = map(int, (base, chosen, best, margin))
    if reason in ('startup','missing'):
        if blocks or any((base,chosen,best,margin)):
            raise ValueError('invalid no-inference trace')
        return reason
    rows = [list(map(int, block.split())) for block in blocks]
    if (not 1 <= len(rows) <= 16 or not 0 <= margin <= 65535
            or any(not 0 <= i < len(rows) for i in (base,chosen,best))
            or any(len(r)!=36 or not 0<=r[0]<=6 or not all(-32768<=v<=32767 for v in r[4:]) for r in rows)
            or rows[0][0]!=0):
        raise ValueError('invalid prediction trace')
    if relative and (rows[0][:3]!=[0,-1,-1] or any(rows[0][3:])):
        raise ValueError('nonzero or malformed hold prediction')
    if expected_margin is not None and margin!=expected_margin:
        raise ValueError('model risk threshold mismatch')
    if profile is not None and any(policy_score(r[4:],profile)!=r[3] for r in rows):
        raise ValueError('trace score disagrees with integer policy')
    winner = min(range(len(rows)), key=lambda i: (-rows[i][3], *rows[i][:3]))
    if best != winner:
        raise ValueError('incorrect ranking')
    improves = rows[best][3] - rows[base][3] > margin
    if (mode not in ('SHADOW','HYBRID') or reason not in ('unsupported', mode.lower() if improves else 'margin')
            or chosen != (best if reason=='hybrid' else base)):
        raise ValueError('invalid selection or fallback')
    return reason


def decision_gaps(checked):
    # Only include genuinely executable choices inside the trained range.
    gaps=[]
    eligible=0
    for reason,trace in checked:
        if reason in ('missing','startup','unsupported'):
            continue
        head,*blocks=trace.split(';')
        if len(blocks)<2:
            continue
        baseline,_,best,margin=map(int,head.split()[:4])
        gain=int(blocks[best].split()[3])-int(blocks[baseline].split()[3])
        gaps.append(gain)
        eligible+=gain>margin
    return dict(supported_choices=len(gaps),positive=sum(v>0 for v in gaps),above_margin=eligible,
                peak_q12=max(gaps,default=None),median_q12=float(np.median(gaps)) if gaps else None)


def commit_intervals(log, rows, days):
    # The first measured interval begins at the last warm-up commit, not at
    # the first foreground observation. Keep all stalls, including day 6.
    auth, = [line for line in log.splitlines() if line.startswith('[headless-perf/auth] ')]
    clock, = [t for t in auth.split() if t.startswith('commit_us=')]
    start, end = map(int, clock.partition('=')[2].split('..'))
    previous = start
    times = []
    for day, row in enumerate(rows, 6):
        if int(row['runtime_graph_simulation_committed_day']) != day:
            raise ValueError('missing or reordered commit day')
        stamp = int(row['commit_produced_at_us'])
        elapsed = float(row['commit_interval_ms'])
        if stamp < previous or elapsed != (stamp-previous)/1000:
            raise ValueError('interval disagrees with authoritative commit timestamps')
        times.append(elapsed)
        previous = stamp
    if (len(times) != days or not times or not np.isfinite(times).all() or min(times) < 0
            or start <= 0 or end <= start or previous != end):
        raise ValueError('invalid commit series')
    return times


def throughput(log, days):
    # A flagged failure may be inspected but may not be counted as a trial.
    # Use exact microseconds for the 50 d/s threshold, not the rounded display.
    auth, = [line for line in log.splitlines() if line.startswith('[headless-perf/auth] ')]
    fields = {}
    for token in auth.split()[1:]:
        key, sep, value = token.partition('=')
        if not sep or key in fields:
            raise ValueError('invalid throughput field')
        fields[key] = value
    expected = dict(warmup_days=5, measured_days=days, committed_days=days, observed=days+5)
    if days<=0 or any(fields.get(k)!=str(v) for k,v in expected.items()):
        raise ValueError('incomplete throughput window')
    start, end = map(int,fields.get('commit_us','').split('..'))
    if start<=0 or end<=start:
        raise ValueError('invalid throughput clock')
    elapsed = end-start
    ok = days*1000000 >= 50*elapsed
    rate = days*1000000/elapsed
    reported = float(fields.get('authoritative_days_per_second',''))
    if (not np.isfinite(reported) or abs(rate-reported)>0.000000501
            or fields.get('checkpoint_ok')!=str(ok).lower()):
        raise ValueError('throughput disagrees with commit timestamps')
    return dict(checkpoint_ok=ok, authoritative_days_per_second=rate, elapsed_us=elapsed)


def read_trial(folder, days, mode, table, expected_margin=None, *, relative=False):
    log = (folder/'stdout.log').read_text(encoding='utf8', errors='replace')
    with (folder/'perf.csv').open(encoding='utf-8-sig') as f:
        times = commit_intervals(log, csv.DictReader(f), days)
    if not throughput(log,days)['checkpoint_ok']:
        raise ValueError('failed throughput checkpoint')
    files = list(folder.glob('country_ai_record_*.csv'))
    if len(files)!=1:
        raise ValueError('expected one country recording')
    traces,records,checked = Counter(),[],[]
    with files[0].open(encoding='utf-8-sig') as f:
        for row in csv.DictReader(f):
            trace = row.pop('trace')
            if mode != 'RULES':
                profile = weights(table,row['personality'],row['agenda'])
                reason=check_trace(trace,mode,profile,expected_margin,relative=relative)
                traces[reason]+=1
                checked.append((reason,trace))
            elif trace:
                raise ValueError('unexpected inference in rules trial')
            if int(row['commands_rejected']):
                raise ValueError('rejected command')
            records.append(row)
    if not records:
        raise ValueError('empty country recording')
    return dict(mean_ms=float(np.mean(times)),p95_ms=float(np.percentile(times,95)),
                traces=dict(traces),records=len(records),gaps=decision_gaps(checked)),records


def check_run(text, name, days, seed):
    prefix = '[headless-perf/result] '
    results = [line for line in text.splitlines() if line.startswith(prefix)]
    if 'SCRIPT ERROR:' in text or len(results)!=1:
        raise ValueError('missing or ambiguous simulation result')
    auth = [line for line in text.splitlines() if line.startswith('[headless-perf/auth] ')]
    if len(auth)!=1:
        raise ValueError('missing or ambiguous throughput checkpoint')
    required = ['warmup_days=5', f'measured_days={days}', f'committed_days={days}',
                f'observed={days+5}', 'checkpoint_ok=true']
    for field in required:
        if [t for t in auth[0].split() if t.startswith(field.split('=')[0]+'=')] != [field]:
            raise ValueError('invalid throughput checkpoint: '+field)
    annual = [l for l in text.splitlines() if l.startswith('[headless-perf/annual] ')]
    if annual != [f'[headless-perf/annual] day={365*i} id={i}' for i in range(1,(days+5)//365+1)]:
        raise ValueError('missing, late or duplicate annual acknowledgment')
    fields = {}
    for token in results[0][len(prefix):].split():
        key, sep, value = token.partition('=')
        if not sep:
            continue
        if key in fields:
            raise ValueError('duplicate simulation result field: '+key)
        fields[key] = value
    expected = dict(label=name,days=str(days),seed=str(seed),map='40x28',foreign_count='3',
                    population_scale='0',formal_start='true',saved_setup='false',trade_scenario='false',
                    economy_configured='true',ledger_failures='0',fatal='false',population_error='0',
                    goods_error='0',money_error='0')
    for key,value in expected.items():
        if fields.get(key)!=value:
            raise ValueError(f'{key}: expected {value}, got {fields.get(key)}')


def check_origins(directory, seed, rows):
    # Headless CSV uses strings. Compare the full pre-intervention RULES row,
    # not alternative policy traces, to the original uninterrupted save run.
    index = {(int(r['day']),int(r['slot'])):r for r in rows}
    if len(index)!=len(rows):
        raise ValueError('duplicate country decision')
    checked = []
    for path in sorted(directory.glob('*/group.json')):
        group = json.loads(path.read_text())
        if group['seed']!=seed:
            continue
        if group['schema']!=5 or not group.get('reference'):
            raise ValueError('no continuous reference')
        day=group['day']
        check_proof(group.get('continuity'),day)
        window=group.get('window',[])
        if ([r['day'] for r in window]!=[day,day+30,day+90] or window[0]!=group['reference']):
            raise ValueError('invalid continuous reference window')
        for ref in window:
            key=(ref['day'],ref['slot'])
            if ref['day']>day and ref['day']>max((d for d,_ in index),default=0):
                continue  # benchmark may stop before this outcome
            expected = {k:str(v) for k,v in ref.items() if k!='trace'}
            if index.get(key)!=expected:
                raise ValueError(f'paired world differs from RULES reference: {seed} {key}')
        checked.append(group['day'])
    if not checked:
        raise ValueError(f'no reference for seed {seed}')
    return checked


def compare_cost(rules, other):
    if not all(np.isfinite(t[key]) and t[key]>0 for t in (rules,other) for key in ('mean_ms','p95_ms')):
        raise ValueError('invalid timing summary')
    mean = other['mean_ms']/rules['mean_ms']
    p95 = other['p95_ms']/rules['p95_ms']
    return dict(mean_change_pct=100*(mean-1),p95_change_pct=100*(p95-1),
                within_timing_budget=bool(mean<=1.05 and p95<=1.10))


def run(args):
    seeds = args.seeds
    if len(set(seeds))!=len(seeds) or args.days<10:
        raise ValueError('unique seeds and >=10 days required')
    args.out.mkdir(parents=True, exist_ok=False)
    locked = {path:digest(path) for path in (args.models/(n+'.pkml') for n in ('linear','tiny','small'))}
    source = fingerprint(args.project)
    native = live_build(args.project)
    driver = revision(args.project,native)
    source_bound(driver,dict(source_sha256=source,native_build=native))
    if args.groups is not None:
        probe = digest(args.project/'tests/game/country_ai_research_probe.gd')
        for path in args.groups.glob('*/group.json'):
            build = json.loads(path.read_text())['build']
            source_bound(build, dict(source_sha256=source,native_build=native))
            check_driver(build,driver,probe)
    report = dict(days=args.days, driver=driver, perf_driver=perf_identity(args.project), trials=[], release_authorized=False, source_sha256=source, native_build=native,
                  waterfall=bool(args.waterfall))
    if args.survey is not None:
        report['survey'] = prepare(args.survey,seeds,report)
    for seed in seeds:
        trial = dict(seed=seed)
        for name,mode in [('rules','RULES'),('shadow','SHADOW'),('linear','HYBRID'),('tiny','HYBRID'),('small','HYBRID')]:
            folder = (args.out/str(seed)/name).resolve()
            folder.mkdir(parents=True)
            env = {k:v for k,v in os.environ.items() if not k.startswith(('PK_AI_','PK_COUNTRY_AI_'))}
            env.pop('PK_RUNTIME_WATERFALL_CSV', None)
            if args.waterfall:
                env['PK_RUNTIME_WATERFALL_CSV'] = str(folder/'waterfall.csv')
            model = args.models/('tiny.pkml' if name in ('rules','shadow') else name+'.pkml')
            if digest(model)!=locked[model]:
                raise ValueError('model changed before trial')
            env.update(PK_AI_MODEL=str(model.resolve()),PK_AI_POLICY=mode,PK_COUNTRY_AI_MODE='ACTIVE')
            cmd = [args.godot,'--headless','--path',str(args.project),'--script',
                   'res://tests/game/country_ai_perf.gd','--','economy_auto_pod=true',f'days={args.days}',
                   f'seed={seed}','width=40','height=28','speed=50','foreign_count=3',
                   'population_scale=0',f'label={name}',f'output_dir={folder}','country_ai=ACTIVE']
            check_perf_identity(args.project, report['perf_driver'])
            with (folder/'stdout.log').open('wb') as f:
                subprocess.run(cmd,env=env,stdout=f,stderr=subprocess.STDOUT,check=True,timeout=args.timeout)
            check_perf_identity(args.project, report['perf_driver'])
            if revision(args.project,native)!=driver:
                raise ValueError('experiment control driver changed during trial')
            text=(folder/'stdout.log').read_text(encoding='utf8',errors='replace')
            check_run(text,name,args.days,seed)
            table=preferences(text)
            if name=='rules':
                trial['preferences']=table
            elif table!=trial['preferences']:
                raise ValueError('paired preferences differ')
            data = model.read_bytes()
            if digest(model)!=locked[model]:
                raise ValueError('model changed during trial')
            margin = None if mode=='RULES' else int.from_bytes(data[16:20],'little')
            relative = mode!='RULES' and int.from_bytes(data[4:8],'little') in (2,3,4)
            trial[name],rows=read_trial(folder,args.days,mode,table,margin,relative=relative)
            if name=='rules':
                baseline=rows
                if args.survey is not None:
                    trial['verified_decisions']=verify(args.survey,report['survey'],seed,baseline)
                if args.groups is not None:
                    trial['verified_origins']=check_origins(args.groups,seed,baseline)
            else:
                trial[name]['model']=locked[model]
                trial[name].update(compare_cost(trial['rules'],trial[name]))
                counts=trial[name]['traces']
                evaluated=sum(counts.get(k,0) for k in ('unsupported','margin','shadow','hybrid'))
                trial[name].update(evaluated=evaluated, supported=evaluated-counts.get('unsupported',0),
                                   switched=counts.get('hybrid',0))
                if not evaluated or (not counts.get('hybrid',0) and rows!=baseline):
                    raise ValueError(f'missing inference or drift without a policy change: {folder}')
                trial[name]['same_as_rules']=rows==baseline
        report['trials'].append(trial)
        atomic(args.out/'paired.json',report)
    return report


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--godot',required=True)
    p.add_argument('--project',type=Path,default=ROOT/'Project/project-keynes')
    p.add_argument('--models',type=Path,required=True)
    p.add_argument('--survey',type=Path,help='require all surveyed RULES decisions before policy trials')
    p.add_argument('--groups',type=Path,help='verify RULES against the matching saved experiment worlds')
    p.add_argument('--out',type=Path,required=True)
    p.add_argument('--seeds',type=int,nargs='+',required=True)
    p.add_argument('--days',type=int,default=365)
    p.add_argument('--timeout',type=int,default=600)
    p.add_argument('--waterfall', action='store_true', help='instrumented only; not a release timing run')
    print(json.dumps(run(p.parse_args()),indent=2))
