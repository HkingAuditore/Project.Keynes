import subprocess
import unittest
from pathlib import Path

from tools import patch_web_pack as loader


class BaseFragmentTests(unittest.TestCase):
    template = ('var _emscripten_glShaderSource=(shader,count,string,length)=>{'
                'var source=GL.getSource(shader,count,string,length);'
                'GLctx.shaderSource(GL.shaders[shader],source)};_emscripten_glShaderSource.sig=')

    def test_release_export_opts_in(self):
        build = (Path(loader.__file__).parents[1] / 'scripts/Build-Web.cmd').read_text('utf8')
        self.assertIn('--trim-base-fragments', next(line for line in build.splitlines()
                                                   if 'patch_web_pack.py' in line))

    def test_verified_template_only(self):
        patched = loader.trim_base_fragments(self.template)
        self.assertNotEqual(patched, self.template)
        self.assertEqual(loader.trim_base_fragments(patched), patched)
        for text in [self.template * 2, self.template.replace('GL.getSource', 'other'),
                     self.template + 'var _emscripten_glShaderSource=', '']:
            self.assertEqual(loader.trim_base_fragments(text), text)

    def test_mesh_only_shader_consumers(self):
        # If one of these moves to a rectangle, its base fragment is visible.
        # Recheck the WebGL capture and remove its pin before changing the draw path.
        scripts = Path(loader.__file__).parents[1] / 'Project/project-keynes/scripts/rendering'
        for name, assignment in [
                ('fog_of_war_layer', '_mesh_inst = MeshInstance2D.new()'),
                ('data_overlay_layer', '_mesh_inst = MeshInstance2D.new()'),
                ('building_visual_layer', '_macro_quad = MeshInstance2D.new()'),
                ('weather_layer_render_step', 'layer._overlay_quad = MeshInstance2D.new()'),
                ('weather_cell_curtains', 'var mmi := MultiMeshInstance2D.new()'),
                ('resource_ground_cover', '_mesh_inst = MeshInstance2D.new()'),
                ('resource_ground_cover', '_multi_mesh_inst = MultiMeshInstance2D.new()')]:
            with self.subTest(script=name, assignment=assignment):
                self.assertIn(assignment, (scripts / (name + '.gd')).read_text('utf8'))

    def test_only_pinned_non_instanced_fragment_is_trimmed(self):
        helper = (Path(loader.__file__).parent / 'web/pk_base_fragment.js').read_text('utf8')
        subprocess.run(['node', '-e', helper + r'''
const assert = require('node:assert/strict');
const head = '#version 300 es\n#define DISABLE_LIGHTING\n#define MATERIAL_UNIFORMS_USED\n';
const body = 'layout(location = 0) out vec4 frag_color;\nvoid main() {frag_color=vec4(1.0);}';
const source = head + body;
const pinned = {[source.length]:pkFragmentHash(source)};
assert.ok(pkBaseFragment(source,pinned).endsWith('void main(){frag_color=vec4(0.0);}'));
assert.equal(pkBaseFragment(source),source);
assert.equal(pkBaseFragment(source.replace('1.0','0.5'),pinned),source.replace('1.0','0.5'));
for(const s of [head+'#define USE_INSTANCING\n'+body,head+'#define USE_ATTRIBUTES\n'+body,
                head+'#define USE_ATTRIBUTES\n#define USE_INSTANCING\n'+body,
                head+'void main() {}',source+'void main() {}',source.replace('main','other')]){
    assert.equal(pkBaseFragment(s,{[s.length]:pkFragmentHash(s)}),s);
}
'''], check=True)
