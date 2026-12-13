"""Reproduce a pinned full-world diagnostic and bind paired vector logs to its folds."""
import argparse
import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory

from collect import atomic, digest
from land_network import run


def check_results(text, expected):
    # Toolchains may print unrelated status lines. A marker anywhere on a line
    # must be accounted for exactly, including prefixes and trailing data.
    rows = [s for s in text.splitlines() if 'PKML_OK' in s or 'SEED=' in s]
    if not expected or rows != expected:
        raise ValueError('incomplete, mixed or reordered vector evidence')


def inventory(folder):
    return {p.relative_to(folder).as_posix():digest(p) for p in folder.rglob('*') if p.is_file()}


def verify(folder, expected, log, manifest, catalog, roots):
    report = folder/'report.json'
    if digest(report) != expected:
        raise ValueError('different experiment')
    data = json.loads(report.read_bytes())
    with TemporaryDirectory() as tmp:
        other = Path(tmp)/'reproduced'
        actual = run(other, domain=data['domain'], objective=data['objective'], manifest=manifest, sha=data['source_sha'], roots=roots,
                     catalog=catalog, catalog_sha=data['catalog_sha'])
        files = inventory(other)
        if actual != expected or files != inventory(folder):
            raise ValueError('refitted weights, vectors or evaluations differ')
    lines = []
    vectors = 0
    for fold in data['folds']:
        seed = str(fold['held'])
        lines.append('SEED='+seed)
        browser = []
        for name in ('linear','tiny','small'):
            model = (folder/seed/(name+'.pkml')).read_bytes()
            n = len((folder/seed/(name+'.vectors')).read_bytes().splitlines())
            identity = int.from_bytes(model[-8:],'little')
            line = f'PKML_OK vectors={n} bytes={len(model)} hash={identity}'
            lines.append(line)
            browser.append(name+' '+line)
            vectors += n
        lines.extend(browser)
    raw = log.read_bytes()
    check_results(raw.decode('utf8',errors='replace'),lines)
    if files != inventory(folder):
        raise ValueError('model set changed while checking vector evidence')
    return dict(report=expected, paired_log=hashlib.sha256(raw).hexdigest(),
                models_per_platform=3*len(data['folds']), vectors_per_platform=vectors,
                complete_refit=True, training_only=True, release_authorized=False)


if __name__ == '__main__':
    cli = argparse.ArgumentParser()
    cli.add_argument('folder',type=Path)
    cli.add_argument('expected',type=str.lower)
    cli.add_argument('log',type=Path)
    cli.add_argument('manifest',type=Path)
    cli.add_argument('catalog',type=Path)
    cli.add_argument('out',type=Path)
    cli.add_argument('roots',type=Path,nargs='+')
    args = vars(cli.parse_args())
    out = args.pop('out')
    if out.exists() or out.resolve().is_relative_to(args['folder'].resolve()):
        cli.error('choose a new file outside the model directory')
    atomic(out,verify(**args))
