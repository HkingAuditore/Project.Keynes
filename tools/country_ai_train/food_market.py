"""Training-only food supply probe, using previous committed views, not outcome days."""
import argparse
from pathlib import Path
from collect import ROOT,atomic
from producer import replay_logs
from survey import packets

DRIVER=Path('tests/game/country_ai_food_probe.gd')
Q=4096
MARKET=('stock','offered_supply_ema','demand_ema','realized_withdrawal_ema','price',
        'equivalent','market_cell_count','shortage_q16')
FARM=('units','suspended_units','jobs_required','jobs_filled','capacity_q16','utilization_q16',
      'producer_support_per_day')


def ratio(num,den):
    if not den:
        return None
    return min(32767,num*Q//den)


def validate(rows,fields):
    seen=set()
    for row in rows:
        if (not isinstance(row['id'],str) or not row['id'] or row['id'] in seen
                or any(type(row[k])!=int or row[k]<0 for k in fields)):
            raise ValueError('duplicate ID or invalid food quantity')
        seen.add(row['id'])


def extract(sample,x):
    markets,farms=sample['markets'],sample['farms']
    validate(markets,MARKET)
    validate(farms,FARM)
    if (any(not 1<=r['equivalent']<=4*65536 or not r['market_cell_count'] or r['shortage_q16']>65536
            for r in markets) or any(r['suspended_units']>r['units'] or r['capacity_q16']>65536 or r['utilization_q16']>65536 for r in farms)):
        raise ValueError('invalid market or producer')
    # Use Q16 food equivalents throughout. The domestic offered quantity
    # is not the same as all supplies potentially reachable through trade.
    def qty(field):
        return sum(r[field]*r['equivalent'] for r in markets)
    demand=qty('demand_ema')
    short=sum(r['shortage_q16']*r['demand_ema']*r['equivalent'] for r in markets)
    cost=sum(r['price']*r['demand_ema'] for r in markets)
    # Relative price of one demand-weighted equivalent, NOT the price of
    # a complete daily basket. x[32] = daily income/person/100000 in Q12.
    priced=all(r['price'] or not r['demand_ema'] for r in markets)
    income=x[32]
    units=sum(r['units'] for r in farms)
    jobs=sum(r['jobs_required'] for r in farms)
    return dict(stock_30=ratio(qty('stock'),30*demand),offered=ratio(qty('offered_supply_ema'),demand),
                withdrawal=ratio(qty('realized_withdrawal_ema'),demand),shortage=ratio(short,65536*demand),
                price_income=ratio(cost*65536*Q,demand*income*100000) if income>0 and priced else None,
                staffing=ratio(sum(r['jobs_filled'] for r in farms),jobs),
                suspended=ratio(sum(r['suspended_units'] for r in farms),units),
                utilization=ratio(sum(r['units']*r['utilization_q16'] for r in farms),65536*units),
                capacity=ratio(sum(r['units']*r['capacity_q16'] for r in farms),65536*units))


def analyze(seed,days,history,samples):
    verified=packets(seed,days,history)
    by_day={p['day']:p for p in verified}
    prior=0
    choices=[]
    for row,sample in zip(history[3:],samples,strict=True):
        if (any(type(sample[k])!=int for k in ('day','generation','handle')) or sample['generation']<=prior
                or sample['day']!=row['day']-1 or sample['handle']!=row['handle']):
            raise ValueError('incorrect market day, generation or country')
        prior=sample['generation']
        if row['day'] in by_day:
            x=by_day[row['day']]['actions'][0][4:]
            choices.append(dict(day=row['day'],features=extract(sample,x)))
    return dict(seed=seed,choices=choices)


def run(args):
    return replay_logs(args,DRIVER,'AI_FOOD=',analyze)


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('scan',type=Path)
    parser.add_argument('out',type=Path)
    parser.add_argument('--project',type=Path,default=ROOT/'Project/project-keynes')
    parser.add_argument('--godot')
    parser.add_argument('--workers',type=int,default=1)
    args=parser.parse_args()
    atomic(args.out/'food_market.json',run(args))