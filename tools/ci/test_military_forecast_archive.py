"""在内存中构造最小的相关段；不依赖游戏、真实存档目录或旧档行数。"""
import hashlib
import io
import json
import struct
import unittest

if __package__:
    from . import check_military_forecast_archive as audit
else:
    import check_military_forecast_archive as audit


class Slots(dict):
    def __truediv__(self, name):
        return self[name]


class File(bytes):
    def open(self, mode):
        return io.BytesIO(self)


def text(s):
    return struct.pack('<I', len(s)) + s


def country(day, reused):
    data = struct.pack('<4sIQQqQ9i', b'PKCN', 18, 32, 7, day, 0, 3, 2, 1, 0, 0, 0, 0, 0, 0)
    data += text(b'rice')
    for slot in range(2):
        retired = day == 57 and slot == 1
        data += struct.pack('<BI', not retired or reused, 6 if retired else 5)
        data += text(str(slot).encode()) + text(b'') + bytes(32)
    return data + struct.pack('<Qiii', 3, 0, 0, 0)


def chunk(kind, n, payload):
    return struct.pack('<4sHHII', b'PKEC', 68, kind, n, len(payload)) + payload


def economy(day, rows, error):
    envelope = struct.pack('<5i5q3i4qiQqI', 67, 4, 3, 3, 1, *([0] * 8), day, day, day, day, 1, 7, 88, 2)
    header = bytearray(156)
    struct.pack_into('<Q', header, 48, 7)
    struct.pack_into('<i', header, 152, len(rows) + int(error == 'count'))
    body = text(envelope + chunk(0, 1, header))
    # 其他域中有相同魔数，且真正的命令域跨多个块。不能搜索字节前缀定位。
    body += struct.pack('<I', 2) + text(chunk(4, 1, bytes(76)))
    blocks = b''.join(chunk(4, 1, struct.pack('<iqqQiiqqQqQ', *r)) for r in rows)
    domain = struct.pack('<I', 2048) + text(blocks[:-1] if error == 'chunk' else blocks)
    body += domain * (2 if error == 'domain' else 1)
    digest = audit.content_hash(body) ^ int(error == 'hash')
    return struct.pack('<4sIIIQ', b'ECP2', 4, 67, 2051, digest) + body


def archive(day, rows, error='', reused=False):
    entries, raw = [], b''
    for key, data in [('pkcn', country(day, reused)), ('ecp2', economy(day, rows, error))]:
        blob = audit.zstd.compress(data)
        entries.append(dict(id=key, offset=len(raw), length=len(blob), uncompressed_length=len(data),
                            sha256=hashlib.sha256(data).hexdigest()))
        raw += blob
    if error == 'duplicate':
        entries.append(entries[0])
    if error == 'overlap':
        entries[1]['offset'] = 0
    if error == 'sha':
        entries[1]['sha256'] = '0' * 64
    header = json.dumps(dict(magic='PKSV', format_version=2, day=day + 1, seed=88, sections=entries)).encode()
    return File(struct.pack('<4sII', b'PKSV', 2, len(header)) + header + raw)


def rows(day):
    owner = 5 << 32
    return [(36, day, 7, 0, -1, -1, 0, 0, 0, 0, 0),
            (36, day, 8, owner, 0, 0, 36, 4, 0, 0, 0),
            (38, day, 9, owner + 1, 1, 0, 0, 0, 0, 0, 0),
            (36, day, 10, owner + 1, 1, 0, 89, 12, 0, 0, 0)]


def fixture(fixed=False, reused=False):
    return Slots({f'manual_{i}.pksv': archive(day, rows(day)[:-1] if fixed and day == 57 else rows(day),
                                             reused=reused)
                  for i, day in enumerate((20, 31, 57), 1)})


class ForecastArchiveTest(unittest.TestCase):
    def test_only_retired_demand_disappears(self):
        for reused in (False, True):
            result = audit.verify(fixture(reused=reused), fixture(True, reused))
            self.assertEqual(result[-1].retired, [rows(57)[-1]])
            self.assertEqual(result[-1].receipts, [rows(57)[2]])
            self.assertEqual(result[0].live, 2)  # 地块不属于付款国也不清退

    def test_wrong_projection(self):
        reset, valid, receipt, stale = rows(57)
        changed = list(valid)
        changed[6] += 1
        other = (41, 57, 13, 0, -1, 0, 0, 0, 0, 0, 0)
        for bad in ([valid, receipt], [reset, receipt], [reset, valid], [reset, valid, receipt, stale],
                    [reset, valid, receipt, receipt], [reset, changed, receipt], [reset, receipt, valid],
                    [reset, valid, receipt, other], [reset, valid, receipt[:-1] + (1,)]):
            with self.subTest(rows=bad), self.assertRaises(ValueError):
                candidate = fixture(True)
                candidate['manual_3.pksv'] = archive(57, bad)
                audit.verify(fixture(), candidate)

    def test_original_must_exercise_transition(self):
        with self.assertRaises(ValueError):
            audit.verify(fixture(True))
        reference = fixture()
        reference['manual_3.pksv'] = archive(57, [r for r in rows(57) if r[0] != 38])
        with self.assertRaises(ValueError):
            audit.verify(reference)
        with self.assertRaises(ValueError):
            audit.inspect(fixture()['manual_1.pksv'], 31)

    def test_bad_fields(self):
        for index, field, value in ((0, 3, 5 << 32), (0, 6, 1), (1, 1, -1), (1, 2, 7),
                                    (1, 3, 7 << 32), (1, 3, (5 << 32) + 2), (1, 4, 3),
                                    (1, 5, 1), (1, 6, -1), (1, 7, 366), (2, 7, -1)):
            bad = [list(row) for row in rows(57)]
            bad[index][field] = value
            with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                audit.inspect(archive(57, bad), 57)

    def test_damaged_container_and_inner_records(self):
        for error in ('duplicate', 'overlap', 'sha', 'hash', 'domain', 'count', 'chunk'):
            with self.subTest(error=error), self.assertRaises(ValueError):
                audit.inspect(archive(57, rows(57), error), 57)
        with self.assertRaises(ValueError):
            audit.inspect(File(archive(57, rows(57))[:-1]), 57)
        with self.assertRaises(ValueError):
            audit.unique_keys([('seed', 1), ('seed', 2)])


if __name__ == '__main__':
    unittest.main()
