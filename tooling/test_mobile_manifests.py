#!/usr/bin/env python3
"""Tests for the public Mobile and in-app update manifests."""

from __future__ import annotations

import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
WRITER = ROOT / "tooling" / "write_mobile_manifests.py"


class MobileManifestTest(unittest.TestCase):
    def write(self, signer: bool) -> tuple[dict, dict, dict]:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            apk = root / "windchat-buddy-mobile-0.1.14-arm64.apk"
            apk.write_bytes(b"PK signed mobile apk")
            command = [
                sys.executable,
                str(WRITER),
                str(apk),
                "0.1.14",
                "2030501000",
                "https://cdn.example.com/windchat-buddy-mobile.apk",
                "https://cdn.example.com/releases/0.1.14/2030501000/windchat-buddy-mobile-0.1.14-arm64.apk",
                str(root),
                "--published-at",
                "2026-12-15T00:00:00+00:00",
                "--notes",
                "测试更新",
                "--package-name",
                "com.huace.windchatbuddy.mobile",
            ]
            if signer:
                command += ["--signer-sha256", "a" * 64]
            subprocess.run(command, check=True, capture_output=True, text=True)
            latest = json.loads((root / "latest.json").read_text(encoding="utf-8"))
            update = json.loads((root / "update.json").read_text(encoding="utf-8"))
            expected = hashlib.sha256(apk.read_bytes()).hexdigest()
            return latest, update, {"sha256": expected, "size": apk.stat().st_size}

    def test_writes_latest_and_identity_checked_update_feed(self) -> None:
        latest, update, expected = self.write(signer=True)
        self.assertEqual(latest["version"], "0.1.14")
        self.assertEqual(latest["android"]["sha256"], expected["sha256"])
        self.assertEqual(latest["android"]["signer_sha256"], "a" * 64)
        self.assertEqual(update["schema"], 1)
        self.assertEqual(update["version"], "0.1.14+2030501000")
        self.assertEqual(update["assets"]["arm64"]["size"], expected["size"])
        self.assertEqual(update["assets"]["arm64"]["sha256"], expected["sha256"])
        self.assertEqual(update["assets"]["arm64"]["packageName"], "com.huace.windchatbuddy.mobile")
        self.assertEqual(update["assets"]["arm64"]["signerSha256"], "a" * 64)
        self.assertTrue(update["assets"]["arm64"]["url"].startswith("https://cdn.example.com/releases/"))

    def test_build_only_manifest_can_omit_signer_until_apksigner_runs(self) -> None:
        latest, update, _ = self.write(signer=False)
        self.assertNotIn("signer_sha256", latest["android"])
        self.assertNotIn("signerSha256", update["assets"]["arm64"])


if __name__ == "__main__":
    unittest.main()
