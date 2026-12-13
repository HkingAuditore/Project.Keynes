"""Verify committed domain weights, unmodified queue orders and all restored endpoints."""
import json
import sys
from pathlib import Path
from collect import atomic,digest,planned_jobs
from completion_data import verify_rows
from factorial import records
from lane_plan import plan
from research import measure
from research_views import check_series
from train import Q,lineage,paired_groups,utility


def weight_delta(base,selected,x):
    a,b = base['domain_weights_bp'],selected['domain_weights_bp']
    if (len(a)!=4 or len(b)!=4 or min(a+b)<0 or sum(a)!=10000 or sum(b)!=10000
            or [v*Q//10000 for v in a]!=list(x[75:79]) or [v*Q//10000 for v in b]!=list(x[125:129])):
        raise ValueError('weight proposal differs from published allocation')
    delta = [v-u for u,v in zip(a,b)]
    positive = [i for i,v in enumerate(delta) if v>0]
    if (len(positive)!=1 or any(v<0 and -v!=a[i]//4 for i,v in enumerate(delta))
            or any(v and (not a[i] or not x[71+i]) for i,v in enumerate(delta))):
        raise ValueError('wrong donor or recipient')
    return dict(delta_bp=delta,recipient=positive[0])


def read_views(folder,raw):
    result = []
    for i,a in enumerate(raw['actions']):
        log = (folder/f'arm{i}.log').read_text(encoding='utf8',errors='replace')
        rows = [json.loads(l[12:]) for l in log.splitlines() if l.startswith('AI_RESEARCH=')]
        result.append(check_series(rows,raw['day'],raw['reference']['handle'],a[1],a[-1]))
    if result!=raw['research_views']:
        raise ValueError('research snapshot differs from log')
    return result


def head_path(base,alt,domain):
    # Follow the same node even if the queue has moved on. The published
    # post-commit head is not necessarily the opening head on completion days.
    head = base[0]['heads'][domain]
    if head<0 or head!=alt[0]['heads'][domain]:
        return None
    result = []
    for a,b in zip(base,alt):
        states = [v['technology_states'][head] for v in (a,b)]
        values = [v['technology_progress'][head] for v in (a,b)]
        result.append(dict(day=a['day'],states=states,progress=values,
                           queued_progress_delta=values[1]-values[0] if states==[3,3] else None))
    return dict(technology=head,observations=result)


def report(root,old,project,sha):
    if old is None:
        from lane_long import design
        scan = root/'survey.json'
        rebuild = lambda:design(scan)
    else:
        scan = root/'scan/survey.json'
        rebuild = lambda:plan(old,scan)
    file,extra = root/'plan.json',root/'branches'
    spec = json.loads(file.read_bytes())
    if digest(file)!=sha or rebuild()!=spec:
        raise ValueError('research plan changed')
    jobs = planned_jobs(file,scan,spec['build'])
    revision = spec['revision']+':rv1:'+digest(project/'tests/game/country_ai_research_probe.gd')
    before = lineage(extra)
    wanted = {f'{s}-{d}' for s,d in jobs}
    if (set(before)!=wanted or {p.name for p in extra.iterdir() if p.is_dir()}!=wanted
            or any(not (extra/k/'.ai-experiment').is_file() for k in wanted)):
        raise ValueError('missing or extra live captures')
    parts = paired_groups(extra)
    if parts['test'] or parts['validation'] or {(g.seed,g.day) for g in parts['train']}!=set(jobs):
        raise ValueError('wrong training split')
    cases = []
    for g in parts['train']:
        folder = extra/f'{g.seed}-{g.day}'
        raw = json.loads((folder/'group.json').read_bytes())
        if raw['build']!=revision:
            raise ValueError('different probe revision')
        w, = [w for w in spec['selected'] if (w['seed'],w['day'])==(g.seed,g.day)]
        i = w['weight_arm']
        timeline = [v for v in records(scan,g.seed) if v['day'] in (g.day,g.day+30,g.day+90)]
        verify_rows(raw,jobs[g.seed,g.day],timeline)
        views = read_views(folder,raw)
        case = measure(g,raw['arms'],views)
        chosen, = [v for v in case['alternatives'] if v['operation']=='weights']
        if chosen['arm']!=i or raw['arms'][i][0]['research_share_bp']!=raw['arms'][0][0]['research_share_bp']:
            raise ValueError('changed funding or arm')
        case['allocation'] = weight_delta(views[0][0],views[i][0],g.x[i])
        case['recipient_head'] = head_path(views[0],views[i],case['allocation']['recipient'])
        case['observed_q12'] = utility(g.y*Q).tolist()
        # The command does not edit the queue. A completion during settlement
        # may nevertheless remove a head, so retain the observed queue delta.
        case['published_queue_same'] = [all(a[k]==b[k] for k in ('queue_offsets','queue_technology_indices'))
                                       for a,b in zip(views[0],views[i])]
        cases.append(case)
    if before!=lineage(extra) or digest(file)!=sha or rebuild()!=spec:
        raise ValueError('changed evidence')
    return dict(training_only=True,release_authorized=False,plan=sha,revision=revision,groups=before,cases=cases)


if __name__=='__main__':
    root,old,project,sha = sys.argv[1:]
    atomic(Path(root)/'allocation.json',report(Path(root),None if old=='--long' else Path(old),Path(project),sha))