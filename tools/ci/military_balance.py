"""Audit one military_balance_test.gd log. No simulation, writes or retries.

Money is integer ledger units. Tax is collected cash, not budget or treasury
change. National receipts on D settle D-1 posture. Campaign consumption is
physical units, not additional spending. This is a single seeded experiment.
"""
import argparse
import json
from pathlib import Path

ARMS = ("control", "offers", "open")
LAST, START = 365, 91
OFFERS = {151: 1, 154: 2}
NAMES = ("player", "north", "south")


def check(condition, message):
    if not condition:
        raise ValueError(message)


def natural(x):
    return type(x) is int and x >= 0


def read_log(lines):
    data = {arm: [] for arm in ARMS}
    done = False
    position = 0
    for raw in lines:
        line = raw.strip()
        if line.startswith(('SCRIPT ERROR:', 'ERROR:', '[FAIL]')):
            raise ValueError(line)
        if line.startswith('MILITARY_BALANCE_DONE='):
            check(not done and json.loads(line.split('=', 1)[1]) == {
                'arms': list(ARMS), 'seed': 20260727, 'days': LAST}, 'bad completion marker')
            done = True
        elif line.startswith('MILITARY_BALANCE='):
            row = json.loads(line.split('=', 1)[1])
            arm = row.pop('arm')
            check(not done and position < LAST * len(ARMS) and arm == ARMS[position // LAST]
                  and row['day'] == position % LAST + 1,
                  f'duplicate, late or missing publication: {arm} D{row["day"]}')
            data[arm].append(row)
            position += 1
    check(done and all(len(run) == LAST for run in data.values()), 'incomplete experiment')
    return data


def accounts(row, handles):
    day, nations, ledger = row['day'], row['countries'], row['ledger']
    check(len(nations) == 3 and [n['handle'] for n in nations] == handles, 'founder changed')
    for n in nations:
        check(n['land'] > 0 and type(n['cash']) is int, 'lost territory or invalid treasury')
        check(len(n['paid']) == 3 and all(map(natural, n['paid'])), 'invalid paid channels')
        check(all(natural(n[k]) for k in ('budget', 'target', 'heads', 'field', 'arrears',
                                         'recruits', 'discharges', 'contacts')), 'invalid force data')
    paid = [sum(n['paid'][i] for n in nations) for i in range(3)]
    if ledger == {'skip': True}:
        check(day == 1 and not any(paid) and all(not n['heads'] and not n['wars'] for n in nations),
              'invalid idle day')
    else:
        check(ledger['booked'] == paid and ledger['settled'] == [paid[0], sum(paid[1:])]
              and natural(ledger['casualties']), 'national / booked / settled mismatch')


def campaigns(arm, rows, handles):
    wars, previous, finals = {}, {}, {}
    shock = {}
    for row in rows:
        d = row['day']
        where = f'{arm} D{d}'
        accounts(row, handles)
        current, summaries = {}, {}
        for slot, n in enumerate(row['countries']):
            # military_core_campaign.cpp: integer remainders go to lower IDs.
            ids = sorted(w for w, sides in previous.items() if slot in sides)
            if ids:
                share, remainder = divmod(sum(n['paid']), len(ids))
                for i, w in enumerate(ids):
                    wars[w]['paid'][slot] += share + (i < remainder)
            for w, a, b, start in n['wars']:
                check(w > 0 and 0 <= a < 3 and 0 <= b < 3 and a != b and slot in (a, b), where)
                if w not in wars:
                    check(start == d, f'{where} late war')
                    wars[w] = dict(start=d, sides=[a, b], paid={a: 0, b: 0}, offer=None)
                rec = wars[w]
                seen = current.setdefault(w, [])
                check(rec['sides'] == [a, b] and rec['start'] == start and 'end' not in rec
                      and slot not in seen, f'{where} inconsistent war {w}')
                seen.append(slot)
            for result in n['closed']:
                w = result[0]
                key = (w, slot)
                check(w in wars and slot in wars[w]['sides'], f'{where} foreign campaign summary')
                check(key not in summaries and (key in finals or w in previous), f'{where} orphan summary')
                check(key not in finals or finals[key] == result, f'{where} rewritten summary')
                summaries[key] = result
        for w, seen in current.items():
            check(len(seen) == 2 and not any((w, i) in summaries for i in seen), f'{where} unilateral war')
        for w in previous.keys() - current.keys():
            rec = wars[w]
            rec.update(end=d, days=d - rec['start'], consumed={}, reported_losses={})
            for slot in previous[w]:
                key = (w, slot)
                check(key in summaries, f'{where} missing closure {key}')
                _, enemy, end, days, paid, used, lost = summaries[key]
                check(enemy in previous[w] and enemy != slot and end == d and days == rec['days']
                      and paid == rec['paid'][slot] and natural(used) and natural(lost),
                      f'{where} wrong duration, counterparty or expense {key}')
                finals[key] = summaries[key]
                rec['consumed'][slot] = used
                rec['reported_losses'][slot] = lost
        if arm != 'control' and d == START:
            shock = {wars[w]['sides'][1]: w for w in current
                     if wars[w]['start'] == d and wars[w]['sides'][0] == 0}
            check(set(shock) == {1, 2}, f'{where} missing intervention')
        expected = []
        if arm == 'offers' and d + 1 in OFFERS:
            w = shock[OFFERS[d + 1]]
            if w in current:
                expected.append(w)
                wars[w]['offer'] = d + 1
        check(row['offers'] == expected, f'{where} invalid peace intervention')
        previous = current
    for w, rec in wars.items():
        rec['right_censored'] = w in previous
        if w in previous:
            rec['observed_days'] = LAST + 1 - rec['start']
        rec['observed_paid'] = sum(rec['paid'].values())
        # No D366 receipt exists for the final active day. Do not price it as zero.
        rec['settled_days'] = LAST - rec['start'] if w in previous else rec['days']
        rec['paid_per_settled_day'] = (rec['observed_paid'] / rec['settled_days']
                                       if rec['settled_days'] else None)
        rec['origin'] = 'commanded' if w in shock.values() else 'uncommanded'
    return wars


def nation(rows, slot):
    history = [r['countries'][slot] for r in rows]
    before, last = history[START-2], history[-1]
    window = history[START-1:]
    # Same calendar cash window as the change in cumulative taxes and cash.
    channels = [sum(n['paid'][i] for n in window) for i in range(3)]
    paid = sum(channels)
    tax = last['tax'] - before['tax']
    check(natural(tax), 'negative cumulative tax delta')
    def first(field):
        return next((d for d, n in enumerate(history, 1) if n[field] > 0), None)
    flags = []
    if paid > tax:
        flags.append('paid_above_collected_tax')
    if any(n['arrears'] for n in window):
        flags.append('arrears_observed')
    if last['land'] < before['land']:
        flags.append('net_territory_loss')
    if slot and any(n['wars'] for n in window):
        if not any(n['budget'] and n['wars'] for n in window):
            flags.append('no_positive_wartime_ai_budget')
        if not any(n['field'] and n['wars'] for n in window):
            flags.append('no_wartime_field_force')
    return dict(flags=flags, initial_land=history[0]['land'], handle=last['handle'], min_land=min(n['land'] for n in history),
                final_land=last['land'], min_cash=min(n['cash'] for n in history),
                cash_change=last['cash'] - before['cash'], tax=tax, paid=paid,
                payroll=channels[0], procurement=channels[1], upkeep=channels[2],
                paid_tax_bp=paid * 10000 // tax if tax else None,
                arrears_days=sum(n['arrears'] > 0 for n in window),
                war_days=sum(bool(n['wars']) for n in window),
                combat_days=sum(n['contacts'] > 0 for n in window),
                first_budget=first('budget'), first_target=first('target'),
                first_recruit=first('recruits'), first_field=first('field'),
                peak_heads=max(n['heads'] for n in window), final_heads=last['heads'],
                field_days=sum(n['field'] > 0 for n in window),
                recruits=sum(n['recruits'] for n in window), discharges=sum(n['discharges'] for n in window))


def analyze(data):
    handles = [n['handle'] for n in data['control'][0]['countries']]
    check(len(set(handles)) == 3 and all(int(h) > 0 for h in handles), 'invalid founders')
    for arm in ARMS:
        check(len(data[arm]) == LAST and data[arm][:START-1] == data['control'][:START-1],
              f'{arm} unequal baseline')
    # D's accounts precede the request sealed for D+1. If the first war
    # already ended, keep comparing until an offer is actually submitted.
    # campaigns() independently validates every offer against the schedule.
    for offered, unattended in zip(data['offers'], data['open']):
        day = offered['day']
        check(offered['countries'] == unattended['countries'] and offered['ledger'] == unattended['ledger'],
              f'D{day} diverged before first effective offer')
        if offered['offers']:
            break
    result = {}
    for arm in ARMS:
        rows = data[arm]
        wars = campaigns(arm, rows, handles)
        countries = {name: nation(rows, i) for i, name in enumerate(NAMES)}
        check(countries['player']['paid'] > 0, 'no actual military payments')
        if arm != 'control':
            for name, stats in countries.items():
                base = result['control']['countries'][name]
                stats['delta_vs_control'] = {k: stats[k] - base[k] for k in (
                    'paid', 'cash_change', 'tax', 'war_days', 'field_days', 'final_land', 'final_heads')}
        result[arm] = dict(countries=countries, wars=wars,
                           settled_casualties=sum(r['ledger']['casualties'] for r in rows[START-1:]),
                           closed=sum(not w['right_censored'] for w in wars.values()),
                           censored=sum(w['right_censored'] for w in wars.values()))
    # Effect of withholding the offers, separate from the initial war shock.
    for name, stats in result['open']['countries'].items():
        offered = result['offers']['countries'][name]
        stats['delta_vs_offers'] = {k: stats[k] - offered[k] for k in stats['delta_vs_control']}
    return {'cash_window': [START, LAST], 'seed': 20260727, 'arms': result}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('log', type=Path)
    args = parser.parse_args()
    try:
        with args.log.open(encoding='utf-8-sig') as stream:
            report = analyze(read_log(stream))
        print(json.dumps(report, indent=2))
    except (ValueError, TypeError, KeyError, IndexError, OSError, AttributeError) as exc:
        parser.error(str(exc))


if __name__ == '__main__':
    main()
