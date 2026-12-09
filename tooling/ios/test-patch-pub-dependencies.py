#!/usr/bin/env python3
"""Offline regression for the pinned iOS dependency patcher."""
from __future__ import annotations

import json
import pathlib
import subprocess
import tempfile
import unittest

HERE = pathlib.Path(__file__).resolve().parent
SCRIPT = HERE / 'patch-pub-dependencies.py'
PACKAGE = 'flutter_webrtc'
VERSION = '1.7.0'
SOURCES = (
    'ios/flutter_webrtc/Sources/flutter_webrtc/FlutterWebRTCPlugin.m',
    'common/darwin/Classes/FlutterWebRTCPlugin.m',
)
UNPATCHED = '''    for (RTCDataChannel* dataChannel in peerConnection.dataChannels) {
      dataChannel.eventSink = nil;
    }'''
PATCHED = '''    for (RTCDataChannel* dataChannel in peerConnection.dataChannels.allValues) {
      if ([dataChannel respondsToSelector:@selector(setEventSink:)]) {
        dataChannel.eventSink = nil;
      }
    }'''


class PatchPubDependenciesTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.temp.name)
        self.package = self.root / 'pub-cache' / f'{PACKAGE}-{VERSION}'
        self.package.mkdir(parents=True)
        (self.package / 'pubspec.yaml').write_text(f'name: {PACKAGE}\nversion: {VERSION}\n')
        for relative in SOURCES:
            source = self.package / relative
            source.parent.mkdir(parents=True, exist_ok=True)
            source.write_text(
                '@implementation FlutterWebRTCPlugin\n'
                '- (void)detachFromEngineForRegistrar:(id)registrar {\n'
                f'{UNPATCHED}\n'
                '  _eventSink = nil;\n'
                '}\n'
                '@end\n'
            )
        self.config = self.root / 'app' / '.dart_tool' / 'package_config.json'
        self.config.parent.mkdir(parents=True)
        self.write_config(self.package.as_uri())

    def tearDown(self):
        self.temp.cleanup()

    def write_config(self, root_uri: str):
        self.config.write_text(json.dumps({'packages': [{'name': PACKAGE, 'rootUri': root_uri}]}))

    def run_patch(self):
        return subprocess.run(
            ['python3', '-B', str(SCRIPT), '--package-config', str(self.config)],
            text=True,
            capture_output=True,
            timeout=15,
        )

    def source(self, relative: str) -> str:
        return (self.package / relative).read_text()

    def test_patches_each_darwin_source_and_is_idempotent(self):
        first = self.run_patch()
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertIn('patched', first.stdout)
        for relative in SOURCES:
            text = self.source(relative)
            self.assertIn(PATCHED, text)
            self.assertNotIn(UNPATCHED, text)

        second = self.run_patch()
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertIn('already-patched', second.stdout)
        self.assertNotIn(': patched ios/', second.stdout)

    def test_refuses_an_unknown_flutter_webrtc_version(self):
        (self.package / 'pubspec.yaml').write_text(f'name: {PACKAGE}\nversion: 1.7.1\n')
        result = self.run_patch()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('not covered by the pinned 1.7.0', result.stderr)

    def test_refuses_an_unexpected_source(self):
        relative = SOURCES[0]
        (self.package / relative).write_text('// upstream changed the teardown path\n')
        result = self.run_patch()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('unexpected flutter_webrtc source', result.stderr)

    def test_refuses_a_missing_package_config(self):
        self.config.unlink()
        result = self.run_patch()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('flutter pub get --enforce-lockfile', result.stderr)


if __name__ == '__main__':
    unittest.main()
