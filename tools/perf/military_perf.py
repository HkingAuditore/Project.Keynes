"""Paired PERF-01 probes. Run from an x64 MSVC prompt with two imported checkouts.

Native and rendered workloads are separate. PKMI is not PKSV; mesh input bytes
are not hardware bus traffic. A replay is mandatory, never a replacement sample.
"""
import argparse
import ctypes
import hashlib
import json
import math
import os
from pathlib import Path
import re
import struct
import subprocess

ROOT = Path(__file__).resolve().parents[2]
M0 = 'bdc208c19d1c1ca56c6fd2b643521715c04f8825'
BENCH = 'fa6ca4029e2af5f7a5334951fa2a95438089ac8a226f87bd3bc79b7bdc3adde4'
PROBE = ROOT / 'tests/perf/military_front_probe.gd'
SHAPE = dict(seed=99, width=386, height=259, armies=2048, engagements=4096, wars=4)


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def archive(data, version):
    require(len(data) >= 56, 'truncated PKMI')
    magic, v, catalog, seed, n, w, h, day = struct.unpack_from('<4sIQQiiiq', data)
    require((magic, v, seed, n, w, h, day) == (b'PKMI', version, 99, 99974, 386, 259, 30)
            and catalog != 0, 'wrong PKMI checkpoint')
    pos = 44
    seen = set()
    while pos + 6 <= len(data):
        section, length = struct.unpack_from('<HI', data, pos)
        if section == 65535:
            require(pos + 6 == len(data) and length == (0x494d4b50 ^ (pos + 2))
                    and 1 in seen, 'invalid PKMI end')
            return
        require(section not in seen, 'duplicate PKMI section')
        seen.add(section)
        pos += 6 + length
    raise ValueError('missing PKMI end')


def metrics(run):
    for key, value in SHAPE.items():
        require(type(run[key]) is int and run[key] == value, key)
    for key in ('peak_native', 'peak_render', 'pkmi_bytes'):
        require(type(run[key]) is int and run[key] > 0, key)
    require(re.fullmatch('[0-9a-f]{64}', run['setup_sha256']), 'deployment hash')
    require(run['days'] == list(range(1, 31)) and len(run['day_ms']) == 30, 'day coverage')
    require(len(run['hashes']) == 30 and all(re.fullmatch('[0-9a-f]{16}', h) for h in run['hashes']), 'hashes')
    daily = sorted(run['day_ms'])
    require(all(type(t) in (int, float) and math.isfinite(t) and t > 0 for t in daily), 'day time')
    q = run['quality']
    require(len(q) == 12 and q[:3] == [1600, 900, 'gl_compatibility'] and
            q[5:11] == [0, 0, 0, 1.0, 99, 1036] and all(isinstance(q[i], str) and q[i].strip()
            for i in (3, 4, 11)), 'render settings')
    require(len(run['frames']) == 240, 'frame count')
    times = []
    uploaded = 0
    for i, row in enumerate(run['frames'], 1):
        require(len(row) == 5 and all(type(v) is int for v in row), 'frame types')
        frame, usec, rebuilt, vertices, indices = row
        require(frame == i and usec > 0 and rebuilt == int(i % 8 == 0) and
                (vertices, indices) == (4144, 6216), f'frame {i}')
        times.append(usec / 1000)
        # PackedVector2 (position + UV), PackedColor and int32 indices.
        uploaded += rebuilt * (vertices * 32 + indices * 4)
    times.sort()
    return dict(day_avg_ms=sum(daily) / len(daily), day_p95_ms=daily[math.ceil(.95 * len(daily)) - 1],
                frame_p95_ms=times[math.ceil(.95 * len(times)) - 1],
                frame_p99_ms=times[math.ceil(.99 * len(times)) - 1],
                native_peak_ws_bytes=run['peak_native'], render_peak_ws_bytes=run['peak_render'],
                pkmi_bytes=run['pkmi_bytes'], front_array_bytes=uploaded)


def verify_replay(a, b, first, second):
    require(a['setup_sha256'] == b['setup_sha256'], 'non-deterministic initial deployment')
    require(a['hashes'] == b['hashes'] and first == second, 'daily state or final PKMI diverged')


def compare(a, b):
    base, candidate = metrics(a), metrics(b)
    require(a['setup_sha256'] == b['setup_sha256'], 'different initial deployment')
    require(a['quality'] == b['quality'], 'different graphics environment')
    return dict(m0=base, candidate=candidate, delta={k: candidate[k] - v for k, v in base.items()},
                candidate_big_p95_ok=candidate['day_p95_ms'] <= 2.0)


def instrument(src):
    # Generate only in the results directory; never patch either checkout.
    bench = (src / 'military_core_selftest_section_benchmark.inc').read_text(encoding='utf8')
    require(sha(bench.encode()) == BENCH, 'benchmark fixture drift; audit before comparing')
    unit = (src / 'military_core_selftest.cpp').read_text(encoding='utf8')
    include = '#include "military_core_selftest_section_benchmark.inc"'
    require(unit.count(include) == 1, 'benchmark include')
    bench = bench.replace('const auto wall0 =', r'''std::ofstream setup("deployment.txt");
    int live = 0, contacts = 0, conflicts = 0;
    const auto &units = core._armies;
    for (size_t i = 0; i < units.active.size(); ++i) if (units.active[i]) {
        ++live;
        setup << "army " << i << ' ' << units.owner_slot[i] << ' ' << units.cell[i] << ' '
              << units.cached_headcount[i] << ' ' << units.path_len[i] << '\n';
    }
    for (const auto &e : core.engagements()) if (e.active) {
        ++contacts;
        setup << "edge " << e.cell_a << ' ' << e.cell_b << ' ' << e.attacker_slot << ' '
              << e.defender_slot << ' ' << e.war_id << '\n';
    }
    for (const auto &war : core.wars()) if (war.active) {
        ++conflicts;
        setup << "war " << war.attacker_slot << ' ' << war.defender_slot << '\n';
    }
    setup.close();
    if (!setup) return false;
    std::printf("shape %llu %d %d %d %d %d\n", (unsigned long long)core._seed, w, h, live, contacts, conflicts);
    const auto wall0 =''')
    bench = bench.replace('samples.push_back(rep.day_ms);', r'''samples.push_back(rep.day_ms);
        std::printf("day %d %.17g %016llx\n", day, rep.day_ms, (unsigned long long)core.state_hash());''')
    bench = bench.replace('report = buf + profile;', r'''report = buf + profile;
    const auto payload = core.encode();
    std::ofstream save("day30.pkmi", std::ios::binary);
    save.write(reinterpret_cast<const char *>(payload.data()), payload.size());
    save.close();
    if (!save) return false;
    if (verify_cold) {
        MilitaryCore cold;
        std::vector<MilitaryIntent> warm_out, cold_out;
        bool valid = cold.configure(make_catalog(), 99, error) && cold.set_terrain(t, error) &&
            cold.restore(payload.data(), payload.size(), error) && cold.state_hash() == timed_hash &&
            cold.encode() == payload;
        if (valid) {
            // Run on copies, outside both the timed loop and the reported final hash.
            MilitaryCore warm = core;
            d.day = days + 1;
            valid = warm.step_day(d.day, d, receipts, warm_out, error) &&
                cold.step_day(d.day, d, receipts, cold_out, error) &&
                warm.state_hash() == cold.state_hash() && warm.encode() == cold.encode();
        }
        // Outside the measured loop; preserve exact integers, order and explicit padding fields.
        auto emit = [](const char *label, const std::vector<MilitaryIntent> &rows) {
            for (const auto &r : rows) {
                std::printf("%s %d %d %d %d %d %llu %llu %lld %lld %llu\n", label,
                    int(r.kind), int(r.reserved), r.cell, r.good, r.pad,
                    (unsigned long long)r.country_a, (unsigned long long)r.country_b,
                    (long long)r.count, (long long)r.amount, (unsigned long long)r.source_id);
            }
        };
        emit("warm31", warm_out);
        emit("cold31", cold_out);
        std::printf("cold %d %zu %zu %s\n", int(valid), warm_out.size(), cold_out.size(), error.c_str());
    }''')
    return '#include <fstream>\nstatic bool verify_cold = false;\n' + unit.replace(include, bench) + '''
int main(int argc, char **) {
    verify_cold = argc == 2;
    double avg, p95, peak;
    std::string report;
    bool ok = pk::MilitaryCore::bench(100000, 2048, 4096, 30, avg, p95, peak, report);
    std::puts(report.c_str());
    return ok ? 0 : 1;
}
'''


def measured(command, cwd):
    # Query the Windows peak counter on the retained process handle, not a
    # sampled RSS maximum or the Python parent. Use a direct executable only.
    class Counters(ctypes.Structure):
        _fields_ = [('size', ctypes.c_uint32), ('faults', ctypes.c_uint32),
                    ('peak', ctypes.c_size_t), ('rest', ctypes.c_size_t * 7)]

    counters = Counters()
    counters.size = ctypes.sizeof(counters)
    with (cwd / 'process.log').open('xb') as log, subprocess.Popen(
            command, cwd=cwd, stdout=log, stderr=subprocess.STDOUT) as proc:
        require(proc.wait() == 0, f'process failed: {cwd}/process.log')
        ok = ctypes.windll.psapi.GetProcessMemoryInfo(ctypes.c_void_p(int(proc._handle)),
                                                      ctypes.byref(counters), counters.size)
        require(ok and counters.peak > 0, 'missing Windows peak working set')
    text = (cwd / 'process.log').read_text(encoding='utf8', errors='replace')
    require(not re.search(r'(?m)^\s*(?:SCRIPT )?ERROR:', text), f'engine error: {cwd}')
    return text, counters.peak


def parse_native(text):
    rows = [line.split() for line in text.splitlines() if line.startswith('day ')]
    shapes = [line.split()[1:] for line in text.splitlines() if line.startswith('shape ')]
    require(len(shapes) == 1 and list(map(int, shapes[0])) == list(SHAPE.values()), 'native shape')
    require(len(rows) == 30 and all(len(row) == 4 for row in rows), 'native rows')
    hashes = [row[3] for row in rows]
    require(re.findall(r'hash_timed=(\w+) hash_end=(\w+)', text) == [(hashes[-1], hashes[-1])], 'end hash')
    days = [int(r[1]) for r in rows]
    times = [float(r[2]) for r in rows]
    require(days == list(range(1, 31)) and all(math.isfinite(t) and t > 0 for t in times), 'native days')
    require(all(re.fullmatch('[0-9a-f]{16}', h) for h in hashes), 'native hash')
    return dict(**SHAPE, days=days, day_ms=times, hashes=hashes)


def cold_result(text):
    # State equality does not cover the outward intents consumed by the host.
    lines = text.splitlines()
    summaries = [line for line in lines if line.startswith('cold ')]
    require(len(summaries) == 1, 'missing or duplicate cold-load check')
    marker = re.fullmatch(r'cold ([01]) ([0-9]+) ([0-9]+)(?: (.*))?', summaries[0])
    require(marker is not None, 'invalid cold-load summary')
    rows = {'warm31': [], 'cold31': []}
    for line in lines:
        if not line.startswith(('warm31', 'cold31')):
            continue
        label, *fields = line.split()
        require(label in rows and len(fields) == 10 and all(re.fullmatch(r'-?[0-9]+', f) for f in fields),
                'invalid D31 intent')
        rows[label].append(fields)
    warm, cold = rows['warm31'], rows['cold31']
    require((len(warm), len(cold)) == (int(marker[2]), int(marker[3])), 'incomplete D31 intents')
    if marker[1] == '0':
        return False
    require(not marker[4] and warm == cold, 'D31 cold-load intent mismatch')
    return True


def native(binary, folder, version, cold=False):
    folder.mkdir()
    text, peak = measured([binary, '--verify-cold'] if cold else [binary], folder)
    result = parse_native(text)
    if cold:
        result['cold_ok'] = cold_result(text)
    setup = (folder / 'deployment.txt').read_bytes()
    require(setup.count(b'army ') == 2048 and setup.count(b'edge ') == 4096 and
            setup.count(b'war ') == 4, 'incomplete deployment')
    data = (folder / 'day30.pkmi').read_bytes()
    archive(data, version)
    return dict(**result, setup_sha256=sha(setup), peak_native=peak,
                pkmi_bytes=len(data), pkmi_sha256=sha(data)), data


def revision(root):
    def git(*args):
        return subprocess.check_output(['git', '--no-optional-locks', *args], cwd=root, text=True).strip()
    require(not git('status', '--porcelain', '--untracked-files=all', '--', 'gdext/src',
                    'gdext/thirdparty/simulation_math',
                    'Project/project-keynes/scripts', 'Project/project-keynes/shaders',
                    'Project/project-keynes/project.godot'), f'uncommitted benchmark inputs: {root}')
    return git('rev-parse', 'HEAD')


def build_commands(src, unit, binary, math_sources):
    # M0 and candidate share the same 45-file C manifest. Pin names, not just
    # count: a missing data table must not be replaced by a stray local file.
    manifest = '\n'.join(p.name for p in math_sources)
    require(sha(manifest.encode()) == 'c3b9936ac13d5934d23ee30bdd729814585675209ce2e26a048e96d9b062ea8d',
            'simulation_math source manifest differs from M0')
    sources = [unit] + sorted(p for p in src.glob('military_core*.cpp') if p.name != 'military_core_selftest.cpp')
    # cl /c writes basename.obj into the fresh per-checkout working directory.
    objects = [p.stem + '.obj' for p in math_sources + sources]
    require(len({obj.lower() for obj in objects}) == len(objects), 'duplicate MSVC object name')
    common = ['cl', '/nologo', '/utf-8', '/O2', '/c']
    return ([*common, '/std:c11', '/fp:precise', *math_sources],
            [*common, '/std:c++17', '/EHsc', '/fp:strict', f'/I{src}', *sources],
            ['link', '/nologo', *objects, f'/OUT:{binary}'])


def collect(root, folder, godot, ref, version):
    folder.mkdir()
    src = root / 'gdext/src'
    unit = folder / 'military_probe.cpp'
    unit.write_text(instrument(src), encoding='utf8')
    math_sources = sorted((root / 'gdext/thirdparty/simulation_math').glob('*.c'))
    binary = folder / 'military_probe.exe'
    with (folder / 'build.log').open('xb') as log:
        for command in build_commands(src, unit, binary, math_sources):
            log.write((subprocess.list2cmdline(command) + '\n').encode('utf8'))
            log.flush()
            subprocess.run(command, cwd=folder, check=True, stdout=log, stderr=log)
    first, data = native(binary, folder / 'primary', version)
    second, other = native(binary, folder / 'determinism', version, cold=True)
    verify_replay(first, second, data, other)
    view = folder / 'render'
    view.mkdir()
    text, peak = measured([godot, '--path', root / 'Project/project-keynes', '--windowed',
                           '--resolution', '1600x900', '--disable-vsync',
                           '--rendering-method', 'gl_compatibility', '--script', PROBE], view)
    records = [json.loads(line[9:]) for line in text.splitlines() if line.startswith('MIL_PERF ')]
    require(len(records) == 1 and set(records[0]) == {'quality', 'frames'}, 'missing/duplicate render result')
    require(revision(root) == ref, 'source revision changed during collection')
    run = dict(**first, **records[0], peak_render=peak, commit=ref, version=version,
               cold_ok=second['cold_ok'],
               binary_sha256=sha(binary.read_bytes()))
    metrics(run)
    (folder / 'raw.json').write_text(json.dumps(run, indent=2), encoding='utf8')
    return run


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--m0', type=Path, required=True, help='clean imported bdc208c19 checkout')
    parser.add_argument('--godot', type=Path, required=True, help='Godot 4.6 directly executing binary')
    parser.add_argument('--out', type=Path, required=True, help='new results directory')
    args = parser.parse_args()
    m0, engine, out = args.m0.resolve(), args.godot.resolve(), args.out.resolve()
    require(m0.is_dir() and m0 != ROOT, 'separate M0 checkout required')
    require(os.name == 'nt' and engine.is_file(), 'Windows MSVC + Godot required')
    require(not engine.stem.lower().endswith('_console'), 'use the engine itself, not its console wrapper')
    require(revision(m0) == M0, 'not the recorded M0 commit')
    ref = revision(ROOT)
    require(ref != M0, 'candidate is M0')
    out.mkdir(parents=True)
    stamp = dict(godot_sha256=sha(engine.read_bytes()), probe_sha256=sha(PROBE.read_bytes()),
                 bench_sha256=BENCH, runner_sha256=sha(Path(__file__).read_bytes()))
    base = collect(m0, out / 'm0', engine, M0, 7)
    current = collect(ROOT, out / 'candidate', engine, ref, 9)
    require(stamp['probe_sha256'] == sha(PROBE.read_bytes()) and
            stamp['godot_sha256'] == sha(engine.read_bytes()), 'probe or engine drift')
    result = compare(base, current)
    result.update(stamp, m0_cold_ok=base['cold_ok'], candidate_cold_ok=current['cold_ok'],
                  baseline_commit=M0, candidate_commit=ref,
                  scope='synthetic native 30d / rendered front only / PKMI, not whole game or PKSV')
    report = json.dumps(result, indent=2, allow_nan=False)
    (out / 'comparison.json').write_text(report, encoding='utf8')
    print(report)
    return 0 if result['candidate_big_p95_ok'] and base['cold_ok'] and current['cold_ok'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
