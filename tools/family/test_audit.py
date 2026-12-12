import unittest
from tools.family.audit import SOURCE, audit, play_index, read


class CatalogAuditTest(unittest.TestCase):
    def test_official(self):
        data = read(SOURCE)
        report = audit(data)
        for row in data['effects'] + data['traits']:
            self.assertIn(row['key'] + ' · ' + row['display_name'], report)

    def test_play_roles(self):
        for tags in ['起点 外星 到货', '越界 同区 到货', '起点 本城', '']:
            with self.subTest(tags=tags), self.assertRaises(ValueError):
                play_index('const PLAY := {"a":"' + tags + '"}', ['a'])
        with self.assertRaises(ValueError):
            play_index('const PLAY := {"a":"兑现 本城 到货","a":"放大 本城 农业"}', ['a'])

    def test_reject_malformed(self):
        for kind, field, value in (
            ('effects', 'key', 'unknown_theme'),
            ('effects', 'magnitude_by_prestige_q16', [1] * 5),
            ('effects', 'magnitude_by_prestige_q16', ['10%'] * 6),
            ('effects', 'prestige_descriptions', [''] * 5),
            ('effects', 'instructions', []),
            ('effects', 'prerequisite_technology_keys', ['tech.unknown']),
            ('traits', 'exclusion_keys', ['unknown']),
            ('traits', 'behaviors', []),
        ):
            with self.subTest(field=field, value=value):
                data = read(SOURCE)
                data[kind][0][field] = value
                with self.assertRaises(ValueError):
                    audit(data)
