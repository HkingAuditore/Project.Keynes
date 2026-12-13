"""Generate complete, paired PKSV interventions. Only the controller uses wall time."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor
from research_views import check_series
from feature_spec import SCHEMA
from content_identity import fingerprint, check_build

ROOT = Path(__file__).resolve().parents[2]


def split(seed):
    bucket = int(hashlib.sha256(str(seed).encode()).hexdigest(), 16) % 100
    return 'train' if bucket < 70 else 'validation' if bucket < 85 else 'test'


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def atomic(path, obj):
    tmp = path.with_suffix('.part')
    tmp.write_text(json.dumps(obj, separators=(',', ':'), allow_nan=False), encoding='utf8')
    tmp.replace(path)


def sample_log(log, checkpoint=None):
    text = log.read_text(encoding='utf8', errors='replace')
    if 'SCRIPT ERROR:' in text or ', 0 failures' not in text:
        raise ValueError(f'invalid run: {log}')
    rows = [json.loads(line[10:]) for line in text.splitlines() if line.startswith('AI_SAMPLE=')]
    if len(rows) != 3 or (checkpoint is not None and json.loads(checkpoint.read_text()) != rows):
        raise ValueError(f'missing samples or checkpoint differs from raw log: {log}')
    return rows


def parse_trace(trace):
    return _packet(trace,'branch3')


def parse_survey(trace):
    baseline,selected,actions=_packet(trace,'survey3')
    if baseline!=selected:
        raise ValueError('survey changed policy')
    return baseline,actions


def _packet(trace,expected):
    head, *blocks = trace.split(';')
    base, selected, best, margin, mode = head.split()
    rows = [list(map(int, b.split())) for b in blocks]
    if (mode != expected or not 1 <= len(rows) <= 16 or not 0 <= int(base) < len(rows)
            or not 0 <= int(selected) < len(rows) or best!=base or int(margin)!=0
            or any(len(r)!=164 or not 0<=r[0]<=6 or min(r[1:3]) < -1 or r[3]!=0
                   or not all(-32768 <= v <= 32767 for v in r[4:]) for r in rows)
            or rows[0][:3]!=[0,-1,-1] or int(base) not in (0,1)
            or any(r[4:124]!=rows[0][4:124] for r in rows)
            or any((r[0]==0)!=(i==0) or (r[0]==1)!=(i==int(base) and i!=0)
                   for i,r in enumerate(rows))):
        raise ValueError('invalid intervention trace')
    return int(base), int(selected), rows


def target_slot(day):
    # Normal difficulty: (day+slot)%5 == 0. The actual trace is checked too.
    slot = (-day) % 5
    if day < 2 or slot not in (1,2,3):
        raise ValueError(f'no foreign decision scheduled on day {day}')
    return slot


def check_origin(first, current):
    # These fields are sampled from committed state, before command submission.
    for key in ('slot','handle','population','personality','cash','territory','tax_paid',
                'household_income','expense','progress','completed','hungry_share_q16',
                'essentials_q16','satisfaction_q16','tax_income_bp','tax_consumption_bp',
                'tax_business_bp','subsidy','frontier','families'):
        if first[key] != current[key]:
            raise ValueError(f'intervention origin drift: {key}')


def check_reference(reference, row, baseline):
    if not reference or reference.get('trace')!='' or reference.get('day')!=row['day']:
        raise ValueError('missing continuous rules reference')
    check_origin(reference,row)
    if baseline and dict(row,trace='') != reference:
        raise ValueError('restored rules differ from continuous rules')


def publish_group(folder, group):
    # A valid hold-only decision is evidence about sampling, not a paired label.
    name = 'no_choice.json' if len(group['actions']) == 1 else 'group.json'
    other = 'group.json' if name == 'no_choice.json' else 'no_choice.json'
    if (folder/other).exists():
        raise ValueError('checkpoint changed candidate count')
    atomic(folder/name, group)


def planned_jobs(plan_path, survey_path, build):
    plan=json.loads(plan_path.read_text(encoding='utf8'))
    scan=json.loads(survey_path.read_text(encoding='utf8'))
    if (plan['survey_sha256']!=digest(survey_path) or plan['build']!=build or scan['build']!=build):
        raise ValueError('survey revision mismatch')
    if any(item.get('feature_schema')!=SCHEMA for item in scan['packets']):
        raise ValueError('obsolete survey features')
    lookup={(item['seed'],item['day']):item for item in scan['packets']}
    jobs={}
    if len(lookup)!=len(scan['packets']) or not plan['selected']:
        raise ValueError('empty plan or duplicate survey')
    for item in plan['selected']:
        key=item['seed'],item['day']
        target_slot(key[1])
        if (key in jobs or key not in lookup or split(key[0])!='train' or not 2<=item['arms']<=16
                or item['arms']!=len(lookup[key]['actions'])):
            raise ValueError('invalid planned intervention')
        jobs[key]=lookup[key]
    cost=sum(1+len(v['actions']) for v in jobs.values())
    if cost!=plan['planned_processes'] or cost>plan['process_budget']:
        raise ValueError('inconsistent plan cost')
    return jobs


def revision(project,build):
    check_build(project,build)
    driver=project/'tests/game'
    return ':'.join([build,digest(driver/'country_ai_branch.gd'),digest(driver/'starter_settlement_soak_test.gd'),
                     digest(driver/'country_ai_continuity.gd'),digest(project/'scripts/country/map_country_initializer.gd'),
                     'src1',fingerprint(project)])


def check_window(reference,arm):
    if len(reference)!=3 or len(arm)!=3 or any(dict(b,trace='')!=a for a,b in zip(reference,arm)):
        raise ValueError('restored RULES outcomes differ from continuous timeline')


def run(args, seed, day, deadline, surveyed=None):
    from continuity import read,proof,check_proof
    slot = target_slot(day)
    folder = args.out.resolve() / f'{seed}-{day}'
    folder.mkdir(parents=True, exist_ok=True)
    marker = folder / '.ai-experiment'
    if not marker.exists() and any(folder.iterdir()):
        raise ValueError('refusing non-experiment save directory')
    marker.touch()
    env = {k: v for k, v in os.environ.items() if not k.startswith(('PK_AI_', 'PK_COUNTRY_AI_'))}
    env.update(PK_AI_SLOT=str(slot), PK_SAVE_DIR=folder.as_posix(), PK_AI_DAY=str(day), PK_AI_SEED=str(seed),
               PK_COUNTRY_AI_MODE='ACTIVE',PK_AI_POLICY='RULES',PK_GOLDEN_DOMAINS='1',
               PK_AI_COMPARE_FROM=str(day),PK_AI_VERIFY_WINDOW='1')
    cmd = [args.godot, '--headless', '--path', str(args.project), '--script',
           'res://tests/game/country_ai_continuity.gd']

    def simulate(name):
        log = folder / (name+'.log')
        remaining = deadline-time.monotonic()
        if remaining < 1:
            raise TimeoutError(name)
        with log.open('wb') as f:
            subprocess.run(cmd, env=env, stdout=f, stderr=subprocess.STDOUT,
                           check=True, timeout=remaining)
        if capture_identity() != identity:
            raise ValueError('project changed during simulation')
        return sample_log(log)

    driver = args.project/'tests/game'
    def capture_identity():
        current = revision(args.project,args.build)
        if current != args.base_revision:
            raise ValueError('project differs from initial capture revision')
        if args.research:
            current += ':rv1:'+digest(driver/'country_ai_research_probe.gd')
        return current
    identity = capture_identity()
    save = folder / 'manual_3.pksv'
    manifest = folder / 'snapshot.json'
    if not manifest.exists():
        reference = simulate('save')
        if ([r['day'] for r in reference]!=[day,day+30,day+90] or
                any(r['slot']!=slot or r['commands_rejected'] or r['trace'] for r in reference)):
            raise ValueError('missing continuous rules reference')
        atomic(folder/'reference.json',reference)
        atomic(manifest, dict(hash=digest(save), seed=seed, day=day, schema=5, build=identity))
    meta = json.loads(manifest.read_text())
    if meta != dict(hash=digest(save), seed=seed, day=day, schema=5, build=identity):
        raise ValueError('incompatible checkpoint, use a new output directory')
    window = sample_log(folder/'save.log', folder/'reference.json')
    reference=window[0]
    continuous=read(folder/'save.log',day)
    env.update(PK_AI_BRANCH_DAY=str(day), PK_AI_BRANCH_SLOT=str(slot))
    if args.research:
        cmd[-1]='res://tests/game/country_ai_research_probe.gd'
        env['PK_AI_PROBE_HANDLE']=str(reference['handle'])
    arms, views = [], []
    for i in range(16):
        if i==2: # baseline index is always 0 or 1
            env.pop('PK_AI_COMPARE_FROM')
            env.pop('PK_GOLDEN_DOMAINS')
        path = folder / f'arm{i}.json'
        if path.exists():
            rows = sample_log(folder/f'arm{i}.log', path)
        else:
            env['PK_AI_BRANCH_ACTION'] = str(i)
            rows = simulate(f'arm{i}')
        if (digest(save) != meta['hash'] or [r['day'] for r in rows] != [day, day+30, day+90]
                or any(r['slot'] != slot or r['handle'] != rows[0]['handle'] or r['commands_rejected'] for r in rows)):
            raise ValueError(f'incomplete or rejected branch {path}')
        base, chosen, actions = parse_trace(rows[0]['trace'])
        if surveyed is not None and (surveyed['actions']!=actions or surveyed['baseline']!=base):
            raise ValueError(f'survey differs from restored packet: {seed} {day}')
        if i == 0:
            expected = actions
            baseline = base
        check_reference(reference,rows[0],i==base)
        if i==base:
            evidence=proof(continuous,read(folder/f'arm{i}.log',day),day)
            check_proof(evidence,day)
            check_window(window,rows)
        if i:
            check_origin(arms[0][0], rows[0])
        if chosen != i or expected != actions or base != baseline:
            raise ValueError('branch drift')
        if args.research:
            log = folder/f'arm{i}.log'
            series=[json.loads(line[12:]) for line in log.read_text(encoding='utf8',errors='replace').splitlines()
                    if line.startswith('AI_RESEARCH=')]
            views.append(check_series(series,day,reference['handle'],actions[i][1],actions[i][-1]))
        atomic(path, rows)
        arms.append(rows)
        print(seed, day, i+1, '/', len(actions), flush=True)
        if len(arms) == len(actions):
            group=dict(**meta,baseline=baseline,split=split(seed),actions=actions,arms=arms,
                       reference=reference,window=window,continuity=evidence)
            if args.research:
                group['research_views']=views
            if capture_identity() != identity:
                raise ValueError('project changed before group publication')
            publish_group(folder,group)
            return


def check_seeds(seeds, day, seen):
    if (not isinstance(seeds,list) or not seeds or type(day) is not int
            or any(type(s) is not int or s <= 0 or split(s) != 'validation' for s in seeds)
            or seeds != sorted(set(seeds)) or set(seeds) & seen):
        raise ValueError('expected unique, previously unseen validation seeds')
    target_slot(day)


def registered_tasks(path, expected, current):
    raw = path.read_bytes()
    if hashlib.sha256(raw).hexdigest() != expected.lower():
        raise ValueError('validation registration changed')
    spec = json.loads(raw)
    if not isinstance(spec,dict) or spec.get('build') != current:
        raise ValueError('validation revision mismatch before simulation')
    seeds, day = spec.get('seeds'), spec.get('day')
    check_seeds(seeds,day,set())
    if spec.get('release_authorized') is not False:
        raise ValueError('expected diagnostic validation protocol')
    return {(seed,day):None for seed in seeds}


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--godot', required=True)
    p.add_argument('--project', type=Path, default=ROOT/'Project/project-keynes')
    p.add_argument('--out', type=Path, required=True)
    p.add_argument('--build', required=True, help='content and binary revision identifier')
    source=p.add_mutually_exclusive_group(required=True)
    source.add_argument('--seeds', nargs='+', type=int)
    source.add_argument('--plan',type=Path)
    source.add_argument('--validation',nargs=2,metavar=('PROTOCOL','SHA256'))
    p.add_argument('--survey',type=Path)
    p.add_argument('--day', type=int, nargs='+')
    p.add_argument('--research',action='store_true',help='record post-commit technology vectors at every endpoint')
    p.add_argument('--workers', type=int, default=1)
    p.add_argument('--seconds', type=int, default=1080)
    args = p.parse_args()
    deadline = time.monotonic()+args.seconds
    args.base_revision = revision(args.project, args.build)
    if args.validation:
        if args.survey or args.day or args.research:
            p.error('--validation uses only registered windows and the original capture format')
        protocol, expected = args.validation
        tasks = registered_tasks(Path(protocol),expected,args.base_revision)
    elif args.plan:
        if not args.survey or args.day:
            p.error('--plan requires --survey instead of --day')
        tasks=planned_jobs(args.plan,args.survey,args.build)
        if json.loads(args.survey.read_text(encoding='utf8')).get('revision') != args.base_revision:
            raise ValueError('survey source revision differs from branch project')
    else:
        days=args.day or [34]
        if args.survey or len(set(args.seeds))!=len(args.seeds) or len(set(days))!=len(days):
            p.error('unique seeds and days required without --survey')
        for day in days:
            target_slot(day)
        tasks={(seed,day):None for day in days for seed in args.seeds}
    with ThreadPoolExecutor(args.workers) as pool:
        jobs = [pool.submit(run,args,seed,day,deadline,packet) for (seed,day),packet in tasks.items()]
        for job in jobs:
            job.result()


if __name__ == '__main__':
    main()
