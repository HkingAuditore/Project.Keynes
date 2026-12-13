"""Locate interventions in verified, unchanged SHADOW timelines, never in test worlds."""
import argparse
import csv
import json
from pathlib import Path
from benchmark import check_run, read_trial
from collect import atomic, digest, split, target_slot
from scoring import preferences


def opportunities(records):
    slots = {}
    days = {}
    seen = set()
    progress = {}
    active_research_days = []
    for row in records:
        day, slot = int(row['day']), int(row['slot'])
        if (day, slot) in seen:
            raise ValueError('duplicate decision')
        seen.add((day, slot))
        _, *blocks = row['trace'].split(';')
        if not blocks:
            continue
        if slot != target_slot(day):
            raise ValueError('unexpected decision schedule')
        stats = slots.setdefault(slot, dict(decisions=0, hold_only=0, peak_population=0,
                                            peak_completed=-1, peak_territory=0))
        stats['decisions'] += 1
        for key in ('population', 'completed', 'territory'):
            stats['peak_'+key] = max(stats['peak_'+key], int(row[key]))
        # Look backward only. An opening grant spent before the first
        # observation must not be mistaken for sustained research supply.
        current = int(row['progress'])
        prior = progress.get((day-30,slot),-1)
        progress[day,slot] = current
        if len(blocks) == 1:
            stats['hold_only'] += 1
            continue
        actions = [tuple(map(int, b.split()[:3])) for b in blocks]
        # A land or research choice can be part of the baseline package only.
        kinds = {a[0] for a in actions}
        tags = [tag for k,tag in ((2,'tax'),(3,'subsidy'),(4,'research'),(5,'land'),(6,'combined')) if k in kinds]
        if 4 in kinds and 0 <= prior < current:
            active_research_days.append(day)
        if any(t >= 0 for _,t,_ in actions):
            tags.append('tech_target')
        if any(c >= 0 for _,_,c in actions):
            tags.append('land_target')
        for tag in tags or ['baseline_only']:
            days.setdefault(tag, []).append(day)
    if set(slots) != {1,2,3}:
        raise ValueError('incomplete foreign country observations')
    return dict(countries=slots, candidate_days=days, research_with_recent_progress=active_research_days)


def discover(root, model, seed, days):
    if split(seed) != 'train':
        raise ValueError('discovery restricted to training worlds')
    report = json.loads((root/'paired.json').read_text())
    trials = [t for t in report['trials'] if t['seed'] == seed]
    if len(trials) != 1 or report['days'] != days or trials[0]['shadow']['model'] != digest(model):
        raise ValueError('mismatched paired world or model')
    for name in ('rules', 'shadow'):
        folder = root / str(seed) / name
        text = (folder/'stdout.log').read_text(encoding='utf8', errors='replace')
        check_run(text, name, days, seed)
        table = preferences(text)
        data = model.read_bytes()
        margin = None if name == 'rules' else int.from_bytes(data[16:20], 'little')
        relative = name!='rules' and int.from_bytes(data[4:8], 'little') in (2,3,4)
        _, rows = read_trial(folder, days, name.upper(), table, margin, relative=relative)
        if name == 'rules':
            reference, biases = rows, table
        elif rows != reference or table != biases:
            raise ValueError('shadow drift')
    with next(folder.glob('country_ai_record_*.csv')).open(encoding='utf-8-sig') as f:
        return dict(seed=seed, days=days, **opportunities(csv.DictReader(f)))


if __name__ == '__main__':
    p = argparse.ArgumentParser()
    p.add_argument('paired', type=Path)
    p.add_argument('--model', type=Path, required=True)
    p.add_argument('--seed', type=int, required=True)
    p.add_argument('--days', type=int, default=365)
    args = p.parse_args()
    report = discover(args.paired, args.model, args.seed, args.days)
    atomic(args.paired/str(args.seed)/'opportunities.json', report)
