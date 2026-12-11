#!/usr/bin/env python3
"""Reject an iOS app or IPA that cannot provide the on-device DSH runtime.

Local DSH is a blocking invariant for Debug, Simulator, device and release
builds. Its first-run "本机" entry is disabled when dsh-runtime/runtime.zip or
any of the dlopened frameworks is missing. Keep this check beside every build
and archive gate so an app cannot silently regress to remote-only.
"""
from __future__ import annotations

import argparse
import io
import json
import sys
import zipfile
from pathlib import Path

RUNTIME = "dsh-runtime/runtime.zip"
FRAMEWORKS = (
    "Frameworks/NodeMobile.framework/NodeMobile",
    "Frameworks/DshNodeHost.framework/DshNodeHost",
    "Frameworks/DshFlock.framework/DshFlock",
    "Frameworks/DshRequireBuiltin.framework/DshRequireBuiltin",
    "Frameworks/DshGuest.framework/DshGuest",
    "Frameworks/DshGuestBridge.framework/DshGuestBridge",
)
PHONE_FILES = tuple(f"dsh-runtime/phone/{name}" for name in (
    "actions.mjs", "bridge.mjs", "plugin.mjs", "descriptions.mjs", "catalog.json",
))
REQUIRED_RUNTIME_ENTRIES = (
    "node_modules/@deepseek-ai/dsh/lib/bin.js",
    "node_modules/@deepseek-ai/dsh/package.json",
    "node_modules/@windchat/builtin-generation/package.json",
    "node_modules/@windchat/builtin-generation/cordis.patch.yml",
    "node_modules/@windchat/builtin-generation/lib/image-generation.js",
    "node_modules/@windchat/builtin-generation/lib/video-generation.js",
    "node_modules/@windchat/builtin-generation/assets/image-models.json",
    "node_modules/@windchat/builtin-generation/assets/video-models.json",
    "runtime/ohos/preload.mjs",
    "runtime/ohos/process/index.mjs",
    "runtime/ohos/process/sandbox.mjs",
    "runtime/ohos/lifecycle/index.mjs",
    "runtime/ohos/capabilities/index.mjs",
    "runtime/bridge/dsh-go-bridge/lib/index.js",
    "runtime/ohos/process/child-process.mjs",
)
MIN_RUNTIME_BYTES = 1_000_000


class PayloadError(ValueError):
    pass


class _Package:
    def __init__(self, path: Path):
        self.path = path
        self._ipa = None
        self._prefix = ""
        if path.is_dir():
            return
        if path.is_file() and path.suffix.lower() == ".ipa":
            self._ipa = zipfile.ZipFile(path)
            apps = {
                "/".join(name.split("/")[:2]) + "/"
                for name in self._ipa.namelist()
                if name.startswith("Payload/") and len(name.split("/")) >= 3
                and name.split("/")[1].endswith(".app")
            }
            if len(apps) != 1:
                self._ipa.close()
                raise PayloadError(f"IPA must contain exactly one app, found {len(apps)}")
            self._prefix = apps.pop()
            return
        raise PayloadError(f"expected a Runner.app directory or .ipa, got {path}")

    def close(self) -> None:
        if self._ipa is not None:
            self._ipa.close()

    def exists(self, relative: str) -> bool:
        if self._ipa is None:
            return (self.path / relative).is_file()
        return self._prefix + relative in self._ipa.namelist()

    def read(self, relative: str) -> bytes:
        if self._ipa is None:
            return (self.path / relative).read_bytes()
        try:
            return self._ipa.read(self._prefix + relative)
        except KeyError as error:
            raise PayloadError(f"missing {relative}") from error

    def size(self, relative: str) -> int:
        if self._ipa is None:
            return (self.path / relative).stat().st_size
        try:
            return self._ipa.getinfo(self._prefix + relative).file_size
        except KeyError as error:
            raise PayloadError(f"missing {relative}") from error


def verify_runtime_bytes(data: bytes) -> dict:
    if len(data) < MIN_RUNTIME_BYTES:
        raise PayloadError(f"{RUNTIME} is only {len(data)} bytes")
    try:
        archive = zipfile.ZipFile(io.BytesIO(data))
    except zipfile.BadZipFile as error:
        raise PayloadError(f"{RUNTIME} is not a ZIP archive") from error
    with archive:
        try:
            manifest = json.loads(archive.read("manifest.json"))
        except KeyError as error:
            raise PayloadError(f"{RUNTIME} has no manifest.json") from error
        except json.JSONDecodeError as error:
            raise PayloadError(f"{RUNTIME} manifest.json is not valid JSON") from error
        if manifest.get("schema") != 1:
            raise PayloadError(f"{RUNTIME} manifest schema is not 1")
        if manifest.get("nodeVersion") != "24.22.1":
            raise PayloadError(f"{RUNTIME} Node version is not pinned to 24.22.1")
        files = manifest.get("files")
        if not isinstance(files, list) or not files:
            raise PayloadError(f"{RUNTIME} manifest has no files")
        paths = {item.get("path") for item in files if isinstance(item, dict)}
        if None in paths:
            raise PayloadError(f"{RUNTIME} manifest contains an invalid file entry")
        missing_entries = sorted(set(REQUIRED_RUNTIME_ENTRIES) - paths)
        if missing_entries:
            raise PayloadError(f"{RUNTIME} is missing startup entries: {', '.join(missing_entries[:4])}")
        members = set(archive.namelist())
        missing_members = [path for path in paths if f"files/{path}" not in members]
        if missing_members:
            raise PayloadError(f"{RUNTIME} lacks {len(missing_members)} manifest files; first: {missing_members[0]}")
        try:
            dsh_package = json.loads(archive.read("files/node_modules/@deepseek-ai/dsh/package.json"))
        except KeyError as error:
            raise PayloadError(f"{RUNTIME} has no DSH installation manifest") from error
        except json.JSONDecodeError as error:
            raise PayloadError(f"{RUNTIME} DSH installation manifest is not valid JSON") from error
        if "@windchat/builtin-generation" not in dsh_package.get("dependencies", {}):
            raise PayloadError(f"{RUNTIME} DSH manifest does not declare the built-in generation bundle")
        return {
            "runtimeVersion": manifest.get("runtimeVersion"),
            "dshVersion": manifest.get("dshVersion"),
            "files": len(files),
        }


def verify(path: Path) -> dict:
    package = _Package(path)
    try:
        for relative in FRAMEWORKS + PHONE_FILES + (RUNTIME,):
            if not package.exists(relative):
                raise PayloadError(f"missing {relative}")
        runtime = verify_runtime_bytes(package.read(RUNTIME))
        return {
            **runtime,
            "runtimeBytes": package.size(RUNTIME),
            "frameworks": len(FRAMEWORKS),
            "phoneFiles": len(PHONE_FILES),
        }
    finally:
        package.close()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("path", type=Path, help="Runner.app directory or signed/unsigned IPA")
    args = parser.parse_args()
    try:
        result = verify(args.path)
    except (OSError, PayloadError) as error:
        print(f"error: local DSH payload is incomplete: {error}", file=sys.stderr)
        return 1
    print(
        "verified local DSH payload: "
        f"runtime={result['runtimeVersion']} dsh={result['dshVersion']} "
        f"files={result['files']} bytes={result['runtimeBytes']} "
        f"frameworks={result['frameworks']} phoneFiles={result['phoneFiles']}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
