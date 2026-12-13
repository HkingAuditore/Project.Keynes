"""只读核查军事预测清退：给出 stress01 原档目录，可附 --candidate 修复后同场景目录。

Python 3.14 使用标准库；较早版本需 zstandard。只解释 PKCN 国家表与 ECP2
待处理命令，不代替引擎的全档恢复。原档模式验证反例仍在，不代表修复通过。
"""
import argparse
from dataclasses import dataclass
import hashlib
import json
from pathlib import Path
import struct
from typing import NamedTuple

try:
    from compression import zstd
    STDLIB_ZSTD = True
except ImportError:
    import zstandard as zstd
    STDLIB_ZSTD = False


DAYS = (20, 31, 57)
FORECAST, RECEIPT = 36, 38
COMMAND = struct.Struct('<iqqQiiqqQqQ')
COMMAND_DOMAIN = 1 << 11


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


class Reader:
    def __init__(self, data):
        self.rest = memoryview(data)

    def take(self, size):
        require(0 <= size <= len(self.rest), '字段越界或截断')
        part, self.rest = self.rest[:size], self.rest[size:]
        return part

    def read(self, fmt):
        return struct.unpack('<' + fmt, self.take(struct.calcsize('<' + fmt)))

    def text(self):
        return bytes(self.take(self.read('I')[0])).decode('utf-8')


def unique_keys(pairs):
    result = dict(pairs)
    require(len(result) == len(pairs), '重复 JSON 键')
    return result


def unpack_section(blob, size):
    if STDLIB_ZSTD:
        decoder = zstd.ZstdDecompressor()
        data = decoder.decompress(blob, max_length=size + 1)
        require(decoder.eof and not decoder.unused_data, 'Zstd 帧不完整或有尾随数据')
    else:
        require(zstd.frame_content_size(blob) == size, 'Zstd 帧长度错误')
        data = zstd.ZstdDecompressor().decompress(blob, allow_extra_data=False)
    require(len(data) == size, '解压长度错误')
    return data


def sections(path):
    # 与 save_container_reader.gd 一样，先检查整个目录，再读取目标段。
    with path.open('rb') as stream:
        magic, version, length = Reader(stream.read(12)).read('4sII')
        require((magic, version) == (b'PKSV', 2) and 0 < length <= 1 << 20, 'PKSV 头无效')
        header = json.loads(stream.read(length), object_pairs_hook=unique_keys)
        require(isinstance(header, dict) and header.get('magic') == 'PKSV'
                and header.get('format_version') == 2, 'PKSV 版本不符')
        rows = header.get('sections')
        require(isinstance(rows, list) and 0 < len(rows) <= 128, '段目录无效')
        base = 12 + length
        end = stream.seek(0, 2) - base
        entries, intervals, total = {}, [], 0
        for row in rows:
            require(isinstance(row, dict), '段描述无效')
            key = row.get('id')
            require(isinstance(key, str) and key and key not in entries, '无效或重复段名')
            start, count, size = (row.get(k) for k in ('offset', 'length', 'uncompressed_length'))
            require(all(type(v) is int and v >= 0 for v in (start, count, size))
                    and max(count, size) <= 512 << 20 and bool(count) == bool(size)
                    and start + count <= end, '段长度或偏移无效')
            total += size
            require(total <= 1 << 30, '存档过大')
            if count:
                intervals.append((start, start + count))
            entries[key] = start, count, size, row.get('sha256')
        intervals.sort()
        require(all(a[1] <= b[0] for a, b in zip(intervals, intervals[1:])), '段重叠')
        result = {}
        for key in ('pkcn', 'ecp2'):
            require(key in entries, f'缺少 {key}')
            start, count, size, digest = entries[key]
            stream.seek(base + start)
            data = unpack_section(stream.read(count), size)
            require(hashlib.sha256(data).hexdigest() == digest, f'{key} SHA-256 不符')
            result[key] = data
        return header, result


class CountryTable(NamedTuple):
    cells: int
    goods: int
    generation: int
    catalog: int
    states: tuple


def countries(data, day):
    r = Reader(data)
    magic, version, catalog, generation, committed, _ = r.read('4sIQQqQ')
    require((magic, version, committed) == (b'PKCN', 18, day), 'PKCN 版本或日期错误')
    cells, slots, goods, jobs, buildings, tech, _, signals, _ = r.read('9i')
    require(min(cells, slots, goods) > 0 and min(jobs, buildings, tech, signals) >= 0, 'PKCN 数量错误')
    for _ in range(goods + jobs + buildings + tech + signals):
        r.text()
    states = []
    for _ in range(slots):
        active, gen = r.read('BI')
        stable_id = r.text()
        r.text()  # 显示名不参与句柄校验
        r.take(32)  # 领土、现金、版本、政体、能力、首都
        require(active in (0, 1), '国家活跃标记错误')
        states.append((active, gen, stable_id))
    require(r.read('Q')[0] == cells, 'PKCN 地块数量错误')
    r.take(4 * cells)  # 地块易主并不使仍存活的付款国失效
    return CountryTable(cells, goods, generation, catalog, tuple(states))


def content_hash(data):
    # economy_save_hash_bytes 的偏移量不是标准 FNV-1a 初值。
    value = 1469598103934665603
    for byte in data:
        value = ((value ^ byte) * 1099511628211) & 0xffffffffffffffff
    return value


def chunk(reader, section):
    magic, version, kind, count, size = reader.read('4sHHII')
    require((magic, version, kind) == (b'PKEC', 68, section), 'PKEC 版本或段号错误')
    return count, reader.take(size)


def commands(data, day, seed, country):
    cells, goods, generation, _, _ = country
    r = Reader(data)
    magic, abi, schema, mask, digest = r.read('4sIIIQ')
    require((magic, abi, schema) == (b'ECP2', 4, 67), 'ECP2 版本错误')
    require(content_hash(r.rest) == digest, 'ECP2 内容哈希错误')
    envelope = Reader(r.take(r.read('I')[0]))
    fields = envelope.read('5i5q3i4qiQqI')
    require(fields[:3] == (schema, abi, cells) and fields[4] == goods
            and fields[14] == day and fields[-2] == seed, 'ECP2 世界、日期或目录不符')
    count, header = chunk(envelope, 0)
    require(count == 1 and not envelope.rest and len(header) >= 156, 'PKEC 头错误')
    require(struct.unpack_from('<Q', header, 48)[0] == generation, '国家提交代次不符')
    pending, = struct.unpack_from('<i', header, 152)
    seen = 1
    records = []
    while r.rest:
        bit, size = r.read('II')
        require(0 < bit < 1 << 18 and bit.bit_count() == 1 and not seen & bit, '重复或未知域')
        seen |= bit
        domain = Reader(r.take(size))
        if bit == COMMAND_DOMAIN:
            while domain.rest:
                count, payload = chunk(domain, 4)
                require(len(payload) == count * COMMAND.size, '命令块长度错误')
                records.extend(COMMAND.iter_unpack(payload))
    require(seen == mask and seen & COMMAND_DOMAIN, 'ECP2 域掩码错误')
    require(len(records) == pending, '待处理命令总数不符')
    return records


@dataclass
class Snapshot:
    seed: int
    country: CountryTable
    kept: list
    retired: list
    receipts: list
    resets: int
    live: int


def inspect(path, day):
    header, parts = sections(path)
    seed = header.get('seed')
    require(type(seed) is int and header.get('day') == day + 1, '存档种子或显示日错误')
    country = countries(parts['pkcn'], day)
    cells, goods, _, _, states = country
    kept, retired, receipts = [], [], []
    resets, live, keys = {}, 0, set()
    for row in commands(parts['ecp2'], day, seed, country):
        op, effective, seq, handle, cell, good, qty, horizon, *_ = row
        if op in (FORECAST, RECEIPT):
            key = op, effective, seq
            require(key not in keys and min(effective, seq, qty) >= 0, f'重复或非法命令 {key}')
            keys.add(key)
        if op == FORECAST:
            if cell == -1:
                require((handle, good, qty, horizon) == (0, -1, 0, 0), 'reset 字段错误')
                resets[effective] = seq
            else:
                slot, gen = handle & 0xffffffff, handle >> 32
                require(effective in resets and seq > resets[effective], '需求缺少前置 reset')
                require(0 <= cell < cells and 0 <= good < goods and 0 < horizon <= 365
                        and slot < len(states) and gen > 0, f'需求字段非法 seq={seq}')
                active, current, _ = states[slot]
                require(gen <= current, f'未来代际 seq={seq}')
                if not active or current != gen:
                    retired.append(row)
                    continue
                live += 1
        elif op == RECEIPT:
            require(horizon >= 0, '购买回执金额非法')
            receipts.append(row)  # 历史结算事实不要求付款国仍存活
        kept.append(row)
    require(resets and live, '缺少 reset 或有效国家需求')
    reset_count = sum(r[0] == FORECAST and r[4] == -1 for r in kept)
    return Snapshot(seed, country, kept, retired, receipts, reset_count, live)


def verify(original, candidate=None):
    snapshots = []
    for index, day in enumerate(DAYS, 1):
        name = f'manual_{index}.pksv'
        old = inspect(original / name, day)
        require(not snapshots or old.seed == snapshots[0].seed, '不同世界种子')
        if day != DAYS[-1]:
            require(not old.retired, f'D{day} 原档提前出现失效预测')
        else:
            stale = {r[3] for r in old.retired}
            require(stale and stale.intersection(r[3] for r in old.receipts), '原档缺少失效预测或同国回执')
            for handle in stale:
                slot = handle & 0xffffffff
                previous = snapshots[-1].country.states
                require(slot < len(previous) and previous[slot][:2] == (1, handle >> 32), '旧句柄未在前一断点存活')
        if candidate is not None:
            new = inspect(candidate / name, day)
            require(new.seed == old.seed and new.country == old.country, f'D{day} 国家表或种子变化')
            require(not new.retired, f'D{day} 仍有失效预测 {new.retired}')
            require(new.receipts == old.receipts, f'D{day} 回执被删除或改写')
            require(new.kept == old.kept, f'D{day} 除失效预测外的命令内容、数量或顺序变化')
        snapshots.append(old)
    return snapshots


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('original', type=Path, help='包含三个原始 PKSV 的目录')
    parser.add_argument('--candidate', type=Path, help='同场景修复后重新生成的目录')
    args = parser.parse_args()
    try:
        snapshots = verify(args.original, args.candidate)
    except (ValueError, OSError, zstd.ZstdError, RecursionError) as exc:
        parser.error(str(exc))
    for day, result in zip(DAYS, snapshots):
        print(f'D{day} reset={result.resets} 有效需求={result.live} 回执={len(result.receipts)} '
              f'应清退序列={[row[2] for row in result.retired]}')
    print('候选档逐条对照通过' if args.candidate else '仅确认原档反例，未验证候选档')


if __name__ == '__main__':
    main()
