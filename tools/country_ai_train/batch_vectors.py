"""Compile the same scalar verifier once for all pinned Windows and Web fold files."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from audit import decode


NAMES = ('linear','tiny','small')


def read_browser(raw, expected):
    marker = b'<pre id="result">'
    _, _, tail = raw.partition(marker)
    text, closing, _ = tail.partition(b'</pre>')
    observed = text.decode().split('|')
    if not expected or raw.count(marker)!=1 or not closing or observed != [*expected,'EXIT=0']:
        raise ValueError('missing, mismatched or failed browser results')
    return observed[:-1]


def expected_rows(folder, sha):
    raw = (folder/'report.json').read_bytes()
    if hashlib.sha256(raw).hexdigest()!=sha:
        raise ValueError('unexpected fold report')
    report = json.loads(raw)
    seeds = [f['held'] for f in report['folds']]
    if (report['training_only'] is not True or report['release_authorized'] is not False
            or report['held_out_scope']!='whole_network' or len(seeds)<4
            or any(type(s) is not int or s<=0 for s in seeds) or seeds!=sorted(set(seeds))):
        raise ValueError('invalid fold inventory')
    files, expected = [], []
    for fold in report['folds']:
        for name in NAMES:
            entry = fold['models'][name]
            for suffix, key in (('pkml','sha'),('vectors','vectors')):
                data = (folder/str(fold['held'])/(name+'.'+suffix)).read_bytes()
                if hashlib.sha256(data).hexdigest()!=entry[key]:
                    raise ValueError('changed model or vector file')
                files.append(data)
            blob, vec = files[-2:]
            decode(blob)
            n = len(vec.splitlines())
            identity = int.from_bytes(blob[-8:],'little')
            expected.append(f'PKML_OK vectors={n} bytes={len(blob)} hash={identity}')
    return seeds, files, expected


def run(folder, sha, compiler, browser):
    seeds, files, expected = expected_rows(folder,sha)
    native,web = run_corpus(files,expected,compiler,browser)
    if expected_rows(folder,sha)!=(seeds,files,expected):
        raise ValueError('input changed during run')
    for i, seed in enumerate(seeds):
        print(f'SEED={seed}')
        print(*native[3*i:3*i+3],sep='\n')
        for j,name in enumerate(NAMES):
            print(name,web[3*i+j])


def run_corpus(files,expected,compiler,browser):
    if not expected or len(files)!=2*len(expected):
        raise ValueError('expected a model and vector file for each result')
    with TemporaryDirectory() as tmp:
        root = Path(tmp)
        corpus = root/'corpus'
        corpus.mkdir()
        names = [f'corpus/{i}' for i in range(len(files))]
        for name, content in zip(names,files,strict=True):
            (root/name).write_bytes(content)
        src = str(Path(__file__).with_name('vectors.cpp').resolve())
        subprocess.run(['cl','/nologo','/std:c++17','/EHsc','/O2','/DPK_VECTOR_BATCH',src],cwd=root,check=True)
        output = subprocess.check_output([str(root/'vectors.exe'),*names],cwd=root,text=True)
        native = output.splitlines()
        if native != expected:
            raise ValueError('unexpected native vector output')
        subprocess.run([compiler,'-std=c++17','-O2','-DPK_VECTOR_BATCH','-sENVIRONMENT=web',
                        '-sSINGLE_FILE=1','-sWASM_ASYNC_COMPILATION=0','-sEXIT_RUNTIME=1',src,
                        '--embed-file','corpus@/corpus','-o','test.js'],cwd=root,check=True)
        page = root/'test.html'
        js = (root/'test.js').read_text(encoding='utf8').replace('</script>',r'<\/script>')
        page.write_text('''<!doctype html><meta charset=utf-8><pre id="result">pending</pre>
<script>const proof=[];const result=document.getElementById('result');
window.onerror=()=>{proof.push('error');result.textContent='error'};
var Module={print:line=>proof.push(line),onExit:code=>{proof.push('EXIT='+code);
result.textContent=proof.join('|')},arguments:''' + json.dumps(names) + '};</script><script>'+js+'</script>',encoding='utf8')
        raw = subprocess.check_output([browser,'--headless','--no-first-run',f'--user-data-dir={root/"profile"}',
                                       '--virtual-time-budget=8000','--dump-dom',page.as_uri()],timeout=45)
        web = read_browser(raw,expected)
        return native,web


if __name__=='__main__':
    cli = argparse.ArgumentParser()
    cli.add_argument('folder',type=Path)
    cli.add_argument('sha',type=str.lower)
    cli.add_argument('--compiler',required=True)
    cli.add_argument('--browser',required=True)
    run(**vars(cli.parse_args()))
