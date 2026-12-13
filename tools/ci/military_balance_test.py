"""Small synthetic audit fixtures only. Never substitutes for the Godot log."""
import json
import unittest

if __package__:
    from . import military_balance as audit
else:
    import military_balance as audit


def fixture():
    # D91 declaration, D151/154 settlements. Player spends 5 per day,
    # so the first war gets 3/day and the second 2/day then 5/day alone.
    for arm in audit.ARMS:
        for day in range(1, 366):
            countries = []
            for slot in range(3):
                n = dict(handle=str(10 + slot), cash=2000, land=1, paid=[0, 0, 0],
                         budget=0, target=0, heads=0, field=0, arrears=0, recruits=0,
                         discharges=0, contacts=0, wars=[], closed=[])
                if day in (90, 365):
                    n['tax'] = day if not slot else 0
                countries.append(n)
            offers = []
            if arm != 'control' and day >= 91:
                for end, enemy in ((151, 1), (154, 2)):
                    for slot in (0, enemy):
                        if arm == 'open' or day < end:
                            countries[slot]['wars'].append([enemy, 0, enemy, 91])
                        else:
                            bill = (180 if enemy == 1 else 135) if not slot else 0
                            countries[slot]['closed'].append([enemy, enemy-slot, end, end-91, bill, 7, 0])
                    if arm == 'offers' and day == end - 1:
                        offers.append(enemy)
            countries[0]['paid'] = [2, 2, 1]
            yield 'MILITARY_BALANCE=' + json.dumps(dict(arm=arm, day=day, countries=countries,
                offers=offers, ledger=dict(booked=[2, 2, 1], settled=[2, 3], casualties=0)))
    yield 'MILITARY_BALANCE_DONE=' + json.dumps(dict(seed=20260727, days=365, arms=audit.ARMS))


class BalanceTests(unittest.TestCase):
    def setUp(self):
        self.data = audit.read_log(fixture())

    def test_overlap_and_censoring(self):
        results = audit.analyze(self.data)['arms']
        paid = results['offers']['wars']
        self.assertEqual([paid[i]['paid'][0] for i in (1, 2)], [180, 135])
        self.assertEqual(results['offers']['countries']['player']['war_days'], 63)
        self.assertEqual(results['offers']['countries']['player']['delta_vs_control']['paid'], 0)
        self.assertEqual(results['open']['censored'], 2)
        self.assertEqual(results['open']['wars'][1]['observed_days'], 275)
        self.assertNotIn('end', results['open']['wars'][1])
        self.assertEqual(results['open']['wars'][1]['settled_days'], 274)
        self.assertEqual(results['open']['countries']['player']['delta_vs_offers']['war_days'], 212)
        self.assertIn('no_wartime_field_force', results['open']['countries']['north']['flags'])
        self.assertIsNone(results['control']['countries']['north']['paid_tax_bp'])

    def test_offer_submission_day_is_still_baseline(self):
        self.data['open'][149]['countries'][2]['cash'] += 1
        with self.assertRaisesRegex(ValueError, 'D150'):
            audit.analyze(self.data)

    def test_corrupt_records(self):
        cases = [
            ('offers', 151, lambda r: r['countries'][0]['closed'][0].__setitem__(4, 181)),
            ('offers', 151, lambda r: r['countries'][1]['closed'].clear()),
            ('offers', 154, lambda r: r['countries'][2]['closed'][0].__setitem__(3, 62)),
            ('offers', 150, lambda r: r['offers'].clear()),
            ('open', 200, lambda r: r['countries'][1]['wars'].clear()),
            ('open', 200, lambda r: r['ledger']['settled'].reverse()),
            ('open', 200, lambda r: r['countries'][2].update(handle='99')),
            ('open', 200, lambda r: r['countries'][1].update(land=0)),
            ('open', 112, lambda r: r['countries'][2].update(cash=1)),
            ('control', 89, lambda r: r['countries'][2].update(cash=1)),
        ]
        for arm, day, mutate in cases:
            with self.subTest(arm=arm, day=day):
                rows = self.data[arm]
                original = rows[day-1]
                rows[day-1] = json.loads(json.dumps(original))
                mutate(rows[day-1])
                with self.assertRaises(ValueError):
                    audit.analyze(self.data)
                rows[day-1] = original

    def test_incomplete_or_duplicate_run(self):
        lines = list(fixture())
        for broken in (lines[:-1], lines[:1] + lines, lines[1:], lines + ['SCRIPT ERROR: bad']):
            with self.assertRaises(ValueError):
                audit.read_log(broken)


if __name__ == '__main__':
    unittest.main()
