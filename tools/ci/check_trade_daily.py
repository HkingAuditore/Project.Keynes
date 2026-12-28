"""Compare two committed Economy CSV summaries from the same input and build."""
import argparse
import csv
from pathlib import Path


def read_days(path):
    with path.open(encoding='utf-8-sig', newline='') as stream:
        rows = csv.DictReader(stream)
        required = {'trade_known_routes', 'trade_routes_checked', 'trade_lane_quotes',
                    'trade_multi_good_orders', 'trade_orders_dispatched', 'trade_candidates_accepted',
                    'recovery_restarted', 'suspended_restart_restarted', 'epoch_row_id', 'day_index',
                    'commit_day', 'sample_day', 'money_error', 'goods_error', 'population_error'}
        if not required.issubset(rows.fieldnames or []):
            raise ValueError(f'{path}: incomplete trade summary header')
        last_day = None
        for index, row in enumerate(rows, 1):
            if None in row or None in row.values() or int(row['epoch_row_id']) != index:
                raise ValueError(f'{path}: malformed row {index}')
            day = int(row['commit_day'])
            if day != int(row['day_index']) or day != int(row['sample_day']) or (
                    last_day is not None and day != last_day + 1):
                raise ValueError(f'{path}: nonconsecutive or uncommitted row {index}')
            if any(int(row[k]) for k in ('money_error', 'goods_error', 'population_error')):
                raise ValueError(f'{path}: conservation error on {day}')
            if not 0 <= int(row['trade_multi_good_orders']) <= int(row['trade_orders_dispatched']):
                raise ValueError(f'{path}: invalid order counts on {day}')
            last_day = day
            yield row


def compare(first, second, days):
    if days < 1:
        raise ValueError('expected a positive number of days after the opening row')
    count = 0
    for left, right in zip(read_days(first), read_days(second), strict=True):
        if left != right:
            changed = sorted(k for k in left.keys() | right.keys() if left.get(k) != right.get(k))
            raise ValueError(f"day {left['commit_day']}: different {changed}")
        count += 1
    if count != days + 1:
        raise ValueError(f'expected opening row plus {days} days, got {count} rows')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('first', type=Path)
    parser.add_argument('second', type=Path)
    parser.add_argument('--days', type=int, required=True)
    args = parser.parse_args()
    compare(args.first, args.second, args.days)
    print(f'PASS: opening row and {args.days} daily summaries match')
