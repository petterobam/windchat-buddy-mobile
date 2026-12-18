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
        self.assertIn('Build one iOS release IPA, upload it, and add it', result.stdout)
        self.assertIn('--build-only', result.stdout)
        self.assertIn('--group-only', result.stdout)
        self.assertIn('--push-version', result.stdout)

    def test_default_flow_builds_verifies_and_uploads(self):
        for required in (
            'tooling/build_number.py',
            'test-local-mode-contract.py',
            'patch-pub-dependencies.py',
            'prepare-engine.sh',
            'build ipa --release --no-pub',
            'verify-engine-payload.py',
            'altool --validate-app',
            'altool --upload-package',
            '"$PYTHON" -B "$ROOT/tooling/appstore_testflight_group.py"',
            'bump_mobile_version.py',
            'ls-remote --tags',
        ):
            self.assertIn(required, self.source)

    def test_push_version_rebases_only_the_release_commit_after_remote_advance(self):
        for required in (
            'PUSH_VERSION=1',
            '--push-version requires --build-number',
            'push_release_version_atomic',
            'git -C "$ROOT" fetch --quiet "$remote" "$branch"',
            'rebase --onto "$remote_tip" "$bump_base" "$bump_commit"',
            'git -C "$ROOT" tag -d "$tag"',
            'Reusing local release tag',
            'resume_release_push',
        ):
            self.assertIn(required, self.source)
        push = self.source.index('if (( PUSH_VERSION )); then')
        processing = self.source.index('PROCESSING_STATE="not-uploaded"')
        self.assertLess(push, processing)

    def test_group_only_resumes_without_rebuilding_or_reuploading(self):
        for required in (
            'GROUP_ONLY=0',
            '--group-only) GROUP_ONLY=1',
            '--group-only requires --build-number',
            'if (( GROUP_ONLY )); then',
            'group-$BUILD_NUMBER',
            'Resuming TestFlight group assignment',
            'The uploaded build was not changed',
        ):
            self.assertIn(required, self.source)
        group_only = self.source.index('GROUP_DIR="$OUTPUT_ROOT/group-$BUILD_NUMBER"')
        build = self.source.index('build ipa --release --no-pub')
        upload = self.source.index('altool --upload-package')
        self.assertLess(group_only, build)
        self.assertLess(group_only, upload)

    def test_group_failure_tells_the_operator_how_to_resume(self):
        self.assertIn(
            'release-testflight.sh --group-only --build-number $BUILD_NUMBER',
            self.source,
        )

    def test_auth_is_selected_before_the_long_build(self):
        auth = self.source.index('if (( ! BUILD_ONLY && ! PUSH_VERSION )); then\n  select_auth')
        build = self.source.index('build ipa --release --no-pub')
        self.assertLess(auth, build)
        self.assertIn('automatic TestFlight group assignment requires', self.source)
        self.assertNotIn('set -x', self.source)

    def test_build_stamps_the_dart_runtime_version(self):
        build = self.source.index('build ipa --release --no-pub')
        block = self.source[build:build + 500]
        self.assertIn('--dart-define=DSH_APP_VERSION=$VERSION+$BUILD_NUMBER', block)

    def test_release_seeds_the_pinned_sqlite3_ios_asset_before_archiving(self):
        resolve = self.source.index('pub get --enforce-lockfile')
        seed = self.source.index('seed_sqlite3_cache.py')
        build = self.source.index('build ipa --release --no-pub')
        self.assertLess(resolve, seed)
        self.assertLess(seed, build)
        self.assertIn('SQLITE3_ASSET_CACHE', self.source)

    def test_pinned_darwin_patch_runs_after_resolution_and_before_the_build(self):
        resolve = self.source.index('pub get --enforce-lockfile')
        patch = self.source.index('patch-pub-dependencies.py')
        build = self.source.index('build ipa --release --no-pub')
        self.assertLess(resolve, patch)
        self.assertLess(patch, build)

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

    def test_upload_assigns_the_configured_group_without_altool_wait(self):
        self.assertNotRegex(self.source, r'xcrun altool[^\n]*--wait')
        for required in (
            'ASC_APP_ID',
            'ASC_BETA_GROUP_ID',
            'ASC_BETA_GROUP_NAME',
            'uploaded-and-grouped',
            'Build state: VALID',
            'testflight_group',
        ):
            self.assertIn(required, self.source)


    def test_group_wait_is_the_last_remote_operation_after_version_push(self):
        upload = self.source.index('note "Uploading to TestFlight"')
        commit = self.source.index('commit_release_version "uploaded"')
        wait = self.source.index('note "Waiting for build $BUILD_NUMBER and adding TestFlight group')
        self.assertLess(upload, commit)
        self.assertLess(commit, wait)
        self.assertNotIn('commit_release_version "uploaded-and-grouped"', self.source)

    def test_release_never_opens_a_git_or_terminal_pager(self):
        for required in ('export PAGER=cat', 'export GIT_PAGER=cat', 'git --no-pager -C "$ROOT" diff --check'):
            self.assertIn(required, self.source)

    def test_bump_is_dry_run_for_check_and_commits_only_the_pubspec(self):
        for required in (
            '--bump) BUMP=1',
            '--build-number "$BUILD_NUMBER" --dry-run',
            'commit --only',
            'git -C "$ROOT" tag -a',
            'git -C "$ROOT" push --atomic',
            'chore(release): mobile',
            'PUSH_STATUS="pushed"',
        ):
            self.assertIn(required, self.source)

    def test_clean_gate_runs_before_the_version_bump_mutates_the_worktree(self):
        dirty = self.source.index('DIRTY_STATUS="$(git -C "$ROOT" status --porcelain)"')
        bump = self.source.index('BUMP_BACKUP="$(mktemp')
        build = self.source.index('build ipa --release --no-pub')
        self.assertLess(dirty, bump)
        self.assertLess(dirty, build)

    def test_release_output_has_a_verifiable_ledger(self):
        for required in (
            "'bundle_id': bundle",
            "'marketing_version': version",
            "'build_number': build",
            "'sha256': sha",
            "'git_commit': commit",
            "'git_dirty': dirty == 'true'",
            "'upload_status': upload",
            "'testflight_group':",
            "'version_bump':",
        ):
            self.assertIn(required, self.source)

    def test_release_cleans_generated_build_products_and_checks_free_space(self):
        for required in (
            'clean_stale_build_outputs',
            '"$FLUTTER_BIN" clean',
            '"$HOME/Library/Developer/Xcode/DerivedData"/Runner-*',
            'WorkspacePath',
            'DSH_IOS_MIN_FREE_GB:-15',
            'not enough free space',
        ):
            self.assertIn(required, self.source)
        cleanup = self.source.index('clean_stale_build_outputs\n  FREE_KB')
        bump = self.source.index('BUMP_BACKUP="$(mktemp')
        build = self.source.index('build ipa --release --no-pub')
        self.assertLess(cleanup, bump)
        self.assertLess(cleanup, build)


if __name__ == '__main__':
    unittest.main()
