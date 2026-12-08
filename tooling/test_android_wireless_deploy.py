#!/usr/bin/env python3
"""Contract tests for the Android Wi-Fi build/deploy entry point."""
from pathlib import Path
import json
import os
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "tooling" / "android-wireless-deploy.sh"


class AndroidWirelessDeployContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = SCRIPT.read_text(encoding="utf-8")

    def run_script(self, *args: str) -> subprocess.CompletedProcess[str]:
        env = dict(os.environ, ADB="/usr/bin/true")
        return subprocess.run(
            [str(SCRIPT), *args],
            cwd=ROOT,
            env=env,
            text=True,
            capture_output=True,
            timeout=20,
        )

    def test_script_is_executable_and_help_is_complete(self):
        self.assertTrue(os.access(SCRIPT, os.X_OK))
        result = self.run_script("--help")
        self.assertEqual(result.returncode, 0, result.stderr)
        for text in (
            "Build an Android APK, reconnect adb over Wi-Fi",
            "--pair HOST:PORT",
            "--no-build",
            "--dry-run",
        ):
            self.assertIn(text, result.stdout)

    def test_dry_run_uses_preserving_install_and_launches_the_product(self):
        result = self.run_script(
            "--dry-run",
            "--no-build",
            "--host",
            "192.0.2.10",
            "--apk",
            "/tmp/fixture.apk",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("adb connect 192.0.2.10:5555", result.stdout)
        self.assertIn("install -r -g /tmp/fixture.apk", result.stdout)
        self.assertIn("com.huace.windchatbuddy.mobile", result.stdout)
        self.assertNotIn("uninstall", result.stdout)

    def test_pairing_code_is_not_printed(self):
        result = self.run_script(
            "--dry-run",
            "--no-build",
            "--pair",
            "192.0.2.10:37123",
            "--pair-code",
            "123456",
            "--host",
            "192.0.2.10:5555",
            "--apk",
            "/tmp/fixture.apk",
            "--no-install",
            "--no-launch",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("adb pair 192.0.2.10:37123 <pair-code>", result.stdout)
        self.assertNotIn("123456", result.stdout)

    def test_pair_arguments_must_be_complete(self):
        result = self.run_script("--pair", "192.0.2.10:37123", "--dry-run")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("--pair and --pair-code", result.stderr)

    def test_wireless_setup_reuses_existing_build_flow(self):
        for required in (
            'tooling/build-apk.sh" "${build_args[@]}"',
            "PUB_HOSTED_URL=https://pub.flutter-io.cn",
            "adb tcpip",
            'adb connect',
            "install -r -g",
            "android.intent.category.LAUNCHER",
            "mdns services",
        ):
            self.assertIn(required, self.source)

    def test_real_flow_connects_installs_and_launches_with_adb(self):
        with tempfile.TemporaryDirectory(prefix="android-wireless-test-") as tmp:
            root = Path(tmp)
            fake_adb = root / "adb"
            calls = root / "calls.jsonl"
            apk = root / "fixture.apk"
            apk.write_bytes(b"apk")
            fake_adb.write_text(
                f"""#!/usr/bin/env python3
import json, os, pathlib, sys
root = pathlib.Path({str(root)!r})
args = sys.argv[1:]
with (root / 'calls.jsonl').open('a') as out:
    out.write(json.dumps(args) + '\\n')
if args == ['devices']:
    print('List of devices attached')
    print('phone\\tdevice')
    if (root / 'connected').exists():
        print('192.0.2.10:5555\\tdevice')
elif args == ['connect', '192.0.2.10:5555']:
    (root / 'connected').write_text('yes')
    print('connected to 192.0.2.10:5555')
elif 'install' in args:
    print('Success')
elif args[-3:] == ['shell', 'am', 'force-stop']:
    pass
elif 'monkey' in args:
    pass
elif 'dumpsys' in args:
    print('    versionName=9.9.9')
    print('    versionCode=2099999999')
elif args == ['--help']:
    print('fake adb')
else:
    pass
""",
                encoding="utf-8",
            )
            fake_adb.chmod(0o755)
            env = dict(os.environ, ADB=str(fake_adb))
            result = subprocess.run(
                [
                    str(SCRIPT),
                    "--no-build",
                    "--apk",
                    str(apk),
                    "--serial",
                    "phone",
                    "--host",
                    "192.0.2.10",
                ],
                cwd=ROOT,
                env=env,
                text=True,
                capture_output=True,
                timeout=20,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("Android wireless deploy complete", result.stdout)
            self.assertIn("9.9.9 (2099999999)", result.stdout)
            recorded = [json.loads(line) for line in calls.read_text().splitlines()]
            self.assertIn(["connect", "192.0.2.10:5555"], recorded)
            self.assertIn(
                ["-s", "192.0.2.10:5555", "install", "-r", "-g", str(apk)],
                recorded,
            )
            self.assertIn(
                ["-s", "192.0.2.10:5555", "shell", "am", "force-stop", "com.huace.windchatbuddy.mobile"],
                recorded,
            )


if __name__ == "__main__":
    unittest.main()
