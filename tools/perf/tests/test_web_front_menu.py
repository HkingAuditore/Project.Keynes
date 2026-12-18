import subprocess
import unittest
from pathlib import Path
from tools import web_front_menu as front


class WebFrontMenuTests(unittest.TestCase):
    def test_menu_before_engine_and_cache_identity(self):
        html = '<body><div id="status"></div><script src="ProjectKeynes.js"></script>'
        html += "function displayFailureNotice(err) { } setStatusMode('hidden');</body>"
        worker = "const CACHE_VERSION = '1797301793|30241841';"
        a, b = front.patch(html, worker, '<div id="pk-front">A</div>')
        self.assertLess(a.index('id="pk-front"'), a.index('src="ProjectKeynes.js"'))
        self.assertNotEqual(worker, b)
        self.assertNotEqual(front.patch(html, worker, 'B')[1], b)
        for h, w in [(html * 2, worker), (a, b), ('', worker), (html, ''), (html, worker * 2),
                     (html.replace('hidden', 'other'), worker), (html.replace('displayFailureNotice', 'x'), worker)]:
            with self.assertRaises(ValueError):
                front.patch(h, w, 'C')

    def test_build_defaults_on_with_opt_out_before_manifest(self):
        build = (Path(front.__file__).parents[1] / 'scripts/Build-Web.cmd').read_text('utf8')
        self.assertIn('if /i not "%PK_WEB_FRONT_MENU%"=="0"', build)
        self.assertLess(build.index('web_world_pack.py'), build.index('web_front_menu.py'))
        self.assertLess(build.index('web_front_menu.py'), build.index('web_manifest.py" write'))

    def test_route_boundary(self):
        menu = (Path(front.__file__).parents[1] / 'Project/project-keynes/scripts/ui/main_menu.gd').read_text('utf8')
        code = menu.split('func _apply_web_entry_page()')[1].split('\nfunc ')[0]
        for name in ('_show_new_game()', '_show_load_game()', '_show_settings()'):
            self.assertIn(name, code)
        for name in ('_start_new_game', '_load_slot', 'GameFlow', 'callv(', 'call_deferred('):
            self.assertNotIn(name, code)

    def test_loading_stages_handoff_and_failure(self):
        template = Path(front.__file__).with_name('web').joinpath('pk_front_menu.html').read_text('utf8')
        self.assertNotIn('data-page', template)
        self.assertNotIn('<button', template)
        self.assertIn('role="status">正在加载游戏程序</div>', template)
        script = template.split('<script>')[1].split('</script>')[0]
        subprocess.run(['node', '-e', r"""
const assert = require('node:assert/strict');
function run(search) {
    let freed = false, focused = false, raf, error;
    let update;
    const note = {after(e){this.retry=e}}, detail = {};
    const progress = {removeAttribute(k){delete this[k]},remove(){this.removed=true}};
    const original = {hasAttribute(k){return k in this}};
    const root = {hidden:true, remove(){this.removed=true},
        querySelector(k){return {'.note':note,'.detail':detail,progress}[k]}};
    const document = {createElement(){return {}},getElementById(k){
        return {'pk-front':root,'status-progress':original,canvas:{focus(){focused=true}}}[k]}};
    const window = {addEventListener(k,f){error=f},removeEventListener(){error=null}};
    const location = {search,reload(){this.reloaded=true}};
    const requestAnimationFrame = f=>{raf=f};
    class MutationObserver {constructor(f){update=f} observe(){} disconnect(){freed=true}}
""" + script + r"""
    if(search){assert.ok(root.removed);assert.equal(window.pkTakeFrontPage,undefined);return;}
    assert.equal(root.hidden,false);
    return {window,note,detail,progress,original,update,location,fail(){error({target:{getAttribute(){return 'ProjectKeynes.js'}}})},
        finish(){raf();assert.ok(freed && focused && root.removed && !error);assert.equal(window.pkCloseFront,undefined)}};
}
run('?autotest=1');
const ui=run('');
ui.update();
assert.equal(ui.progress.value,undefined);
Object.assign(ui.original,{value:45000000,max:125000000});
ui.update();
assert.equal(ui.note.textContent,'正在下载游戏资源');
assert.equal(ui.detail.textContent,'45.0 / 125.0 MB · 36%');
assert.equal(ui.progress.value,45000000);
ui.original.value=ui.original.max;
ui.update();
assert.equal(ui.note.textContent,'正在初始化游戏');
assert.equal(ui.detail.textContent,'');
assert.equal(ui.progress.value,undefined);
ui.window.pkFrontShaders(true);
ui.window.pkFrontStarted();
assert.equal(ui.note.textContent,'正在编译着色器');
ui.window.pkFrontShaders(false);
assert.equal(ui.note.textContent,'正在打开主菜单');
assert.equal(ui.window.pkTakeFrontPage(),'home');
assert.equal(ui.window.pkTakeFrontPage,undefined);
ui.finish();
assert.equal(ui.window.pkFrontShaders,undefined);
assert.equal(ui.window.pkFrontStarted,undefined);
const bad=run('');
bad.fail();
assert.ok(bad.progress.removed);
bad.note.retry.onclick();
assert.equal(bad.location.reloaded,true);
"""], check=True)
