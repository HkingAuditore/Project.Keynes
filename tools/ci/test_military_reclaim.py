"""独立合成日志验证解析器；不依赖工作树外的真实日志或 Godot。"""

import unittest

if __package__:
    from .check_military_reclaim import verify
else:
    from check_military_reclaim import verify


LOAD = 'ERROR: [save/restore] load failed code=pkmi_restore_failed message=pkmi_payroll_order_mismatch detail='
HINT = '存档可能损坏或与当前版本不兼容；code=pkmi_restore_failed'
FATAL = '[mapgen][fatal] pkmi_payroll_order_mismatch 阶段=save_restore 原因=save_restore_failed ' + HINT
OPEN = '[PASS] military scenario opens with a player, a militia unit and a foreign country'
PUSH = '   at: push_error (core/variant/variant_utility.cpp:1024)'
END = 'background daily self-sufficiency: 58 checks, 0 unexpected failures'


def sample():
    lines = ['Godot Engine v4.6.2.stable.official.71f334935 - https://godotengine.org',
             '[PASS] formal new game configures', OPEN]

    def command(name):
        lines.append('[PASS] military scenario admitted ' + name + ': { "ok": true }')
        if name != 'add_construction_stock':
            lines.append('[PASS] military scenario kept the effective day for ' + name)

    for name in ('grant grant grant add_construction_stock add_construction_stock build '
                 'add_construction_stock build add_construction_stock add_construction_stock build '
                 'transfer military.build military.levy military.target transfer').split():
        command(name)
    cases = [(18, 10, 14, 40, 'manual_1', 'manual_2'), (22, 32, 36, 34, 'manual_3', 'autosave')]
    for day, a, b, op, _, _ in cases:
        if day == 22:
            command('military.create_army')
        lines.extend([
            f'[PASS] D{day-1} same worker checkpoint for Economy and Military',
            f'[PASS] D{day} formal PKSV saved',
            f'[PASS] D{day} reloaded PKSV differs only at MILB request ID',
            f'H3_FIXTURE {{ "day": {day}, "a": {a}, "paid": 7, "total": {day * 2}, '
            f'"b": {{ "id": {b}, "op": {op}, "amount": 9, "holder": 4294967296, '
            '"offset": 105666, "queued": true } }'])
    lines.append('[PASS] formal world closes')
    for day, a, b, op, original, bad in cases:
        lines.extend([
            f'[PASS] D{day} real folded A and live B captured',
            f'[PASS] {original} passes PKSV, manifest and decode',
            f'[PASS] {original} original restores', OPEN,
            f'[PASS] D{day+1} same worker checkpoint for Economy and Military',
            f'H3_NEXT changed=false A={a} paid_A=7 B={b} paid_B=6 booked=6',
            f'[PASS] D{day+1} B actual alone enters the military books',
            f'[PASS] {original} closes', f'[PASS] {bad} passes PKSV, manifest and decode',
            LOAD, PUSH, '[0] prepare (res://scripts/game/world_runtime_restore_preparation.gd:13)',
            FATAL, 'ERROR: ' + FATAL, PUSH,
            '[0] _emit_world_generation_failure (res://scripts/game/world_runtime_generation_diagnostics.gd:86)',
            f'H3_RESTORE slot={bad} ready=false detail=pkmi_payroll_order_mismatch{HINT}',
            f'[PASS] H3 opcode {op} rejects an already booked wage before ticks',
            f'[PASS] {bad} closes'])
    return '\n'.join(lines + [END]) + '\n'


class ReclaimTest(unittest.TestCase):
    def setUp(self):
        self.log = sample()

    def refuse(self, bad):
        self.assertNotEqual(bad, self.log)
        with self.assertRaises(ValueError):
            verify(bad)

    def test_complete(self):
        self.assertEqual(verify(self.log.replace('\n', '\r\n')), ((10, 14), (32, 36)))
        self.assertEqual(verify(self.log.replace('paid_B=6 booked=6', 'paid_B=0 booked=0')),
                         ((10, 14), (32, 36)))

    def test_missing_or_duplicate_evidence(self):
        lines = self.log.splitlines(keepends=True)
        for i, line in enumerate(lines):
            with self.subTest(i=i, line=line):
                self.refuse(''.join(lines[:i] + lines[i+1:]))
                self.refuse(''.join(lines[:i+1] + lines[i:]))
        for bad in ('', self.log * 2, self.log + 'trailing output', self.log.replace('58 checks', '57 checks'),
                    self.log.replace('0 unexpected', '2 unexpected')):
            self.refuse(bad)

    def test_wrong_case_or_identity(self):
        for before, after in [
                ('"day": 22', '"day": 18'), ('"op": 40', '"op": 34'), ('"queued": true', '"queued": false'),
                ('"a": 10', '"a": 14'), ('"paid": 7', '"paid": 0'), ('"amount": 9', '"amount": 6'),
                ('"holder": 4294967296', '"holder": 0'), ('"total": 44', '"total": 1'),
                ('A=10', 'A=32'), ('B=36', 'B=14'), ('paid_A=7', 'paid_A=6'), ('booked=6', 'booked=7'),
                ('paid_B=6 booked=6', 'paid_B=10 booked=10'), ('changed=false', 'changed=true'),
                ('slot=manual_2', 'slot=autosave'), ('ready=false', 'ready=true'), ('opcode 34', 'opcode 40'),
                ('manual_3 original', 'manual_1 original'), ('D19 B actual', 'D23 B actual'),
                ('pkmi_payroll_order_mismatch', 'pkmi_payroll_request_duplicate'),
                ('message=pkmi_payroll_order_mismatch', 'message=pkmi_payroll_order_mismatch_other'),
                ('world_runtime_restore_preparation.gd', 'other.gd'), ('detail=\n', 'detail=unexpected\n')]:
            with self.subTest(before=before):
                self.refuse(self.log.replace(before, after, 1))
        self.refuse(self.log.replace('"a": 32', '"a": 14').replace('A=32', 'A=14'))

    def test_error_pair_order_and_scope(self):
        self.refuse(self.log.replace(LOAD, '@', 1).replace('ERROR: ' + FATAL, LOAD, 1).replace('@', 'ERROR: ' + FATAL))
        # Preserve the global count but move the first error into the original slot.
        self.refuse(self.log.replace(LOAD + '\n', '', 1).replace(OPEN, LOAD + '\n' + OPEN, 1))
        for extra in ('SCRIPT ERROR: invalid call', '   ERROR: other', '[FAIL] hidden', 'FATAL: crash',
                      'Parse Error: invalid', 'READ_BOUNDARY_BLOCKED', 'SAVE_PENDING', 'PKMI_CHECKPOINT_FAILURE',
                      'H3_NO_PAIR day=22', 'H3_NEXT changed=true', 'H3_RESTORE slot=manual_2 ready=true',
                      'ERROR: ' + FATAL, LOAD, 'WARNING: prefix ERROR: wrong', 'Engine failed'):
            with self.subTest(extra=extra):
                self.refuse(self.log.replace(LOAD, LOAD + '\n' + extra, 1))


if __name__ == '__main__':
    unittest.main()
