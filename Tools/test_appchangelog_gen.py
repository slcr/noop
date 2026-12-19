#!/usr/bin/env python3
"""Pins what appchangelog-gen.py writes into AppChangelog.swift: the entry's shape, and that re-running
after editing the headline updates the entry instead of leaving it stale or duplicating it.
"""
import importlib.util
import pathlib
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location("acg", ROOT / "Tools/appchangelog-gen.py")
acg = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(acg)

ANCHOR = "static let releases: [Release] = [\n"
HEAD = 'enum AppChangelog {\n    static let currentVersion = "0.0.0"\n    ' + ANCHOR
TAIL = "    ]\n}\n"
OLD = {"title": "Old headline", "date": "July 2026", "items": ['**One.** A "quoted" thing.']}


class AppChangelogGenTests(unittest.TestCase):

    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.path = pathlib.Path(self.dir.name) / "AppChangelog.swift"

    def tearDown(self):
        self.dir.cleanup()

    def apply(self, wn):
        acg.apply(self.path, ANCHOR, acg.sw_block("9.9.9", wn), "9.9.9",
                  r'(static let currentVersion = ")[^"]*(")', r"\g<1>9.9.9\g<2>",
                  title_line=f'title: "{acg.esc_sw(wn["title"])}",')
        return self.path.read_text()

    def test_block_escapes_quotes(self):
        self.assertIn(r'"**One.** A \"quoted\" thing."', acg.sw_block("9.9.9", OLD))

    def test_new_entry_is_inserted_and_version_bumped(self):
        self.path.write_text(HEAD + TAIL)
        out = self.apply(OLD)
        self.assertEqual(1, out.count('version: "9.9.9"'))
        self.assertIn('static let currentVersion = "9.9.9"', out)

    def test_existing_entry_gets_its_title_updated_without_duplicating(self):
        self.path.write_text(HEAD + acg.sw_block("9.9.9", OLD) + TAIL)
        out = self.apply({**OLD, "title": "New headline"})
        self.assertEqual(1, out.count('version: "9.9.9"'))
        self.assertIn('title: "New headline",', out)
        self.assertNotIn("Old headline", out)

    def test_unchanged_title_is_left_alone(self):
        self.path.write_text(HEAD + acg.sw_block("9.9.9", OLD) + TAIL)
        out = self.apply(OLD)
        self.assertEqual(1, out.count('title: "Old headline",'))

    def test_anchor_matches_the_shipping_file(self):
        self.assertIn(ANCHOR, acg.SW.read_text())


if __name__ == "__main__":
    unittest.main()
