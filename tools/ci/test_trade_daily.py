"""Regression cases for the committed trade summary comparator."""
import csv
import tempfile
import unittest
from pathlib import Path

if __package__:
    from .check_trade_daily import compare
else:
    from check_trade_daily import compare


class TradeDailyTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.first = Path(directory.name) / 'one.csv'
        self.second = Path(directory.name) / 'two.csv'
        self.write(self.first)

    def write(self, path, length=3, **changes):
        fields = ('trade_known_routes trade_routes_checked trade_lane_quotes trade_multi_good_orders '
                  'trade_orders_dispatched trade_candidates_accepted recovery_restarted '
                  'suspended_restart_restarted epoch_row_id day_index commit_day sample_day '
                  'money_error goods_error population_error').split()
        with path.open('w', newline='', encoding='utf-8-sig') as stream:
            writer = csv.DictWriter(stream, fields)
            writer.writeheader()
            for i in range(length):
                row = dict.fromkeys(fields, 0)
                row.update(epoch_row_id=i + 1, day_index=i + 10, commit_day=i + 10, sample_day=i + 10)
                if i == 1:
                    row.update(changes)
                writer.writerow(row)

    def test_equal(self):
        self.write(self.second)
        compare(self.first, self.second, 2)

    def test_reject_different_counts(self):
        for field in ('recovery_restarted', 'trade_lane_quotes', 'trade_candidates_accepted'):
            with self.subTest(field=field):
                self.write(self.second, **{field: 1})
                with self.assertRaisesRegex(ValueError, field):
                    compare(self.first, self.second, 2)

    def test_reject_invalid_even_when_equal(self):
        for changes in (dict(length=2), dict(epoch_row_id=4), dict(sample_day=10),
                        dict(commit_day=12, sample_day=12, day_index=12),
                        dict(money_error=1), dict(goods_error=-1), dict(population_error=1),
                        dict(trade_multi_good_orders=1)):
            with self.subTest(changes=changes):
                self.write(self.second, **changes)
                with self.assertRaises(ValueError):
                    compare(self.second, self.second, 2)

    def test_reject_truncated_file(self):
        self.write(self.second, length=2)
        with self.assertRaises(ValueError):
            compare(self.first, self.second, 2)
        self.second.write_text('epoch_row_id,commit_day' + chr(10), encoding='utf-8')
        with self.assertRaisesRegex(ValueError, 'header'):
            compare(self.first, self.second, 2)


if __name__ == '__main__':
    unittest.main()
