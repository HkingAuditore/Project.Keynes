"""Audit the authored family registry without treating normalized Q16 as a yield."""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GAME = ROOT / 'Project/project-keynes'
SOURCE = GAME / 'data/economy/family_official_buffs.json'


def read(path):
    return json.loads(path.read_text(encoding='utf-8'))


BEHAVIOR_TAGS = set((
    '专精 产业 产业链 人口 代价 农业 分家 分支 到货 叠层 商品 多元 失业 威望 家族 寒冷 山地 工业 常驻 '
    '建筑 建造 开拓 扩张 投资 旱灾 时代 晋升 林业 河流 治所 沿海 洪泛平原 消费 炎热 生产 知识 短缺 '
    '矿产 税负 竞争 经营 继承 聚落 谷物 财富 贸易 资产 资源 门槛 降雨').split())
TRIGGERS = {'trade_zealot': 'trade_population', 'market_boom': 'market_window',
            'drought_stores': 'drought_store', 'lucky_pair': 'construction_gift'}


def modifier_keys():
    text = (GAME / 'data/modifiers/default_modifier_catalog.tres').read_text(encoding='utf-8')
    registered = set(re.findall(r'SubResource\("([^"]+)"\)', text.split('\ndefinitions = ')[1]))
    blocks = re.split(r'\n(?=\[sub_resource )', text)
    result = set()
    for block in blocks:
        match = re.match(r'\[sub_resource type="Resource" id="([^"]+)"', block)
        if match and match[1] in registered:
            key = re.search(r'\nkey = &"([^"]+)"', block)
            if not key or key[1] in result:
                raise ValueError('missing or duplicate modifier identity')
            result.add(key[1])
    return result


def validate_program(r, modifiers):
    k = r['key']
    if r['target_selector_kind'] not in (0, 2, 3, 5, 6, 18, 19, 20, 21):
        raise ValueError(f'{k}: unknown target selector')
    tiers = r['prestige_descriptions']
    if r['description'].splitlines() != tiers or not all(
            t.startswith(f'威望{i}：') for i, t in zip('ⅠⅡⅢⅣⅤ', tiers)):
        raise ValueError(f'{k}: tier order or description mismatch')
    triggers = [f'family.buff.{TRIGGERS[k]}_t{i}' for i in range(6)] if k in TRIGGERS else []
    if triggers != r['trigger_definition_keys_by_tier']:
        raise ValueError(f'{k}: invalid trigger binding')
    for command in r['commands']:
        name = command['command_key']
        if command['action'] == 1:
            valid = name in modifiers and name == command.get('definition_key')
        else:
            valid = command['action'] == 3 and name in (
                'family.free_building', 'family.population_reward', 'family.absorb_anonymous')
        if not valid or command['value_mode'] not in (0, 1):
            raise ValueError(f'{k}: invalid command or value mode')


def play_index(copy, expected):
    block = copy.partition('const PLAY := {')[2].partition('}')[0]
    pairs = re.findall(r'"([a-z0-9_]+)":"([^"]+)"', block)
    if sorted(k for k, _ in pairs) != sorted(expected):
        raise ValueError('unknown, duplicate or missing play metadata')
    for key, value in pairs:
        tags = value.split()
        if (len(tags) < 3 or set(tags[2:]) - BEHAVIOR_TAGS or tags[0] not in '起点 转化 放大 传播 兑现'.split()
                or tags[1] not in '本城 本族 国家 分支 母城 子族 新城 邻接 同区'.split()):
            raise ValueError(f'{key}: invalid role or scope')
    return dict(pairs)


def validate_valley(r):
    # The landform and terrain enumerations overlap numerically. Checking for
    # a valid opcode alone cannot detect a delta in place of a floodplain.
    gate = {'op': 4, 'arg0': 50, 'value_q16': 29 << 16}
    if r['key'] == 'i030_floodplain':
        if r['origin_landforms'] or any(b.get('conditions') != [gate] for b in r['behaviors']):
            raise ValueError('river investment requires floodplain terrain')
    elif r['key'] == 'valley_farm' and r.get('conditions') != [gate]:
        raise ValueError('valley farming requires floodplain terrain')
    elif r['key'] == 'shared_water':
        conditions = r.get('conditions', [])
        flags = [c['value_q16'] for c in conditions if c['op'] == 4 and c['arg0'] == 75]
        if (r['lifecycle'] != 0 or r['duration_days'] != -1 or r['target_selector_kind'] != 19
                or any(c['duration_days'] != -1 for c in r['commands']) or gate not in conditions
                or {'op': 4, 'arg0': 13, 'value_q16': 65536} not in conditions
                or sorted(flags) != list(range(1, 16, 2))):
            raise ValueError('shared water requires a persistent rain listener and a river or floodplain')


def audit(data):
    tech = {r['id'] for r in read(GAME / 'data/technology/technology_network.json')['nodes']}
    copy = (GAME / 'scripts/family/family_build_copy.gd').read_text(encoding='utf-8')
    groups = re.findall(r'"([a-z0-9_ ]+)"', copy.split('const GROUPS := [')[1].split(']')[0])
    themes = re.findall(r'"([^"]+)"', copy.split('const THEMES := [')[1].split(']')[0])
    tags = [k for group in groups for k in group.split()]
    if len(groups) != len(themes) or sorted(tags) != sorted(r['key'] for r in data['effects']):
        raise ValueError('unknown, duplicate or missing theme assignment')
    play = play_index(copy, tags)
    modifiers = modifier_keys()
    lines = ['# 家族目录审计', '', '由 `python tools/family/audit.py` 从正式目录生成。参数为原始 Q16，不是产量百分比。条件列为出现条件；运行时触发规则见分档原文。无命令不等于无效，需结合原生策略核验。', '']
    for kind in ('effects', 'traits'):
        rows = data[kind]
        keys = {r['key'] for r in rows}
        if not rows or len(keys) != len(rows):
            raise ValueError('empty or duplicate registry')
        lines += [f'## {kind} · {len(rows)}', '', '| ID / 名称 | 主题或行为轴 | 出现条件 / 科技 | 参数 / 机制 | 规则 |', '|---|---|---|---|---|']
        for r in rows:
            k = r['key']
            if not k or not r['display_name'] or not r['description'] or set(r['exclusion_keys']) - (keys - {k}):
                raise ValueError(f'{k}: identity or exclusion')
            validate_valley(r)
            requires = r['prerequisite_technology_keys']
            if set(requires) - tech:
                raise ValueError(f'{k}: unknown technology')
            condition = r['appearance_condition'] + (' / ' + (' 或 ' if r['prerequisite_technology_any'] else ' 且 ').join(requires) if requires else '')
            if kind == 'effects':
                desc = r['prestige_descriptions']
                values = r['magnitude_by_prestige_q16']
                if len(desc) != 5 or not all(desc) or len(values) != 6 or not all(type(v) is int and 0 <= v <= 262144 for v in values) or not r['instructions'] or not r['target_copy']:
                    raise ValueError(f'{k}: incomplete tiers or program')
                validate_program(r, modifiers)
                label = next(t for t, g in zip(themes, groups) if k in g.split()) + '<br>' + play[k]
                params = ', '.join(str(v) for v in values) + '<br>' + (', '.join(c['command_key'] for c in r['commands']) or '无直接命令')
                body = '<br>'.join(desc)
            else:
                if not r['behaviors'] or r['strength_max_q16'] < r['strength_min_q16']:
                    raise ValueError(f'{k}: missing behavior or reversed range')
                for b in r['behaviors']:
                    if b['axis'] not in range(4) or b['selector_kind'] not in (0, 1, 4) or b['score_term'] not in range(6):
                        raise ValueError(f'{k}: unknown behavior axis, selector or score term')
                label = ', '.join(f"{b['axis']}:{b['selector_id']}" for b in r['behaviors'])
                params = r['range_text']
                body = r['description_template']
            lines.append('| ' + ' | '.join(s.replace('|', '\\|').replace('\n', '<br>') for s in (k + ' · ' + r['display_name'], label, condition, params, body)) + ' |')
        lines.append('')
    return '\n'.join(lines)


if __name__ == '__main__':
    (ROOT / 'docs/archive/validations/family-catalog-audit.md').write_text(audit(read(SOURCE)), encoding='utf-8')
