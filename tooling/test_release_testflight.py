#!/usr/bin/env python3
"""Static contract for the one-command TestFlight build/upload script."""
from pathlib import Path
import os
import subprocess
import unittest

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / 'tooling/release-testflight.sh'


class ReleaseTestFlightContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = SCRIPT.read_text()

    def test_script_is_executable_and_help_runs(self):
        self.assertTrue(os.access(SCRIPT, os.X_OK))
        result = subprocess.run([str(SCRIPT), '--help'], text=True, capture_output=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Build one iOS release IPA and upload it to TestFlight', result.stdout)
        self.assertIn('--build-only', result.stdout)

    def test_default_flow_builds_verifies_and_uploads(self):
        for required in (
            'tooling/build_number.py',
            'test-local-mode-contract.py',
            'prepare-engine.sh',
            'build ipa --release --no-pub',
            'verify-engine-payload.py',
            'altool --validate-app',
            'altool --upload-package',
        ):
            self.assertIn(required, self.source)

    def test_auth_is_selected_before_the_long_build(self):
        auth = self.source.index('if (( ! BUILD_ONLY )); then\n  select_auth')
        build = self.source.index('build ipa --release --no-pub')
        self.assertLess(auth, build)
        self.assertIn('@env:$password_env', self.source)
        self.assertNotIn('set -x', self.source)

    def test_local_env_file_is_loaded_and_cannot_be_committed(self):
        self.assertIn('ENV_FILE="${RELEASE_TESTFLIGHT_ENV_FILE:-$SCRIPT_ROOT/.env}"', self.source)
        self.assertIn('. "$ENV_FILE"', self.source)
        self.assertIn('readable by group/others', self.source)
        ignore = (ROOT / '.gitignore').read_text()
        self.assertIn('.env\n', ignore)
        self.assertIn('!.env.example', ignore)
        example = (ROOT / '.env.example').read_text()
        for name in ('ASC_API_KEY_ID', 'ASC_API_ISSUER_ID', 'ASC_API_PRIVATE_KEY_PATH'):
            self.assertIn(name, example)
        ignored = subprocess.run(
            ['git', '-C', str(ROOT), 'check-ignore', '--no-index', '-q', '.env'],
            timeout=10,
        )
        self.assertEqual(ignored.returncode, 0)

    def test_upload_never_polls_testflight_processing(self):
        self.assertNotRegex(self.source, r'xcrun altool[^\n]*--wait')
        self.assertIn('Processing was not polled', self.source)
        self.assertIn("'processing': 'not polled by request'", self.source)

    def test_release_output_has_a_verifiable_ledger(self):
        for required in (
            "'bundle_id': bundle",
            "'marketing_version': version",
            "'build_number': build",
            "'sha256': sha",
            "'git_commit': commit",
            "'git_dirty': dirty == 'true'",
            "'upload_status': upload",
        ):
            self.assertIn(required, self.source)


if __name__ == '__main__':
    unittest.main()
