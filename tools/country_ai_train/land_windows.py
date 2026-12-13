"""Locate real expansion and reinforcement choices without relaxing native eligibility."""
import argparse
import json
from pathlib import Path
from collect import atomic, digest, split
from survey import packets


def describe(seed, days, records, expected):
    if split(seed) != 'train' or packets(seed, days, records) != expected:
        raise ValueError('training survey differs from logs')
    by_day = {r['day']: r for r in records if r['day'] > 1}
    choices = []
    pops = []
    for packet in expected:
        day = packet['day']
        pops.append(by_day[day]['population'])
        actions = packet['actions']
        expand, reinforce = set(), set()
        for row in actions:
            if row[2] >= 0:
                (reinforce if row[4 + 139] else expand).add(row[2])
        if expand & reinforce:
            raise ValueError('inconsistent territory status')
        if expand or reinforce:
            choices.append(dict(seed=seed, day=day, arms=len(actions), expand=len(expand),
                                reinforce=len(reinforce)))
    return dict(seed=seed, decisions=len(pops), minimum_population=min(pops),
                maximum_population=max(pops), choices=choices)


def report(survey, budget):
    data = json.loads(survey.read_text(encoding='utf8'))
    if (not data['seeds'] or sorted({p['seed'] for p in data['packets']}) != data['seeds'] or
            any(split(seed) != 'train' for seed in data['seeds']) or budget < 3):
        raise ValueError('invalid training seeds or process budget')
    stats, selected = [], []
    left = budget
    for seed in data['seeds']:
        path = survey.parent / str(seed) / 'survey.log'
        text = path.read_text(encoding='utf8', errors='replace')
        if 'SCRIPT ERROR:' in text or ', 0 failures' not in text:
            raise ValueError('invalid survey log')
        records = [json.loads(l[10:]) for l in text.splitlines() if l.startswith('AI_SURVEY=')]
        expected = [p for p in data['packets'] if p['seed'] == seed]
        stats.append(describe(seed, data['days'], records, expected))
    # Round robin by world. Prefer multiple distinct targets, then earlier dates.
    queues = [sorted((p for p in row['choices'] if p['day'] + 90 <= data['days']),
                     key=lambda p: (-(p['expand'] + p['reinforce']), p['day']))
              for row in stats]
    for i in range(max(map(len, queues))):
        for queue in queues:
            if i < len(queue) and queue[i]['arms'] + 1 <= left:
                selected.append(queue[i])
                left -= queue[i]['arms'] + 1
    return dict(training_only=True, release_authorized=False, build=data['build'],
                survey_sha256=digest(survey), worlds=stats, process_budget=budget,
                planned_processes=budget-left, selected=selected)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('survey', type=Path)
    parser.add_argument('out', type=Path)
    parser.add_argument('--budget', type=int, required=True)
    args = parser.parse_args()
    atomic(args.out, report(args.survey, args.budget))