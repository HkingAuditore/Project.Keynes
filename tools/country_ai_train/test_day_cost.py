import unittest
from day_cost import aggregate, SEGMENTS


def sample(day, attempt=0, committed=1, ms=1.):
    row = dict.fromkeys(SEGMENTS, 0.)
    row['d.country'] = ms
    return dict(row, day=day, attempt=attempt, committed=committed, mask=1, total=ms, residual=0.)


class DayCostTests(unittest.TestCase):
    def test_decision_interval_diagnostics_keep_slow_days_and_refuse_gaps(self):
        from day_cost import interval_groups
        timeline = [dict(day=d,slot=s,handle=10+s) for d,s in
                    [(1,1),(1,2),(1,3),(2,3),(3,2),(4,1),(7,3),(8,2),(9,1)]]
        times = [3993.,1.,2.,3.,5.]
        result = interval_groups(timeline,times)
        self.assertEqual(result['slowest'][0],dict(day=6,decision=False,interval_ms=3993.))
        self.assertEqual(result['decision']['days'],3)
        self.assertEqual(result['no_decision']['total_ms'],3998.)
        for bad in (timeline[:-1],timeline[::-1],timeline+timeline[-1:],
                    timeline[:-1]+[dict(timeline[-1],handle=99)]):
            with self.assertRaises(ValueError):
                interval_groups(bad,times)

    def test_all_attempts_charged_to_day_and_no_warmup(self):
        records = [sample(i) for i in range(1,6)] + [sample(6,0,0,3.), sample(6,1), sample(7)]
        stats = aggregate(records, [5.,1.], {7})
        self.assertEqual(stats['measured_attempts'], 3)
        self.assertEqual(stats['mean_ms']['d.country'], 2.5)
        self.assertEqual(stats['slowest'][0]['country_ms'], 4.)
        self.assertFalse(stats['slowest'][0]['decision'])

    def test_stage_stats_count_all_attempts_not_just_last_or_slowest(self):
        data=[sample(i,ms=800) for i in range(1,6)]
        data+=[sample(6,0,0,70.),sample(6,1,1,30.)]+[sample(i,ms=1.) for i in range(7,26)]
        result=aggregate(data,[105.]+[2.]*19,{7})
        stage=result['stage_costs']['d.country']
        self.assertEqual(stage['total_ms'],119.)
        self.assertEqual(stage['peak_day'],6)
        self.assertEqual(stage['peak_ms'],100.)
        self.assertEqual(stage['p95_ms'],1.)
        self.assertEqual(result['stage_costs']['d.effect']['peak_day'],None)

    def test_reject_partial_duplicate_reordered_or_inconsistent(self):
        data = [sample(i) for i in range(1,7)]
        for bad in (data[:-1], data+[sample(6)], data[1:], data[::-1],
                    data[:-1]+[sample(6,1)], data[:-1]+[sample(6,0,0)],
                    data[:-1]+[dict(sample(6), total=2.)],
                    data[:-1]+[dict(sample(6), residual=float('nan'))],
                    data[:-1]+[sample(6,ms=-1.)]):
            with self.assertRaises(ValueError):
                aggregate(bad,[1.],set())