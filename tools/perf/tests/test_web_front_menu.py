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

    def test_one_shot_navigation_and_failure(self):
        template = Path(front.__file__).with_name('web').joinpath('pk_front_menu.html').read_text('utf8')
        script = template.split('<script>')[1].split('</script>')[0]
        subprocess.run(['node', '-e', r"""
const assert = require('node:assert/strict');
function run(search) {
    let freed = false, focused = false, raf, error;
    const buttons = ['new','load','settings'].map(page => ({dataset:{page},
        setAttribute(k,v){this[k]=v},remove(){this.removed=true}}));
    const note = {replaceChildren(){}, after(e){this.retry=e}};
    const root = {hidden:true, querySelectorAll(){return buttons},
        querySelector(k){return k==='progress'?{remove(){}}:note},remove(){this.removed=true}};
    const document = {createElement(){return {}},getElementById(k){
        return k==='pk-front'?root:{focus(){focused=true}}}};
    const window = {addEventListener(k,f){error=f},removeEventListener(){error=null}};
    const location = {search,reload(){this.reloaded=true}};
    const requestAnimationFrame = f=>{raf=f};
    class MutationObserver {observe(){} disconnect(){freed=true}}
""" + script + r"""
    if(search){assert.ok(root.removed);assert.equal(window.pkTakeFrontPage,undefined);return;}
    assert.equal(root.hidden,false);
    return {window,buttons,root,note,location,fail(){error({target:{getAttribute(){return 'ProjectKeynes.js'}}})},
        finish(){raf();assert.ok(freed && focused && root.removed && !error);assert.equal(window.pkCloseFront,undefined)}};
}
run('?autotest=1');
for(const page of ['new','settings','load','home']) {
    const ui=run('');ui.buttons[1].onclick();ui.buttons[0].onclick();
    assert.equal(ui.buttons[1]['aria-pressed'],'false');
    ui.root.onkeydown({key:'Escape'});ui.buttons[2].onclick();ui.buttons[2].onclick();
    ui.buttons.find(b=>b.dataset.page===page)?.onclick();
    assert.equal(ui.window.pkTakeFrontPage(),page);assert.equal(ui.window.pkTakeFrontPage,undefined);ui.finish();
}
const bad=run('');bad.fail();assert.ok(bad.buttons.every(b=>b.removed));bad.note.retry.onclick();
assert.equal(bad.location.reloaded,true);
"""], check=True)
