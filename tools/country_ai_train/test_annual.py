import unittest
from annual import compare_worlds, world_year


def history():
    return [dict(day=d, slot=slot, handle=slot+100, cash=100000000, reserve_days=365,
                 population=40, territory=1, essentials_q16=65535, satisfaction_q16=32768,
                 hungry_share_q16=0, household_income=800000, completed=1,
                 progress=3000000, completed_milestones=0, commands_rejected=0)
            for d in range(1,371) for slot in (1,2,3) if d == 1 or (d+slot)%5 == 0]


class AnnualTests(unittest.TestCase):
    def test_reject_missing_or_ambiguous_observations(self):
        data = history()
        for rows in (data[:-1], data[::-1], data+[data[0]]):
            with self.assertRaises(ValueError):
                world_year(rows, data, 365)
        for patch in (dict(population=0), dict(handle=999), dict(essentials_q16=65537),
                      dict(hungry_share_q16=-1), dict(commands_rejected=1), dict(completed=-1)):
            with self.assertRaises(ValueError):
                world_year(data[:-1]+[dict(data[-1], **patch)], data, 365)

    def test_opening_day_is_not_famine_or_extinction(self):
        data = history()
        for row in data[:3]:
            row.update(population=0, hungry_share_q16=65535, cash=0)
        world = world_year(data, data, 365)
        self.assertEqual(world['observations'], 219)
        self.assertEqual(world['affected'], dict(zero_territory=0, severe_hunger=0, empty_treasury=0))
        self.assertTrue(0 < world['score'] <= 100)

    def test_common_reference_and_risks(self):
        data = history()
        other = [dict(r) for r in data]
        for row in other:
            if row['slot'] == 1 and row['day'] > 5:
                row.update(cash=0, hungry_share_q16=16384, territory=0, household_income=0)
        a, b = world_year(data, data, 365), world_year(other, data, 365)
        self.assertLess(b['score'], a['score'])
        self.assertEqual(b['affected'], dict(zero_territory=1, severe_hunger=1, empty_treasury=1))
        report = compare_worlds([(1106,a,b)])
        self.assertFalse(report['no_proxy_increase'])
        self.assertIsNone(report['paired_pct']['ci95'])
        self.assertFalse(report['development_threshold_met'])

    def test_positive_mean_inside_uncertainty_does_not_pass(self):
        world = world_year(history(), history(), 365)
        policy = lambda factor: dict(world, score=world['score']*factor)
        uncertain = compare_worlds([(i,world,policy(.8 if i<15 else 1.32)) for i in range(30)])
        self.assertGreater(uncertain['paired_pct']['mean'], 5)
        self.assertFalse(uncertain['development_threshold_met'])
        positive = compare_worlds([(i,world,policy(1.06)) for i in range(30)])
        self.assertTrue(positive['development_threshold_met'])

    def test_no_day_or_country_pseudoreplication(self):
        world = world_year(history(), history(), 365)
        with self.assertRaises(ValueError):
            compare_worlds([(1106, world, world)]*30)
        same = compare_worlds([(s, world, world) for s in range(30)])
        self.assertEqual(same['paired_pct']['worlds'], 30)
        self.assertEqual(same['paired_pct']['ci95'], [0,0])
        self.assertFalse(same['development_threshold_met'])
        with self.assertRaises(ValueError):
            compare_worlds([])