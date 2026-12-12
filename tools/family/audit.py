"""Audit the authored family registry without treating normalized Q16 as a yield."""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GAME = ROOT / 'Project/project-keynes'
SOURCE = GAME / 'data/economy/family_official_buffs.json'


def read(path):
    return json.loads(path.read_text(encoding='utf-8'))


def play_index(copy, expected):
    block = copy.partition('const PLAY := {')[2].partition('}')[0]
    pairs = re.findall(r'"([a-z0-9_]+)":"([^"]+)"', block)
    if sorted(k for k, _ in pairs) != sorted(expected):
        raise ValueError('unknown, duplicate or missing play metadata')
    for key, value in pairs:
        tags = value.split()
        if (len(tags) < 3 or tags[0] not in '起点 转化 放大 传播 兑现'.split()
                or tags[1] not in '本城 本族 国家 分支 母城 子族 新城 邻接 同区'.split()):
            raise ValueError(f'{key}: invalid role or scope')
    return dict(pairs)


def audit(data):
    tech = {r['id'] for r in read(GAME / 'data/technology/technology_network.json')['nodes']}
    copy = (GAME / 'scripts/family/family_build_copy.gd').read_text(encoding='utf-8')
    groups = re.findall(r'"([a-z0-9_ ]+)"', copy.split('const GROUPS := [')[1].split(']')[0])
    themes = re.findall(r'"([^"]+)"', copy.split('const THEMES := [')[1].split(']')[0])
    tags = [k for group in groups for k in group.split()]
    if len(groups) != len(themes) or sorted(tags) != sorted(r['key'] for r in data['effects']):
        raise ValueError('unknown, duplicate or missing theme assignment')
    play = play_index(copy, tags)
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
            requires = r['prerequisite_technology_keys']
            if set(requires) - tech:
                raise ValueError(f'{k}: unknown technology')
            condition = r['appearance_condition'] + (' / ' + (' 或 ' if r['prerequisite_technology_any'] else ' 且 ').join(requires) if requires else '')
            if kind == 'effects':
                desc = r['prestige_descriptions']
                values = r['magnitude_by_prestige_q16']
                if len(desc) != 5 or not all(desc) or len(values) != 6 or not all(type(v) is int and 0 <= v <= 262144 for v in values) or not r['instructions'] or not r['target_copy']:
                    raise ValueError(f'{k}: incomplete tiers or program')
                label = next(t for t, g in zip(themes, groups) if k in g.split()) + '<br>' + play[k]
                params = ', '.join(str(v) for v in values) + '<br>' + (', '.join(c['command_key'] for c in r['commands']) or '无直接命令')
                body = '<br>'.join(desc)
            else:
                if not r['behaviors'] or r['strength_max_q16'] < r['strength_min_q16']:
                    raise ValueError(f'{k}: missing behavior or reversed range')
                label = ', '.join(f"{b['axis']}:{b['selector_id']}" for b in r['behaviors'])
                params = r['range_text']
                body = r['description_template']
            lines.append('| ' + ' | '.join(s.replace('|', '\\|').replace('\n', '<br>') for s in (k + ' · ' + r['display_name'], label, condition, params, body)) + ' |')
        lines.append('')
    return '\n'.join(lines)


if __name__ == '__main__':
    (ROOT / 'docs/architecture/family-catalog-audit.md').write_text(audit(read(SOURCE)), encoding='utf-8')
