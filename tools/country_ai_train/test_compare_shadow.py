import unittest
from compare_shadow import shadow_only, transitions


def row(reason, target=2, base=0):
    blocks = [' '.join(map(str, [kind, -1, -1, 0] + [0]*32)) for kind in (0, target)]
    return dict(day='12', slot='1', trace=f'{base} {base} 0 7 {reason};' + ';'.join(blocks))


class ShadowTests(unittest.TestCase):
    def test_only_count_choices_with_multiple_candidates(self):
        one = row('margin')
        one['trace'] = one['trace'].rsplit(';', 1)[0]
        one['day'] = '13'
        report = transitions([row('unsupported'), one], [row('margin'), one])
        self.assertEqual(report['evaluated'], 2)
        self.assertEqual(report['choice_transitions'], {'unsupported->margin': 1})

    def test_standalone_rejects_training_and_validation(self):
        for seed in (940, 945):
            with self.assertRaisesRegex(ValueError, 'test seed required'):
                shadow_only(None, None, None, None, None, None, seed)

    def test_refuse_drift_or_support_loss(self):
        good = row('margin')
        for bad in (row('unsupported'), row('margin', 3), row('margin', base=1),
                    dict(good, slot='2'), dict(good, trace='0 0 0 0 missing')):
            with self.assertRaises(ValueError):
                transitions([good], [bad])
        for before, after in (([], []), ([good], []), ([good]*2, [good]*2)):
            with self.assertRaises(ValueError):
                transitions(before, after)