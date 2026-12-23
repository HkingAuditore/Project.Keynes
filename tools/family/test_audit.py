import re
import unittest
from tools.family.audit import GAME, SOURCE, audit, play_index, read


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

    def test_starting_pool_excludes_locked_content(self):
        data = read(SOURCE)
        tn = read(GAME / 'data/technology/technology_network.json')
        starting = {n['id'] for n in tn['nodes'] if n.get('is_starting')}

        def row_open(row):
            keys = row.get('prerequisite_technology_keys', [])
            if not keys:
                return True
            if row.get('prerequisite_technology_any', False):
                return any(k in starting for k in keys)
            return all(k in starting for k in keys)

        goods_open = {}
        for p in (GAME / 'data/goods').glob('*.tres'):
            txt = p.read_text(encoding='utf-8')
            gid = re.search(r'id = &"([^"]+)"', txt).group(1)
            m = re.search(r'technology_tags = PackedStringArray\(([^)]*)\)', txt)
            tags = [t for t in (re.findall(r'"([^"]+)"', m.group(1)) if m else []) if t.startswith('tech.')]
            goods_open[gid] = (not tags) or any(t in starting for t in tags)

        needs_open = {}
        for p in (GAME / 'data/economy/consumption_plans').glob('*.tres'):
            txt = p.read_text(encoding='utf-8')
            m_n = re.search(r'need_ids = PackedStringArray\(([^)]*)\)', txt)
            m_no = re.search(r'need_variant_offsets = PackedInt32Array\(([^)]*)\)', txt)
            m_vo = re.search(r'variant_component_offsets = PackedInt32Array\(([^)]*)\)', txt)
            m_cg = re.search(r'component_good_ids = PackedStringArray\(([^)]*)\)', txt)
            if not (m_n and m_no and m_vo and m_cg):
                continue
            nids = re.findall(r'"([^"]*)"', m_n.group(1))
            noffs = [int(x.strip()) for x in m_no.group(1).split(',') if x.strip()]
            voffs = [int(x.strip()) for x in m_vo.group(1).split(',') if x.strip()]
            cgoods = re.findall(r'"([^"]*)"', m_cg.group(1))
            for i, nid in enumerate(nids):
                for v in range(noffs[i], noffs[i + 1]):
                    comp = cgoods[voffs[v]:voffs[v + 1]]
                    if comp and all(goods_open.get(g, False) for g in comp):
                        needs_open[nid] = True
                needs_open.setdefault(nid, False)

        b_techs = {}
        for n in tn['nodes']:
            for bid in n.get('unlock_building_ids', []):
                b_techs.setdefault(bid, set()).add(n['id'])
        for app in tn.get('applications', []):
            reqs = set(app.get('required_technology_ids', []))
            for bid in app.get('building_ids', []):
                b_techs.setdefault(bid, set()).update(reqs)

        buildings_open = {}
        profs_open = {'unemployed': True}
        for p in (GAME / 'data/economy/buildings').glob('*.tres'):
            txt = p.read_text(encoding='utf-8')
            bid = re.search(r'id = &"([^"]+)"', txt).group(1)
            m_tags = re.search(r'technology_tags = PackedStringArray\(([^)]*)\)', txt)
            ttags = {t for t in (re.findall(r'"([^"]+)"', m_tags.group(1)) if m_tags else []) if t.startswith('tech.')}
            req = ttags | b_techs.get(bid, set())
            b_open = all(t in starting for t in req)
            buildings_open[bid] = b_open
            profs = set()
            m_o = re.search(r'owner_profession_id = &"([^"]+)"', txt)
            if m_o:
                profs.add(m_o.group(1))
            m_e = re.search(r'employee_profession_ids = PackedStringArray\(([^)]*)\)', txt)
            if m_e:
                profs.update(re.findall(r'"([^"]+)"', m_e.group(1)))
            for pr in profs:
                if b_open:
                    profs_open[pr] = True
                profs_open.setdefault(pr, False)

        for e in data['effects']:
            if not e.get('random_pool_eligible') or not row_open(e):
                continue
            k = e['key']
            for pref in ('simple_trade_', 'simple_input_', 'simple_household_'):
                if k.startswith(pref):
                    gid = k[len(pref):]
                    if gid in goods_open:
                        self.assertTrue(goods_open[gid], f'{k} open at start for locked good {gid}')
            if k.startswith('simple_good_'):
                gid = re.sub(r'_(output|consumption)$', '', k[len('simple_good_'):])
                if gid in goods_open:
                    self.assertTrue(goods_open[gid], f'{k} open at start for locked good {gid}')
            if k.startswith('simple_need_'):
                nid = re.sub(r'_consumption(_cut)?$', '', k[len('simple_need_'):])
                if nid in needs_open:
                    self.assertTrue(needs_open[nid], f'{k} open at start for locked need {nid}')
            if k.startswith('simple_satisfaction_'):
                pr = k[len('simple_satisfaction_'):]
                if pr in profs_open:
                    self.assertTrue(profs_open[pr], f'{k} open at start for locked profession {pr}')

        for t in data['traits']:
            if not t.get('core_eligible') or not row_open(t):
                continue
            # Direct stable-ID need/good/profession behaviors must have at least one unlocked target
            direct_checks = []
            for b in t['behaviors']:
                if b['selector_kind'] != 0 or b['selector_id'] in ('*', 'all'):
                    direct_checks = []
                    break
                if b['axis'] == 0 and b['selector_id'] in buildings_open:
                    direct_checks.append(buildings_open[b['selector_id']])
                elif b['axis'] == 1 and b['selector_id'] in profs_open:
                    direct_checks.append(profs_open[b['selector_id']])
                elif b['axis'] == 2 and b['selector_id'] in needs_open:
                    direct_checks.append(needs_open[b['selector_id']])
                elif b['axis'] == 3 and b['selector_id'] in goods_open:
                    direct_checks.append(goods_open[b['selector_id']])
            if direct_checks:
                self.assertTrue(any(direct_checks), f"trait {t['key']} open at start with all targets locked")
