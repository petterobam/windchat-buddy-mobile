#!/usr/bin/env python3
"""Seed sqlite3's device-IPA hook cache from a verified persistent copy.

`package:sqlite3` normally downloads `libsqlite3.arm64.ios.dylib` from a
GitHub release during the Xcode native-assets hook. Release builds clean
`.dart_tool` first, so that network fetch would otherwise run on every archive
and can break the release when GitHub closes the connection. Keep the exact
hash-verified asset under the user cache and restore it into the hook's
content-addressed path before `flutter build ipa` starts.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from urllib.parse import unquote, urlparse


ASSET_NAME = "libsqlite3.arm64.ios.dylib"
HOOK_FILE_NAME = "libsqlite3.dylib"


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", required=True, type=Path)
    parser.add_argument("--cache-root", required=True, type=Path)
    return parser.parse_args()


def sqlite3_root(config: Path) -> Path:
    data = json.loads(config.read_text())
    for package in data.get("packages", []):
        if not isinstance(package, dict) or package.get("name") != "sqlite3":
            continue
        raw = package.get("rootUri")
        if not isinstance(raw, str) or not raw:
            break
        parsed = urlparse(raw)
        if parsed.scheme == "file":
            return Path(unquote(parsed.path)).resolve()
        if parsed.scheme:
            break
        return (config.parent / raw).resolve()
    raise SystemExit(f"sqlite3 package is missing from {config}")


def asset_contract(package_root: Path) -> tuple[str, str]:
    hashes = (package_root / "lib/src/hook/asset_hashes.dart").read_text()
    expected = re.search(rf"'{re.escape(ASSET_NAME)}'\s*:\s*'([0-9a-f]{{64}})'", hashes)
    tag = re.search(r"const String\?\s+releaseTag\s*=\s*'([^']+)'", hashes)
    if expected is None or tag is None:
        raise SystemExit("installed sqlite3 package does not expose the iOS device asset hash/tag")
    return tag.group(1), expected.group(1)


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verified(path: Path, expected: str) -> bool:
    return path.is_file() and digest(path) == expected


def cached_asset(cache_root: Path, release_tag: str, expected: str) -> Path:
    target = cache_root / release_tag / ASSET_NAME
    if verified(target, expected):
        return target

    target.parent.mkdir(parents=True, exist_ok=True)
    url = f"https://github.com/simolus3/sqlite3.dart/releases/download/{release_tag}/{ASSET_NAME}"
    with tempfile.NamedTemporaryFile(dir=target.parent, prefix=f".{ASSET_NAME}.", delete=False) as handle:
        partial = Path(handle.name)
    try:
        command = [
            "curl", "-fL", "--retry", "5", "--retry-all-errors",
            "--connect-timeout", "20", "--max-time", "300",
            "--silent", "--show-error", "-o", str(partial), url,
        ]
        if subprocess.run(command, check=False).returncode != 0:
            raise SystemExit(f"could not download {url}; seed {target} manually and rerun")
        actual = digest(partial)
        if actual != expected:
            raise SystemExit(f"checksum mismatch for {url}: got {actual}, expected {expected}")
        os.replace(partial, target)
    finally:
        if partial.exists():
            partial.unlink()
    return target


def main() -> int:
    args = parse_args()
    package_root = sqlite3_root(args.config)
    release_tag, expected = asset_contract(package_root)
    destination = (
        args.config.parent
        / "hooks_runner/shared/sqlite3/build"
        / f"download-{expected[:8]}"
        / HOOK_FILE_NAME
    )
    if verified(destination, expected):
        print(f"sqlite3 iOS device asset already cached at {destination}")
        return 0

    source = cached_asset(args.cache_root, release_tag, expected)
    destination.parent.mkdir(parents=True, exist_ok=True)
    temporary = destination.with_name(f".{destination.name}.{os.getpid()}.tmp")
    try:
        shutil.copy2(source, temporary)
        os.replace(temporary, destination)
    finally:
        if temporary.exists():
            temporary.unlink()
    if not verified(destination, expected):
        raise SystemExit(f"seeded sqlite3 asset failed checksum verification: {destination}")
    print(f"seeded sqlite3 iOS device asset from {source} into {destination}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
