import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools import subset_fonts as fonts


class WebFontImport(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.font = self.root / 'sample.ttf'
        self.font.write_bytes(b'test font')
        self.rel = 'assets/fonts/sample.ttf'
        entry = fonts.FontEntry(self.font, self.rel, self.font, '', '', self.font, self.font)
        self.plan = fonts.FontPlan(entry, self.font, None, '中A', 2)

    def test_subset_import_is_serial_and_preserves_parameters(self):
        def run(args, log_path):
            stage = Path(args[args.index('--path') + 1])
            config = (stage / 'project.godot').read_text(encoding='utf8')
            self.assertIn('[editor]\nimport/use_multiple_threads=false', config)
            params = (stage / 'fonts/sample.ttf.import').read_text(encoding='utf8')
            self.assertIn('hinting=1', params)
            dest = stage / '.godot/imported/sample.ttf-subset.fontdata'
            dest.parent.mkdir(parents=True)
            dest.write_bytes(b'imported')
            return 0

        self.plan.entry.params_block = 'hinting=1\n'
        with patch.object(fonts, 'run_godot', side_effect=run):
            result = fonts.import_subsets_with_godot(self.root, Path('godot'), [self.plan], False)
        self.assertEqual(result[self.rel].read_bytes(), b'imported')

    def probe(self, rc, output):
        def run(args, log_path, timeout):
            log_path.write_text(output, encoding='utf8')
            return rc

        with patch.object(fonts, 'run_godot', side_effect=run):
            fonts.probe_subsets_with_godot(self.root, Path('godot'), self.root,
                                          [self.plan], {self.rel: self.font})

    def test_probe_checks_every_character(self):
        self.probe(0, 'PROBE_RESULT checked=2 missing=0\n')

    def test_probe_rejects_missing_or_incomplete_results(self):
        valid = 'PROBE_RESULT checked=2 missing=0\n'
        for rc, text in [(0, ''), (1, valid), (0, valid * 2), (0, valid + 'PROBE_ERROR failed'),
                         (0, 'PROBE_RESULT checked=1 missing=0'),
                         (0, 'PROBE_RESULT checked=2 missing=01'),
                         (0, 'PROBE_RESULT checked=2 missing=1')]:
            with self.subTest(rc=rc, text=text), self.assertRaises(SystemExit):
                self.probe(rc, text)
