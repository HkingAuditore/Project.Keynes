import shutil
import subprocess
import unittest
from pathlib import Path

from tools.patch_web_pack import patch_loader


class WebPackOwnership(unittest.TestCase):
    # Minimal release template excerpts. Only a fetch result can be handed off.
    template = """copy_to_fs:function(path,buffer){FS.writeFile(path,new Uint8Array(buffer))}
        if (typeof pathOrBuffer === 'string') {
            return this.loadPromise(pathOrBuffer, fileSize).then(function (buf) {
                me.preloadedFiles.push({
                    path: destPath || pathOrBuffer,
                    buffer: buf,
                });
            });
        } else { this.preloadedFiles.push({path: destPath, buffer: pathOrBuffer}); }
        me.rtenv['copyToFS'](file.path, file.buffer);
        this.rtenv['copyToFS'](path, buffer);
        FS.write(stream,data,0,data.byteLength,undefined,opts.canOwn)
        node.contents=buffer.subarray(offset,offset+length)
        """

    def test_private_download_only(self):
        updated = patch_loader(self.template)
        self.assertIn('canOwn:', updated)
        self.assertIn('file.pkDownloadedPack === true', updated)
        self.assertIn('pathOrBuffer === \'ProjectKeynes.pck\'', updated)
        self.assertIn('path: destPath, buffer: pathOrBuffer', updated)
        self.assertIn("this.rtenv['copyToFS'](path, buffer);", updated)
        self.assertEqual(patch_loader(updated), updated)

    def test_unknown_or_partial_template_stays_intact(self):
        for token in ['opts.canOwn', 'buffer.subarray', 'buffer: buf,', 'file.path, file.buffer',
                      'copy_to_fs:function', 'FS.writeFile(path,new Uint8Array(buffer))',
                      'this.loadPromise(pathOrBuffer, fileSize)']:
            with self.subTest(token=token):
                altered = self.template.replace(token, 'unknown')
                self.assertEqual(patch_loader(altered), altered)
        doubled = self.template * 2
        self.assertEqual(patch_loader(doubled), doubled)

    def test_export_before_manifest(self):
        build = (Path(__file__).resolve().parents[3] / 'scripts/Build-Web.cmd').read_text('utf8')
        self.assertLess(build.index('patch_web_pack.py'), build.index('web_manifest.py" write'))


class WebHeapGrowth(unittest.TestCase):
    # The complete release function is pinned to detect template drift.
    template = (
        'var _emscripten_resize_heap=requestedSize=>{'
        'var oldSize=(growMemViews(),HEAPU8).length;requestedSize>>>=0;'
        'if(requestedSize<=oldSize){'
        'return false}'
        'var maxHeapSize=getHeapMax();'
        'if(requestedSize>maxHeapSize){'
        'err(`Cannot enlarge memory, requested ${requestedSize} bytes, but the limit is ${maxHeapSize} bytes!`);'
        'return false}'
        'for(var cutDown=1;cutDown<=4;cutDown*=2){'
        'var overGrownHeapSize=oldSize*(1+.2/cutDown);'
        'overGrownHeapSize=Math.min(overGrownHeapSize,requestedSize+100663296);'
        'var newSize=Math.min(maxHeapSize,alignMemory(Math.max(requestedSize,overGrownHeapSize),65536));'
        'var replacement=growMemory(newSize);'
        'if(replacement){'
        'return true}}'
        'err(`Failed to grow the heap from ${oldSize} bytes to ${newSize} bytes, not enough memory!`);'
        'return false};'
        '_emscripten_resize_heap.sig="ip";'
    )

    @unittest.skipUnless(shutil.which('node'), 'requires Node.js')
    def test_requested_size_alignment_and_allocation_failure(self):
        from tools.patch_web_pack import bound_heap_growth
        script = bound_heap_growth(self.template) + r"""
        const assert = require('node:assert/strict');
        const MiB = 1048576, page = 65536;
        const HEAPU8 = {length: 512 * MiB}, growMemViews = () => {}, err = () => {};
        const getHeapMax = () => 2048 * MiB, alignMemory = (n, p) => Math.ceil(n/p)*p;
        const attempts = [];
        let accept = 3;
        function growMemory(n) { return attempts.push(n) === accept; }
        assert.equal(_emscripten_resize_heap(512 * MiB), false);
        assert.equal(_emscripten_resize_heap(2048 * MiB + 1), false);
        assert.deepEqual(attempts, []);
        assert.equal(_emscripten_resize_heap(512 * MiB + 1), true);
        assert.deepEqual(attempts, [528, 520, 512].map(n => n * MiB + page));
        attempts.length = 0;
        accept = 1;
        assert.equal(_emscripten_resize_heap(900 * MiB), true);
        assert.deepEqual(attempts, [900 * MiB]);
        attempts.length = 0;
        accept = 0;
        assert.equal(_emscripten_resize_heap(513 * MiB), false);
        assert.deepEqual(attempts, [529, 521, 513].map(n => n * MiB));
        """
        subprocess.run(['node', '-e', script], check=True)

    def test_release_heap_growth(self):
        from tools.patch_web_pack import bound_heap_growth
        updated = bound_heap_growth(self.template)
        self.assertEqual(updated, self.template.replace(
            'requestedSize+100663296', 'requestedSize+(cutDown===4?0:16777216/cutDown)'))
        self.assertEqual(bound_heap_growth(updated), updated)
        build = (Path(__file__).resolve().parents[3] / 'scripts/Build-Web.cmd').read_text('utf8')
        self.assertIn('--compact-exports --bound-heap-growth', build)

    def test_unknown_or_ambiguous_heap_function_is_preserved(self):
        from tools.patch_web_pack import bound_heap_growth
        for text in ('', self.template * 2, self.template[:-10],
                     self.template.replace('65536', '32768'), self.template.replace('cutDown', 'step')):
            with self.subTest(text=text[:40]):
                self.assertEqual(bound_heap_growth(text), text)
