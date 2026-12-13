import unittest
from benchmark import commit_intervals


class CommitTests(unittest.TestCase):
    def test_checkpoint_must_match_full_clock_including_stalls(self):
        from benchmark import throughput
        line=('[headless-perf/auth] warmup_days=5 measured_days=10 committed_days=10 '
              'observed=15 commit_us=1000..201000 authoritative_days_per_second=50.000000 '
              'checkpoint_ok=true')
        self.assertTrue(throughput(line,10)['checkpoint_ok'])
        slow=line.replace('201000','301000').replace('50.000000','33.333333').replace('true','false')
        self.assertFalse(throughput(slow,10)['checkpoint_ok'])
        for bad in (line.replace('true','false'), slow.replace('false','true'),line+' checkpoint_ok=true',
                    line.replace('50.000000','nan'),line.replace('201000','200999'),line+'\n'+line,
                    line.replace('observed=15','observed=14'),line.replace('201000','1000'),
                    line.replace('50.000000','51.000000'),line.replace('warmup_days','other')):
            with self.assertRaises(ValueError):
                throughput(bad,10)

    def test_observed_interval_matches_committed_clock(self):
        log = '[headless-perf/auth] commit_us=1000..4250 checkpoint_ok=true'
        def sample(day, stamp, interval):
            return dict(runtime_graph_simulation_committed_day=str(day),
                        commit_produced_at_us=str(stamp), commit_interval_ms=str(interval))
        rows = [sample(6, 3000, 2), sample(7, 4250, 1.25)]
        self.assertEqual(commit_intervals(log, rows, 2), [2., 1.25])
        for bad in ([sample(6, 3000, 1), rows[1]], rows[::-1], rows[:1],
                    [rows[0], sample(7, 4500, 1.5)], [rows[0], sample(7, 4250, 'nan')]):
            with self.assertRaises(ValueError):
                commit_intervals(log, bad, 2)
        for bad in ('', log+'\n'+log, log+' commit_us=1000..4250', log.replace('1000', '999')):
            with self.assertRaises(ValueError):
                commit_intervals(bad, rows, 2)