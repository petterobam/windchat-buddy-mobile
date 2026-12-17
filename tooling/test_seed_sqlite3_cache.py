#!/usr/bin/env python3
"""Verify the persistent sqlite3 hook cache seeding path without network IO."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from urllib.parse import quote


ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "tooling/ios/seed_sqlite3_cache.py"
ASSET = "libsqlite3.arm64.ios.dylib"


class SeedSqlite3CacheTest(unittest.TestCase):
    def test_verified_persistent_asset_is_copied_to_the_hook_cache(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            package = root / "pub-cache/sqlite3-3.9.3"
            hashes = package / "lib/src/hook/asset_hashes.dart"
            hashes.parent.mkdir(parents=True)
            data = b"synthetic verified sqlite3 ios arm64 asset\n"
            digest = hashlib.sha256(data).hexdigest()
            hashes.write_text(
                "const String? releaseTag = 'sqlite3-3.9.3';\n"
                f"const assetNameToSha256Hash = {{'{ASSET}': '{digest}'}};\n"
            )
            app = root / "app"
            tool = app / ".dart_tool"
            tool.mkdir(parents=True)
            config = tool / "package_config.json"
            config.write_text(json.dumps({
                "configVersion": 2,
                "packages": [{
                    "name": "sqlite3",
                    "rootUri": package.as_uri(),
                    "packageUri": "lib/",
                }],
            }))
            cache = root / "cache"
            cached = cache / "sqlite3-3.9.3" / ASSET
            cached.parent.mkdir(parents=True)
            cached.write_bytes(data)

            result = subprocess.run(
                [sys.executable, str(SCRIPT), "--config", str(config), "--cache-root", str(cache)],
                text=True,
                capture_output=True,
            )

            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            destination = (
                tool / "hooks_runner/shared/sqlite3/build" / f"download-{digest[:8]}" / "libsqlite3.dylib"
            )
            self.assertEqual(destination.read_bytes(), data)


if __name__ == "__main__":
    unittest.main()
