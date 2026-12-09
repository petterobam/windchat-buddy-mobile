#!/usr/bin/env python3
"""Tests for automatic mobile patch-version bumps."""
import importlib.util
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location('bump_mobile', ROOT / 'tooling/bump_mobile_version.py')
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class BumpMobileVersionTests(unittest.TestCase):
    def write(self, text):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        path = Path(temp.name) / 'pubspec.yaml'
        path.write_text(text)
        return path

    def test_patch_version_and_build_number_are_updated(self):
        path = self.write('name: app\nversion: 0.1.4+2030490000\n')
        result = MODULE.bump(path, 2030493489)
        self.assertEqual(result['new_version'], '0.1.5')
        self.assertEqual(result['build_number'], 2030493489)
        self.assertEqual(path.read_text(), 'name: app\nversion: 0.1.5+2030493489\n')

    def test_dry_run_does_not_write(self):
        original = 'name: app\nversion: 1.2.3+100\n'
        path = self.write(original)
        result = MODULE.bump(path, 101, dry_run=True)
        self.assertEqual(result['new_version'], '1.2.4')
        self.assertEqual(path.read_text(), original)

    def test_build_number_must_increase(self):
        path = self.write('version: 1.2.3+100\n')
        with self.assertRaisesRegex(ValueError, 'must be greater'):
            MODULE.bump(path, 100)

    def test_prerelease_is_replaced_by_next_patch(self):
        path = self.write('version: 2.4.1-beta.2+50\n')
        result = MODULE.bump(path, 51)
        self.assertEqual(result['new_version'], '2.4.2')


if __name__ == '__main__':
    unittest.main()
