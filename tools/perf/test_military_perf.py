import struct
import unittest
from pathlib import Path

import military_perf as perf


def fixture():
    return dict(seed=99, width=386, height=259, armies=2048, engagements=4096, wars=4,
                day_ms=[float(i) for i in range(1, 31)], peak_native=20000000, peak_render=40000000,
                days=list(range(1, 31)), hashes=[f"{i:016x}" for i in range(1, 31)],
                frames=[[i, i * 100, int(i % 8 == 0), 4144, 6216] for i in range(1, 241)],
                quality=[1600, 900, "gl_compatibility", "GPU", "4.6", 0, 0, 0, 1.0, 99, 1036, "adapter"],
                pkmi_bytes=500000, setup_sha256='a' * 64)


class PerfTests(unittest.TestCase):
    def test_metrics(self):
        result = perf.metrics(fixture())
        self.assertEqual(result['frame_p95_ms'], 22.8)
        self.assertEqual(result['frame_p99_ms'], 23.8)
        self.assertEqual(result['day_p95_ms'], 29)
        self.assertEqual(result['front_array_bytes'], 30 * 1036 * 152)
        self.assertFalse(perf.compare(fixture(), fixture())['candidate_big_p95_ok'])

    def test_refuses_bad_samples(self):
        for key, value in [('seed', 777), ('wars', 3), ('width', 385), ('armies', 2047),
                           ('engagements', 4000), ('peak_render', 0), ('peak_native', True),
                           ('pkmi_bytes', 0), ('day_ms', [1] * 29), ('days', [1] * 30),
                           ('day_ms', [float('nan')] * 30), ('hashes', [''] * 30), ('frames', [])]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                perf.metrics(dict(fixture(), **{key: value}))
        for field, value in [(0, 2), (1, -1), (1, float('inf')), (2, 1), (3, 0), (4, 6)]:
            bad = fixture()
            bad['frames'][0][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                perf.metrics(bad)

    def test_refuses_quality_or_replay_drift(self):
        for i, value in [(0, 800), (2, 'headless'), (3, ''), (3, 'other'), (5, 1), (9, 777), (10, 42)]:
            other = fixture()
            other['quality'][i] = value
            with self.assertRaises(ValueError):
                perf.compare(fixture(), other)
        with self.assertRaises(ValueError):
            perf.compare(fixture(), dict(fixture(), setup_sha256='b' * 64))
        other = fixture()
        other['hashes'][10] = 'f' * 16
        with self.assertRaises(ValueError):
            perf.verify_replay(fixture(), other, b'a', b'a')
        with self.assertRaises(ValueError):
            perf.verify_replay(fixture(), fixture(), b'a', b'b')

    def test_archive_identity_and_framing(self):
        head = struct.pack('<4sIQQiiiq', b'PKMI', 7, 123, 99, 99974, 386, 259, 30)
        data = head + struct.pack('<HI', 1, 4) + b'data' + b'\xff\xff'
        data += struct.pack('<I', 0x494d4b50 ^ len(data))
        perf.archive(data, 7)
        for bad in [data[:-1], data + b'x', data[:16] + bytes(8) + data[24:],
                    data[:46] + b'xxxx' + data[50:], data[:36] + bytes(8) + data[44:]]:
            with self.assertRaises(ValueError):
                perf.archive(bad, 7)
        with self.assertRaises(ValueError):
            perf.archive(data, 9)

    def test_windows_build_plan(self):
        src = perf.ROOT / 'gdext/src'
        math = sorted((src.parent / 'thirdparty/simulation_math').glob('*.c'))
        unit = Path('output with spaces/military_probe.cpp')
        binary = unit.with_suffix('.exe')
        c, cpp, link = perf.build_commands(src, unit, binary, math)
        self.assertEqual(len(math), 45)
        self.assertEqual([arg for arg in c if isinstance(arg, Path)], math)
        self.assertEqual(set(c) & {'/std:c11', '/fp:precise', '/c'}, {'/std:c11', '/fp:precise', '/c'})
        self.assertNotIn('/fp:strict', c)
        self.assertNotIn('/fp:precise', cpp)
        for flag in ['/std:c++17', '/EHsc', '/fp:strict', '/c']:
            self.assertIn(flag, cpp)
        expected = [unit] + sorted(src.glob('military_core*.cpp'))
        expected.remove(src / 'military_core_selftest.cpp')
        self.assertEqual([arg for arg in cpp if isinstance(arg, Path)], expected)
        self.assertEqual(link, ['link', '/nologo', *(p.stem + '.obj' for p in math + expected),
                                f'/OUT:{binary}'])
        for bad in [[], math[1:], math[:-1] + [math[0]], math + [Path('extra.c')]]:
            with self.assertRaises(ValueError):
                perf.build_commands(src, unit, binary, bad)

    def test_probe_preserves_benchmark(self):
        src = Path(__file__).resolve().parents[2] / 'gdext/src'
        text = perf.instrument(src)
        self.assertEqual(text.count('samples.push_back(rep.day_ms);'), 1)
        self.assertIn('core.state_hash()', text)
        self.assertIn('core.encode()', text)
        self.assertIn('cold.restore(', text)
        self.assertIn('core.engagements()', text)
        self.assertIn(r'%016llx\n"', text)

    def test_d31_requires_ordered_complete_intents(self):
        a = '1 0 -1 3 0 44 55 7 90 18446744073709551615'
        b = '2 0 8 -1 0 55 44 3 45 900'
        log = f'warm31 {a}\nwarm31 {b}\ncold31 {a}\ncold31 {b}\ncold 1 2 2\n'
        self.assertTrue(perf.cold_result(log))
        self.assertTrue(perf.cold_result('cold 1 0 0\n'))
        self.assertFalse(perf.cold_result('cold 0 0 0 restore_failed\n'))
        for bad in [log.replace(f'cold31 {a}\ncold31 {b}', f'cold31 {b}\ncold31 {a}'),
                    log.replace(f'cold31 {b}\n', ''), log + log, 'cold 1 ', '',
                    log.replace('cold 1 2 2', 'cold 1 2 1')]:
            with self.assertRaises(ValueError):
                perf.cold_result(bad)
        for i in range(10):
            fields = a.split()
            fields[i] = '888'
            with self.subTest(field=i), self.assertRaises(ValueError):
                perf.cold_result(log.replace('cold31 ' + a, 'cold31 ' + ' '.join(fields)))

    def test_native_rejects_missing_or_false_evidence(self):
        rows = ''.join(f'day {i} 0.5 {i:016x}\n' for i in range(1, 31))
        log = ('shape 99 386 259 2048 4096 4\n' + rows +
               'hash_timed=000000000000001e hash_end=000000000000001e\n')
        perf.parse_native(log)
        for bad in [log.replace('4096', '4095'), log.replace('day 2 ', 'day 1 '),
                    log.replace('0.5', 'nan'), log + rows, log[:-3] + 'ff', log + log]:
            with self.assertRaises(ValueError):
                perf.parse_native(bad)


if __name__ == '__main__':
    unittest.main()
