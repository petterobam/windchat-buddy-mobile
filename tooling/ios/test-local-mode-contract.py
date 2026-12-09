#!/usr/bin/env python3
"""Lock the repository rule that local DSH mode may never silently disappear."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


def read(relative: str) -> str:
    return (ROOT / relative).read_text()


class LocalModeContract(unittest.TestCase):
    def test_agent_rule_is_unconditional_and_names_evidence(self):
        agents = read('AGENTS.md')
        self.assertIn('## Local DSH mode is a blocking product invariant', agents)
        for required in (
            'every debug, Simulator, device, TestFlight and release build',
            'remote-only package is never an acceptable fallback',
            'must fail closed',
            'tooling/ios/test-local-mode-contract.py',
            'integration_test/ios_local_ui_check.dart',
            'verify-engine-payload.py',
            'do not claim completion',
        ):
            self.assertIn(required, agents)

    def test_build_helper_prepares_local_engine_before_flutter(self):
        build = read('tooling/ios/build.sh')
        prepare = build.index('tooling/ios/prepare-engine.sh')
        patch = build.index('patch-pub-dependencies.py')
        flutter = build.index('flutter build ios "$@"')
        self.assertLess(prepare, flutter)
        self.assertLess(patch, flutter)
        self.assertIn('app/ios/Engine/.ready', build)

    def test_xcode_embed_phase_has_no_remote_only_bypass(self):
        embed = read('tooling/ios/embed-engine.sh')
        self.assertIn("app/ios/Engine isn't prepared", embed)
        self.assertIn('this build would have no local DSH runtime', embed)
        self.assertNotIn('remote hosts only', embed)
        self.assertNotIn('DSH_ALLOW_REMOTE_ONLY_IOS', embed)

    def test_ci_runs_the_real_first_run_local_mode_gate(self):
        workflow = read('.github/workflows/ios-compile.yml')
        self.assertIn('flutter test integration_test/ios_local_ui_check.dart', workflow)
        self.assertIn('-d "$DSH_SIMULATOR"', workflow)

    def test_ui_gate_proves_local_is_present_and_reaches_running(self):
        ui = read('app/integration_test/ios_local_ui_check.dart')
        self.assertIn("runtime-option-local", ui)
        self.assertIn("这台设备暂时不能在本机运行 DSH", ui)
        self.assertIn("status['phase'] == 'running'", ui)
        self.assertIn("runtime['phase'], 'running'", ui)

    def test_cross_platform_guide_does_not_deny_ios_local_mode(self):
        guide = read('docs/09-cross-platform-delivery.md')
        self.assertNotIn('不在 iOS 上运行本地 DSH 引擎', guide)
        self.assertIn('arm64 Simulator/真机必须保留，阻塞发布', guide)


if __name__ == '__main__':
    unittest.main()
