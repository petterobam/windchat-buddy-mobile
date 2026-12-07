#!/usr/bin/env python3
"""Verify the runtime actually packaged in a release APK.

The pre-build bundle check proves `runtime/out` is complete. This checks the
finished APK, so a source-set, packaging, merge or naming regression cannot
produce a successful release with the "本机运行环境包不完整" error on a phone.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
import zipfile
from pathlib import Path

ABIS = {"arm64": "arm64-v8a", "x64": "x86_64"}
RUNTIME_JNI = ("libproot.so", "libproot-loader.so", "libtalloc.so", "libandroid-shmem.so")
TAWCROOT_JNI = "libtawcroot.so"


def digest(archive: zipfile.ZipFile, name: str, chunk: int = 1024 * 1024) -> tuple[int, str]:
    try:
        info = archive.getinfo(name)
    except KeyError as error:
        raise ValueError(f"missing {name}") from error
    hasher = hashlib.sha256()
    with archive.open(info) as stream:
        for block in iter(lambda: stream.read(chunk), b""):
            hasher.update(block)
    return info.file_size, hasher.hexdigest()


def check(flavor: str, apk: Path) -> dict:
    abi = ABIS[flavor]
    with zipfile.ZipFile(apk) as archive:
        manifest_name = "assets/runtime/manifest.json"
        try:
            manifest = json.loads(archive.read(manifest_name))
        except KeyError as error:
            raise ValueError(f"missing {manifest_name}") from error
        except json.JSONDecodeError as error:
            raise ValueError(f"{manifest_name} is not valid JSON") from error
        if manifest.get("abi") != abi:
            raise ValueError(f"{manifest_name}: expected ABI {abi}, got {manifest.get('abi')!r}")
        schema = manifest.get("schema", 1)
        if schema == 1:
            records = [("rootfs", manifest["rootfs"], manifest["rootfsBytes"], manifest["rootfsSha256"])]
        elif schema == 2:
            records = [(name, layer["asset"], layer["bytes"], layer["sha256"])
                       for name, layer in manifest["layers"].items()]
        else:
            raise ValueError(f"{manifest_name}: unsupported schema {schema!r}")
        for kind, name, size, sha in records:
            actual_size, actual_sha = digest(archive, f"assets/runtime/{name}")
            if actual_size != size or actual_sha != sha:
                raise ValueError(f"{kind} archive in APK does not match the manifest")
        for name in RUNTIME_JNI:
            record = manifest.get("jniLibs", {}).get(name)
            if not isinstance(record, dict):
                raise ValueError(f"manifest has no JNI record for {name}")
            actual_size, actual_sha = digest(archive, f"lib/{abi}/{name}")
            if actual_size != record.get("bytes") or actual_sha != record.get("sha256"):
                raise ValueError(f"lib/{abi}/{name} in APK does not match the manifest")
        tawcroot_size, _ = digest(archive, f"lib/{abi}/{TAWCROOT_JNI}")
        if tawcroot_size < 100_000:
            raise ValueError(f"lib/{abi}/{TAWCROOT_JNI} is missing or truncated")
        return {
            "abi": abi,
            "schema": schema,
            "archives": len(records),
            "jni": len(RUNTIME_JNI) + 1,
            "runtimeBytes": sum(size for _, _, size, _ in records),
        }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("flavor", choices=ABIS)
    parser.add_argument("apk", type=Path)
    args = parser.parse_args()
    try:
        result = check(args.flavor, args.apk)
    except (OSError, ValueError, KeyError, TypeError, zipfile.BadZipFile) as error:
        print(f"build-apk: {args.apk}: incomplete local runtime: {error}", file=sys.stderr)
        return 1
    print(f"APK runtime verified: {args.flavor} ({result['abi']}), schema {result['schema']}, "
          f"{result['archives']} archives, {result['jni']} JNI libraries, {result['runtimeBytes']} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
