#!/usr/bin/env python3
"""Contract tests for the post-build Android runtime payload check."""
from __future__ import annotations

import hashlib
import importlib.util
import io
import json
import tempfile
import unittest
import zipfile
from pathlib import Path

MODULE_PATH = Path(__file__).with_name("check_apk_runtime.py")
SPEC = importlib.util.spec_from_file_location("check_apk_runtime", MODULE_PATH)
assert SPEC and SPEC.loader
runtime = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(runtime)


def make_apk(root: Path, *, omit: str | None = None) -> Path:
    abi = "arm64-v8a"
    rootfs = b"rootfs fixture" * 10
    jni = {name: (b"jni fixture" if name != "libtawcroot.so" else b"t" * 120_000)
           for name in (*runtime.RUNTIME_JNI, runtime.TAWCROOT_JNI)}
    manifest = {
        "schema": 1,
        "abi": abi,
        "rootfs": "rootfs-arm64-v8a.tar.xz",
        "rootfsBytes": len(rootfs),
        "rootfsSha256": hashlib.sha256(rootfs).hexdigest(),
        "jniLibs": {
            name: {"bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}
            for name, data in jni.items() if name != runtime.TAWCROOT_JNI
        },
    }
    apk = root / "fixture.apk"
    entries = {
        "assets/runtime/manifest.json": json.dumps(manifest).encode(),
        "assets/runtime/rootfs-arm64-v8a.tar.xz": rootfs,
        **{f"lib/{abi}/{name}": data for name, data in jni.items()},
    }
    with zipfile.ZipFile(apk, "w", zipfile.ZIP_DEFLATED) as archive:
        for name, data in entries.items():
            if name != omit:
                archive.writestr(name, data)
    return apk


class ApkRuntimeTest(unittest.TestCase):
    def test_complete_apk_passes(self):
        with tempfile.TemporaryDirectory() as directory:
            result = runtime.check("arm64", make_apk(Path(directory)))
            self.assertEqual(result["archives"], 1)
            self.assertEqual(result["jni"], 5)

    def test_missing_runtime_and_tawcroot_fail(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaisesRegex(ValueError, "missing assets/runtime/manifest.json"):
                runtime.check("arm64", make_apk(Path(directory), omit="assets/runtime/manifest.json"))
            with self.assertRaisesRegex(ValueError, "missing lib/arm64-v8a/libtawcroot.so"):
                runtime.check("arm64", make_apk(Path(directory), omit="lib/arm64-v8a/libtawcroot.so"))


if __name__ == "__main__":
    unittest.main()
