"""Run many hands-off military worlds side by side and summarise them.

    python tools/ci/military_seed_sweep.py --godot GODOT --out DIR --seeds 1-12 --days 1095
    python tools/ci/military_seed_sweep.py --out DIR --read-only

Every run gets its own user directory. A log with an error or without its last
day is reported as invalid and never counted. The numbers describe balance;
nothing here is a pass or fail threshold.
"""
import argparse
import json
import os
import re
import statistics
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / 'Project/project-keynes'
TEST = 'res://tests/runtime/military_seed_sweep_test.gd'
TYPES = {40: 'declared', 41: 'ended', 43: 'captured', 44: 'destroyed', 45: 'annexed'}


def seeds_of(text):
    out = []
    for part in text.split(','):
        low, _, high = part.partition('-')
        out += range(int(low), int(high or low) + 1)
    return out


def run(args, seed):
    user = (args.out / f'user_{seed}').resolve()
    user.mkdir(parents=True, exist_ok=True)
    env = {**os.environ, 'APPDATA': str(user), 'XDG_DATA_HOME': str(user), 'PK_SWEEP_SEED': str(seed),
           'PK_SWEEP_DAYS': str(args.days), 'PK_SWEEP_COUNTRIES': str(args.countries), 'PK_SWEEP_TECHS': args.techs,
           'PK_SWEEP_ERA': str(args.era), 'PK_SWEEP_BORDER': '1' if args.border else ''}
    with open(args.out / f'seed_{seed}.log', 'wb') as log:
        subprocess.run([args.godot, '--headless', '--path', str(PROJECT), '-s', TEST],
                       stdout=log, stderr=subprocess.STDOUT, env=env, timeout=args.timeout, check=False)


def read(path):
    world = {'seed': int(re.search(r'seed_(\d+)', path.name)[1]), 'events': [], 'contacts': [], 'rows': [], 'errors': []}
    done = False
    for raw in path.read_text(encoding='utf-8', errors='replace').splitlines():
        line = raw.strip()
        name, _, body = line.partition('=')
        if name == 'SWEEP_EVENT': world['events'].append(json.loads(body))
        elif name == 'SWEEP_CONTACT': world['contacts'].append(json.loads(body))
        elif name == 'SWEEP_COUNTRY': world['rows'].append(json.loads(body))
        elif line.startswith(('SCRIPT ERROR:', 'ERROR:', '[FAIL]')): world['errors'].append(line[:160])
        elif re.search(r'checks, 0 unexpected failures', line): done = True
    world['valid'] = done and not world['errors'] and bool(world['rows'])
    return world


def summarise(world):
    last = max(r['day'] for r in world['rows'])
    first = {r['slot']: r for r in world['rows'] if r['day'] == 1}
    final = [r for r in world['rows'] if r['day'] == last]
    wars, captures, taken = {}, {}, []
    for e in world['events']:
        kind = TYPES[e['type']]
        if kind == 'declared': wars.setdefault(e['war'], {'start': e['day']})
        if kind == 'ended' and e['war'] in wars:
            wars[e['war']].update(end=e['day'], annex=e['i'][0] == 2, ceded=e['i'][1], paid=e['value'] != 0)
        if kind == 'captured': captures.setdefault((e['war'], e['cell']), []).append(e['day'])
    for c in world['contacts']:
        war, a, b = c['key'].split(':')[:3]
        days = [d for cell in (a, b) for d in captures.get((int(war), int(cell)), []) if c['end'] - 1 <= d <= c['end'] + 1]
        c['won'] = bool(days)
        if days: taken.append(max(1, days[0] - c['row'][3]))
    armed = {}
    for r in world['rows']: armed.setdefault(r['slot'], []).append(r)
    ready = [s for s, rows in armed.items() if any(r['heads'] for r in rows)]
    return {'seed': world['seed'], 'countries': len(final), 'armed': len(ready),
            'unarmed_now': sum(r['heads'] == 0 and r['land'] > 0 for r in final),
            'heads': sorted(r['heads'] for r in final), 'dead': sum(r['land'] == 0 for r in final),
            'land': [sum(r['land'] for r in first.values()), sum(r['land'] for r in final)],
            'cash_ratio': round(statistics.median(r['cash'] / max(1, first[r['slot']]['cash']) for r in final), 2),
            'broke': sum(r['cash'] <= 0 and r['land'] > 0 for r in final), 'wars': wars, 'contacts': len(world['contacts']),
            'captures': sum(map(len, captures.values())), 'taken': taken,
            'destroyed': sum(e['type'] == 44 for e in world['events'])}


def quantiles(values):
    if not values: return '-'
    v = sorted(values)
    return f"n={len(v)} p10={v[len(v) // 10]} p50={v[len(v) // 2]} p90={v[len(v) * 9 // 10]} max={v[-1]}"


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--godot'), p.add_argument('--out', type=Path, required=True)
    p.add_argument('--seeds', default='1-12'), p.add_argument('--days', type=int, default=1095)
    p.add_argument('--countries', type=int, default=20), p.add_argument('--techs', default='')
    p.add_argument('--era', type=int, default=0, help='grant every milestone up to this era on day 1')
    p.add_argument('--border', action='store_true', help='three countries sharing populated borders')
    p.add_argument('--jobs', type=int, default=6), p.add_argument('--timeout', type=int, default=3000)
    p.add_argument('--read-only', action='store_true')
    args = p.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    if not args.read_only:
        if not args.godot: p.error('--godot is required unless --read-only')
        with ThreadPoolExecutor(args.jobs) as pool: list(pool.map(lambda s: run(args, s), seeds_of(args.seeds)))
    worlds = [read(f) for f in sorted(args.out.glob('seed_*.log'), key=lambda f: int(f.stem[5:]))]
    results = []
    for w in worlds:
        if not w['valid']:
            print('INVALID', w['seed'], w['errors'][:2] or 'no final day')
            continue
        r = summarise(w)
        results.append(r)
        over = [x for x in r['wars'].values() if 'end' in x]
        print(f"seed {r['seed']}: armed {r['armed']}/{r['countries']} unarmed_now {r['unarmed_now']} dead {r['dead']} "
              f"land {r['land']} heads_p50 {r['heads'][len(r['heads']) // 2]} max {r['heads'][-1]} cash x{r['cash_ratio']} "
              f"broke {r['broke']} wars {len(r['wars'])} over {len(over)} contacts {r['contacts']} captures {r['captures']} "
              f"destroyed {r['destroyed']}")
    wars = [w for r in results for w in r['wars'].values()]
    over = [w for w in wars if 'end' in w]
    print('worlds', len(results), 'of', len(worlds), '| wars', len(wars), 'over', len(over))
    print('war days   ', quantiles([w['end'] - w['start'] for w in over]))
    print('peace      ', {'annex': sum(w['annex'] for w in over), 'ceded': sum(w['ceded'] > 0 and not w['annex'] for w in over),
                         'paid': sum(w['paid'] for w in over), 'white': sum(not (w['annex'] or w['ceded'] or w['paid']) for w in over)})
    print('days to take a cell', quantiles([d for r in results for d in r['taken']]))
    raise SystemExit(0 if worlds and len(results) == len(worlds) else 1)


if __name__ == '__main__':
    main()
