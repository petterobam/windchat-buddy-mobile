#!/usr/bin/env python3
"""Static contract for the one-command Android APK publishing script."""
from pathlib import Path
import os
import subprocess
import unittest

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / 'tooling/release-android.sh'


class ReleaseAndroidContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = SCRIPT.read_text()

    def test_script_is_executable_and_help_runs(self):
        self.assertTrue(os.access(SCRIPT, os.X_OK))
        result = subprocess.run([str(SCRIPT), '--help'], text=True, capture_output=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Build and publish a signed Android arm64 release APK', result.stdout)
        self.assertIn('--build-only', result.stdout)

    def test_release_key_and_runtime_are_checked(self):
        for required in (
            'app/android/key.properties',
            'CN=Android Debug',
            'check_runtime_bundle.py',
            'check_apk_runtime.py',
            'apksigner',
            'versionCode',
            'versionName',
        ):
            self.assertIn(required, self.source)

    def test_builds_through_the_existing_package_flow(self):
        self.assertIn('tooling/package-mobile.sh', self.source)
        self.assertIn('--android --release --abi', self.source)
        self.assertIn('--no-companion', self.source)
        self.assertIn('pub get --enforce-lockfile', self.source)

    def test_uploads_public_versioned_and_manifest_objects(self):
        for required in (
            'windchat-buddy-mobile.apk',
            'releases/$VERSION/$BUILD_NUMBER/windchat-buddy-mobile-$VERSION-arm64.apk',
            'upload/wind-chat/install/mobile/latest.json',
            'upload/wind-chat/install/mobile/releases/$VERSION/$BUILD_NUMBER/latest.json',
            'upload/wind-chat/install/mobile/update.json',
            'upload/wind-chat/install/mobile/releases/$VERSION/$BUILD_NUMBER/update.json',
            'PUBLIC_ANDROID_URL',
            'PUBLIC_LATEST_URL',
            'PUBLIC_UPDATE_URL',
        ):
            self.assertIn(required, self.source)

    def test_writes_an_identity_checked_branded_update_feed(self):
        for required in (
            'write_mobile_manifests.py',
            'com.huace.windchatbuddy.mobile',
            'Signer #1 certificate SHA-256 digest',
            '--package-name',
            '--signer-sha256',
            "asset['packageName']",
            "asset['signerSha256']",
        ):
            self.assertIn(required, self.source)

    def test_success_requires_public_http_200(self):
        self.assertIn('curl -fsSL -o /dev/null', self.source)
        self.assertIn('[[ "$APK_HTTP" == 200 ]]', self.source)
        self.assertIn('[[ "$LATEST_HTTP" == 200 ]]', self.source)
        self.assertIn('[[ "$UPDATE_HTTP" == 200 ]]', self.source)
        self.assertNotIn('set -x', self.source)

    def test_bump_is_dry_run_for_check_and_commits_only_the_pubspec(self):
        for required in (
            '--bump) BUMP=1',
            '--build-number "$BUILD_NUMBER" --dry-run',
            'bump_mobile_version.py',
            'ls-remote --tags',
            'commit --only',
            'git -C "$ROOT" tag -a',
            'git -C "$ROOT" push --atomic',
            'chore(release): mobile',
            "'version_bump':",
        ):
            self.assertIn(required, self.source)

    def test_release_never_opens_a_git_or_terminal_pager(self):
        for required in ('export PAGER=cat', 'export GIT_PAGER=cat', 'git --no-pager -C "$ROOT" diff --check'):
            self.assertIn(required, self.source)

    def test_local_env_template_has_android_publish_settings(self):
        example = (ROOT / '.env.example').read_text()
        for name in (
            'AIGC_WIND_CHAT_BACKEND',
            'AIGC_WIND_CHAT_ENV_FILE',
            'AIGC_WIND_CHAT_PYTHON',
            'MOBILE_ANDROID_URL',
            'MOBILE_LATEST_URL',
            'MOBILE_UPDATE_URL',
        ):
            self.assertIn(name, example)


if __name__ == '__main__':
    unittest.main()
