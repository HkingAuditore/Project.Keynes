"""Build the real country planner outside Godot; no training fixtures are exported."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2] / 'gdext'


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--compiler', default='cl' if os.name == 'nt' else 'c++')
    p.add_argument('--suite',choices=('land','research','policy'),default='land')
    args = p.parse_args()
    src = ROOT / 'src'
    sources = [ROOT / f'tests/country_ai_{args.suite}_test.cpp', src / 'country_ai_core.cpp',
               src / 'country_core_apply.cpp']
    if args.suite=='research':
        sources.extend([src / 'country_core_apply_commands.cpp', src / 'country_admin_district_solver.cpp'])
    with tempfile.TemporaryDirectory(prefix='pk-land-') as d:
        binary = Path(d) / ('land.exe' if os.name == 'nt' else 'land')
        if Path(args.compiler).stem.lower() in ('cl', 'clang-cl'):
            flags = ['/nologo', '/utf-8', '/std:c++17', '/EHsc', '/O2', '/Gy', f'/I{src}',
                     *sources, f'/Fe:{binary}', '/link', '/OPT:REF']
        else:
            flags = ['-std=c++17', '-O2', '-ffunction-sections', '-fdata-sections', f'-I{src}',
                     *sources, '-Wl,--gc-sections', '-o', binary]
        subprocess.run([args.compiler, *flags], cwd=d, check=True)
        subprocess.run([binary], cwd=d, check=True)


if __name__ == '__main__':
    main()
