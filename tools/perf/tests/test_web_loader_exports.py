import hashlib
import unittest
from pathlib import Path
from unittest.mock import patch

from tools import patch_web_pack as loader


class WebLoaderExports(unittest.TestCase):
    block = (
        'var _main=Module["_main"]=makeInvalidEarlyAccess("_main");'
        'var _fn=Module["_fn"]=makeInvalidEarlyAccess("_fn");'
        'function assignWasmExports(wasmExports){'
        'assert(typeof wasmExports["start"]!="undefined","missing Wasm export: start");'
        'assert(typeof wasmExports["fn"]!="undefined","missing Wasm export: fn");'
        '_main=Module["_main"]=createExportWrapper("start",2);'
        '_fn=Module["_fn"]=createExportWrapper("fn",0);}'
    )
    template = 'prefix;' + block + 'var wasmImports;function assignWasmImports(){}'

    def test_verified_block_keeps_order_names_and_aliases(self):
        with patch.object(loader, '_EXPORT_SHA256', hashlib.sha256(self.block.encode()).hexdigest()):
            result = loader.compact_exports(self.template)
            self.assertIn('for(const pkName of "start fn".split(" "))', result)
            self.assertIn('"missing Wasm export: "+pkName', result)
            self.assertIn('var _fn=pkEarly("_fn");', result)
            self.assertIn('_main=Module["_main"]=createExportWrapper("start",2);', result)
            self.assertIn('_fn=pkWrap("fn",0);', result)
            self.assertEqual(loader.compact_exports(result), result)
            for other in [self.template * 2, 'var pkEarly;' + self.template,
                          self.template.replace('"fn",0', '"fn",1'),
                          self.template.replace('function assignWasmImports', 'function other')]:
                self.assertEqual(loader.compact_exports(other), other)

    def test_unknown_template_is_untouched(self):
        self.assertEqual(loader.compact_exports(self.template), self.template)

    def test_release_opts_in(self):
        script = (Path(__file__).resolve().parents[3] / 'scripts/Build-Web.cmd').read_text('utf8')
        self.assertIn('--compact-exports', next(line for line in script.splitlines()
                                                if 'patch_web_pack.py' in line))
