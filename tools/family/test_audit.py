import unittest
from tools.family.audit import SOURCE, audit, play_index, read


class CatalogAuditTest(unittest.TestCase):
    def test_official(self):
        data = read(SOURCE)
        report = audit(data)
        for row in data['effects'] + data['traits']:
            self.assertIn(row['key'] + ' · ' + row['display_name'], report)

    def test_reject_misaligned_valley_rules(self):
        for key in ('valley_farm', 'shared_water', 'i030_floodplain'):
            data = read(SOURCE)
            row = next(i for i in data['effects'] + data['traits'] if i['key'] == key)
            rule = row['behaviors'][0] if 'behaviors' in row else row
            next(c for c in rule['conditions'] if c['arg0'] == 50).update(arg0=10, value_q16=9 << 16)
            with self.subTest(key=key), self.assertRaises(ValueError):
                audit(data)
        for field, value in [('lifecycle', 1), ('target_selector_kind', 0), ('conditions', [])]:
            data = read(SOURCE)
            next(i for i in data['effects'] if i['key'] == 'shared_water')[field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                audit(data)

    def test_play_roles(self):
        for tags in ['起点 外星 到货', '越界 同区 到货', '起点 本城', '起点 本城 外星', '']:
            with self.subTest(tags=tags), self.assertRaises(ValueError):
                play_index('const PLAY := {"a":"' + tags + '"}', ['a'])
        with self.assertRaises(ValueError):
            play_index('const PLAY := {"a":"兑现 本城 到货","a":"放大 本城 农业"}', ['a'])

    def test_reject_invalid_program_references(self):
        for field in ('axis', 'selector_kind', 'score_term', 'value_mode', 'command_key',
                      'definition_key', 'target_selector_kind', 'trigger', 'tier'):
            with self.subTest(field=field), self.assertRaises(ValueError):
                data = read(SOURCE)
                effect = data['effects'][0]
                if field in ('axis', 'selector_kind', 'score_term'):
                    data['traits'][0]['behaviors'][0][field] = 999
                elif field == 'target_selector_kind':
                    effect[field] = 999
                elif field == 'trigger':
                    next(e for e in data['effects'] if e['trigger_definition_keys_by_tier'])[
                        'trigger_definition_keys_by_tier'][2] = 'family.buff.market_window_t4'
                elif field == 'tier':
                    effect['prestige_descriptions'].reverse()
                else:
                    effect['commands'][0][field] = 999
                audit(data)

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
