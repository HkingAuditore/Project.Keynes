"""Join worker waterfall attempts to all measured commits, including slow days."""
import argparse
import csv
import math
from pathlib import Path
from statistics import fmean
from benchmark import commit_intervals, throughput
from collect import atomic, digest, target_slot
from audit import rows


SEGMENTS = tuple(('build_plan pre_setup climate_compute d.input_capture d.climate d.country '
                  'd.trigger_input d.ideology d.effect d.modifier d.gameplay_effect d.economy '
                  'd.events d.visual d.commit econ.formulas econ.mirror_capture econ.mirror_publish '
                  'econ.pod_hash econ.snapshot econ.commands post_loop w.receipts w.retry '
                  'w.climate_writeback w.publish_day').split())
FIELDS = ('day','attempt','committed','mask',*SEGMENTS,'total','residual')


def aggregate(records, intervals, decisions):
    day, attempt, count = 1, 0, 0
    samples = []
    totals = dict.fromkeys((*SEGMENTS,'total','residual'), 0.)
    for row in records:
        if set(row) != set(FIELDS) or None in row.values():
            raise ValueError('malformed waterfall record')
        committed = int(row['committed'])
        if (int(row['day']) != day or int(row['attempt']) != attempt or committed not in (0,1)
                or day > len(intervals)+5 or not 0 <= int(row['mask']) <= 0xffffffff):
            raise ValueError('missing or reordered worker attempt')
        values = {k:float(row[k]) for k in totals}
        # Each segment, total and residual is independently printed to 4 decimals.
        if (any(not math.isfinite(v) or v < 0 for v in values.values()) or
                abs(sum(values[k] for k in SEGMENTS)+values['residual']-values['total'])
                > (len(SEGMENTS)+2)*.00005 + 1e-9):
            raise ValueError('invalid worker durations')
        for key, value in values.items():
            totals[key] += value
        attempt += 1
        if committed:
            if day > 5:
                count += attempt
                samples.append((day, attempt, totals))
            day += 1
            attempt = 0
            totals = dict.fromkeys(totals, 0.)
    if not intervals or attempt or len(samples) != len(intervals):
        raise ValueError('incomplete waterfall timeline')
    def describe(item):
        day, attempts, costs = item
        peak = max(SEGMENTS, key=costs.get)
        return dict(day=day, attempts=attempts, decision=day in decisions,
                    interval_ms=intervals[day-6], worker_ms=costs['total'],
                    country_ms=costs['d.country'], largest=peak, largest_ms=costs[peak])
    by_due = {}
    for flag, label in ((False, 'not_due'), (True, 'due')):
        values = [costs['d.country'] for d, _, costs in samples if (d in decisions)==flag]
        by_due[label] = dict(days=len(values), mean_ms=fmean(values) if values else None)
    # Stage tails use nearest rank on all days, including zeros. They are
    # diagnostic only; the paired gate still uses interpolated commit P95.
    def stage(key):
        times = [costs[key] for _,_,costs in samples]
        peak = max(times)
        return dict(total_ms=math.fsum(times), peak_ms=peak,
                    peak_day=times.index(peak)+6 if peak else None,
                    p95_ms=sorted(times)[math.ceil(.95*len(times))-1])
    return dict(measured_attempts=count, measured_days=len(intervals), country=by_due,
                stage_costs={key:stage(key) for key in totals}, p95_method='nearest_rank',
                mean_ms={k:fmean(costs[k] for _,_,costs in samples) for k in totals},
                slowest=[describe(item) for item in sorted(samples,key=lambda a:-intervals[a[0]-6])[:8]])


def interval_groups(history, intervals):
    # Only for the three-foreign-country benchmark. Do not infer a non-thinking
    # day from a missing CSV row, or omit stalls on days without a decision.
    expected = [(1,s) for s in (1,2,3)] + [(d,target_slot(d)) for d in range(2,len(intervals)+6)
                                           if d%5 in (2,3,4)]
    if (not intervals or any(not math.isfinite(t) or t<0 for t in intervals) or
            [(int(r['day']),int(r['slot'])) for r in history]!=expected):
        raise ValueError('missing or reordered foreign decision history')
    handles = {int(r['slot']):int(r['handle']) for r in history[:3]}
    if (len(set(handles.values()))!=3 or min(handles.values())<=0 or
            any(int(r['handle'])!=handles[int(r['slot'])] for r in history)):
        raise ValueError('changed country identity')
    due = {d for d,_ in expected}
    samples = [dict(day=d,decision=d in due,interval_ms=t) for d,t in enumerate(intervals,6)]
    result = dict(slowest=sorted(samples,key=lambda r:-r['interval_ms'])[:10])
    for key,flag in [('decision',True),('no_decision',False)]:
        times = [s['interval_ms'] for s in samples if s['decision']==flag]
        result[key] = dict(days=len(times),total_ms=math.fsum(times),mean_ms=fmean(times) if times else None)
    return result


def inspect(folder, days, *, intervals_only=False):
    log = (folder/'stdout.log').read_text(encoding='utf8', errors='replace')
    with (folder/'perf.csv').open(encoding='utf-8-sig',newline='') as f:
        intervals = commit_intervals(log, csv.DictReader(f), days)
    history = rows(folder)
    recording, = folder.glob('country_ai_record_*.csv')
    metadata = dict(diagnostic_only=True,release_authorized=False,**throughput(log,days),
                    inputs={p.name:digest(p) for p in (folder/'stdout.log',folder/'perf.csv',recording)})
    groups = interval_groups(history,intervals)
    if intervals_only:
        return dict(**metadata, **groups)
    decisions = {int(row['day']) for row in history}
    path = folder/'waterfall.csv'
    with path.open(encoding='utf8',newline='') as f:
        records = csv.DictReader(f)
        if tuple(records.fieldnames or ()) != FIELDS:
            raise ValueError('worker timing schema changed')
        stats = aggregate(records, intervals, decisions)
    return dict(**metadata, waterfall_sha256=digest(path), **stats)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('folder', type=Path)
    parser.add_argument('--days', type=int, required=True)
    parser.add_argument('--intervals-only', action='store_true', help='unfiltered diagnostic; never certifies a run')
    args = parser.parse_args()
    path = 'interval_groups.json' if args.intervals_only else 'day_cost.json'
    atomic(args.folder/path, inspect(args.folder,args.days,intervals_only=args.intervals_only))