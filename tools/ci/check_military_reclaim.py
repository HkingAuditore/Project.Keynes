"""离线核验一次 military_payroll_reclaim_test.gd 原始日志，不启动引擎。"""

import argparse
from pathlib import Path
import re

CASES = ((18, 40, 'manual_1', 'manual_2'), (22, 34, 'manual_3', 'autosave'))
SUMMARY = 'background daily self-sufficiency: 58 checks, 0 unexpected failures'
OPEN = 'military scenario opens with a player, a militia unit and a foreign country'
CHECKPOINT = 'same worker checkpoint for Economy and Military'
DECODE = 'passes PKSV, manifest and decode'
REASON = 'pkmi_payroll_order_mismatch'
HINT = '存档可能损坏或与当前版本不兼容；code=pkmi_restore_failed'
LOAD = f'ERROR: [save/restore] load failed code=pkmi_restore_failed message={REASON} detail='
FATAL = f'[mapgen][fatal] {REASON} 阶段=save_restore 原因=save_restore_failed {HINT}'
FIXTURE = re.compile(
    r'H3_FIXTURE \{ "day": ([0-9]+), "a": ([0-9]+), "paid": ([0-9]+), "total": ([0-9]+), '
    r'"b": \{ "id": ([0-9]+), "op": ([0-9]+), "amount": ([0-9]+), "holder": ([0-9]+), '
    r'"offset": ([0-9]+), "queued": true \} \}')
NEXT = re.compile(r'H3_NEXT changed=false A=([0-9]+) paid_A=([0-9]+) B=([0-9]+) '
                  r'paid_B=([0-9]+) booked=([0-9]+)')
SIGNAL = re.compile(
    r'Godot Engine|\[PASS\]|H3[_ ]|pkmi_payroll_|pkmi_restore_failed|background daily self-sufficiency'
    r'|\b(?:error|errors|fatal|fail|failed|failures?|exception|crash(?:ed)?|assertion|timeout)\b'
    r'|push_error|SAVE_PENDING|READ_BOUNDARY_BLOCKED|PKMI_CHECKPOINT_FAILURE|MARKET_NOT_READY'
    r'|SCRIPT_ERROR|ERROR:|\[FAIL\]|segmentation fault|crash_handler|unexpected failures|\d+ checks,'
    r'|\[0\] .*world_runtime_(?:restore_preparation|generation_diagnostics)\.gd:', re.I)


def _events(lines):
    for number, line in enumerate(lines, 1):
        # Not failures: the cyclone histogram and the country worker wait.
        probe = line
        if line.startswith('[climate/worker][b8] cyclone_genesis '):
            probe = probe.replace(' fail(t/p/c/i)=', ' ', 1)
        if re.fullmatch(r'\[country\]\[active\] day=\d+ failed=country_worker_peer_results_pending input_generation=\d+', line):
            continue
        if SIGNAL.search(probe):
            yield number, line


def verify(log: str) -> tuple[tuple[int, int], ...]:
    lines = [s.strip() for s in log.splitlines() if s.strip()]
    if not lines or not re.fullmatch(r'Godot Engine v4\.6[.\w-]* - https://godotengine\.org', lines[0]):
        raise ValueError('缺少单次 Godot 4.6 运行起点')
    if lines[-1] != SUMMARY or sum(s.startswith('[PASS] ') for s in lines) != 58:
        raise ValueError('须以 58 项断言、零失败完整结束')
    events = iter(_events(lines))

    def take(pattern):
        number, line = next(events, (len(lines) + 1, '<EOF>'))
        match = pattern.fullmatch(line) if isinstance(pattern, re.Pattern) else line == pattern
        if not match:
            raise ValueError(f'第 {number} 个非空行：预期 {pattern}，实际 {line[:240]}')
        return match

    def passed(label):
        take('[PASS] ' + label)

    def admitted(command):
        prefix = re.escape('[PASS] military scenario admitted ' + command + ': ')
        take(re.compile(prefix + r'\{ (?!.*(?i:error|fail|fatal|H3_|\[PASS\])).*"ok": true(?:, .*)? \}'))
        if command != 'add_construction_stock':
            passed('military scenario kept the effective day for ' + command)

    def diagnostic(message, origin):
        take(message)
        take(re.compile(r'at: push_error \(core/variant/variant_utility\.cpp:[0-9]+\)'))
        take(re.compile(r'\[0\] ' + re.escape(origin) + r':[0-9]+\)'))

    take(lines[0])
    passed('formal new game configures')
    passed(OPEN)
    for _ in range(3):
        admitted('grant')
    for stocks in (2, 1, 2):
        for _ in range(stocks):
            admitted('add_construction_stock')
        admitted('build')
    for command in ('transfer', 'military.build', 'military.levy', 'military.target', 'transfer'):
        admitted(command)

    orders = {}
    last_id = last_total = 0
    for day, opcode, _, _ in CASES:
        if day == 22:
            admitted('military.create_army')
        passed(f'D{day - 1} {CHECKPOINT}')
        passed(f'D{day} formal PKSV saved')
        passed(f'D{day} reloaded PKSV differs only at MILB request ID')
        fields = tuple(map(int, take(FIXTURE).groups()))
        d, a, paid, total, b, op, amount, holder, offset = fields
        if not ((d, op) == (day, opcode) and last_id < a < b and 0 < paid <= amount
                and total >= last_total + paid and holder > 0 and offset >= 104
                and all(n < 2**63 for n in fields)):
            raise ValueError(f'D{day} 夹具日期、工资类型、请求号或金额无效')
        orders[day] = a, b, paid, amount
        last_id, last_total = b, total
    passed('formal world closes')

    for day, opcode, original, mutant in CASES:
        passed(f'D{day} real folded A and live B captured')
        passed(f'{original} {DECODE}')
        passed(f'{original} original restores')
        passed(OPEN)
        passed(f'D{day + 1} {CHECKPOINT}')
        a, b, paid, amount = orders[day]
        old, actual_a, current, actual_b, booked = map(int, take(NEXT).groups())
        if (old, current, actual_a) != (a, b, paid) or not 0 <= actual_b == booked <= amount:
            raise ValueError(f'D{day + 1} 原档请求号或实付与入账不闭合')
        passed(f'D{day + 1} B actual alone enters the military books')
        passed(f'{original} closes')
        passed(f'{mutant} {DECODE}')
        diagnostic(LOAD, 'prepare (res://scripts/game/world_runtime_restore_preparation.gd')
        take(FATAL)
        diagnostic('ERROR: ' + FATAL, '_emit_world_generation_failure (res://scripts/game/world_runtime_generation_diagnostics.gd')
        take(f'H3_RESTORE slot={mutant} ready=false detail={REASON}{HINT}')
        passed(f'H3 opcode {opcode} rejects an already booked wage before ticks')
        passed(f'{mutant} closes')
    take(SUMMARY)
    if next(events, None) is not None:
        raise ValueError('结束后仍有记录')
    return tuple((a, b) for a, b, _, _ in orders.values())


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('log', type=Path)
    args = parser.parse_args()
    try:
        first, second = verify(args.log.read_text(encoding='utf-8-sig'))
    except (OSError, ValueError) as error:
        parser.error(str(error))
    print(f'H3 通过：D18/40 A,B={first}；D22/34 A,B={second}；两组原档核账、反例拒绝，58/58')
