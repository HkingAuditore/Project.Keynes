"""Execute vectors.cpp in a standalone browser WASM build, with no server or threads."""
from pathlib import Path
import argparse
import subprocess
import tempfile


def browser_test(browser, compiler, directory, name):
    with tempfile.TemporaryDirectory() as workspace:
        root=Path(workspace)
        js=root/'test.js'
        subprocess.run([compiler,'-O2','-std=c++17','-sENVIRONMENT=web','-sSINGLE_FILE=1','-sWASM_ASYNC_COMPILATION=0','-sEXIT_RUNTIME=1',
                        str(Path(__file__).with_name('vectors.cpp').resolve()),
                        '--embed-file',f'{name}.pkml@/model', '--embed-file',f'{name}.vectors@/vectors',
                        '-o',str(js)],cwd=directory,check=True)
        page=root/'test.html'
        page.write_text('''<!doctype html><meta charset=utf-8><body><pre id="result">pending</pre>
<script>window.onerror=(message)=>document.getElementById('result').textContent=message;
var Module={onExit:function(code){if(code)document.getElementById('result').textContent='exit '+code;},arguments:['/model','/vectors'],print:function(line){
 document.getElementById('result').textContent=line;}};</script><script>''' + js.read_text(encoding='utf8').replace('</script>',r'<\/script>') + '''</script>''',encoding='utf8')
        result=subprocess.run([browser,'--headless','--no-first-run',f'--user-data-dir={root/"profile"}',
                               '--virtual-time-budget=8000','--dump-dom',page.as_uri()],
                              stdout=subprocess.PIPE,check=True,timeout=45)
        if b'>PKML_OK vectors=' not in result.stdout:
            raise RuntimeError(result.stdout[:220])
        print(name, result.stdout.split(b'<pre id="result">')[1].split(b'</pre>')[0].decode())


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('directory',type=Path)
    p.add_argument('--browser',required=True)
    p.add_argument('--compiler',default='em++')
    args=p.parse_args()
    for name in ('linear','tiny','small'):
        browser_test(args.browser,args.compiler,args.directory,name)
