import unittest
from tools.family.audit import SOURCE, audit, read


class CatalogAuditTest(unittest.TestCase):
    def test_official(self):
        data = read(SOURCE)
        report = audit(data)
        for row in data['effects'] + data['traits']:
            self.assertIn(row['key'] + ' · ' + row['display_name'], report)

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
