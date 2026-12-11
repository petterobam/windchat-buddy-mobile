#!/usr/bin/env python3
"""Contract tests for the local-DSH payload gate used by TestFlight builds."""
from __future__ import annotations

import importlib.util
import io
import json
import os
import tempfile
import unittest
import zipfile
from pathlib import Path

MODULE_PATH = Path(__file__).with_name("verify-engine-payload.py")
SPEC = importlib.util.spec_from_file_location("verify_engine_payload", MODULE_PATH)
assert SPEC and SPEC.loader
payload = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(payload)


def runtime_zip(*, omit: str | None = None) -> bytes:
    files = []
    output = io.BytesIO()
    with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED) as archive:
        for path in payload.REQUIRED_RUNTIME_ENTRIES:
            data = (
                json.dumps({"dependencies": {"@windchat/builtin-generation": "1.0.0"}}).encode()
                if path == "node_modules/@deepseek-ai/dsh/package.json"
                else os.urandom(200_000)
            )
            files.append({
                "path": path,
                "size": len(data),
                "sha256": "0" * 64,
            })
            if path != omit:
                archive.writestr(f"files/{path}", data)
        if omit == "node_modules/@deepseek-ai/dsh/package.json":
            archive.writestr(
                "files/node_modules/@deepseek-ai/dsh/package.json",
                json.dumps({"dependencies": {}}).encode(),
            )
        manifest = {
            "schema": 1,
            "runtimeVersion": "test-runtime",
            "dshVersion": "test-dsh",
            "nodeVersion": "24.22.1",
            "files": files,
        }
        archive.writestr("manifest.json", json.dumps(manifest))
    return output.getvalue()


def make_app(root: Path, runtime: bytes | None = None) -> Path:
    app = root / "Runner.app"
    for relative in payload.FRAMEWORKS + payload.PHONE_FILES:
        target = app / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(b"fixture")
    runtime_path = app / payload.RUNTIME
    runtime_path.parent.mkdir(parents=True, exist_ok=True)
    runtime_path.write_bytes(runtime if runtime is not None else runtime_zip())
    return app


def make_ipa(root: Path, app: Path) -> Path:
    ipa = root / "fixture.ipa"
    with zipfile.ZipFile(ipa, "w", zipfile.ZIP_DEFLATED) as archive:
        for file in app.rglob("*"):
            if file.is_file():
                archive.write(file, "Payload/Runner.app/" + file.relative_to(app).as_posix())
    return ipa


class EnginePayloadTest(unittest.TestCase):
    def test_complete_app_and_ipa_pass(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            app = make_app(root)
            result = payload.verify(app)
            self.assertEqual(result["runtimeVersion"], "test-runtime")
            self.assertEqual(result["frameworks"], len(payload.FRAMEWORKS))
            self.assertEqual(payload.verify(make_ipa(root, app))["phoneFiles"], len(payload.PHONE_FILES))

    def test_missing_runtime_and_framework_are_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            app = make_app(root)
            (app / payload.RUNTIME).unlink()
            with self.assertRaisesRegex(payload.PayloadError, "missing dsh-runtime/runtime.zip"):
                payload.verify(app)

            app = make_app(root / "second")
            (app / payload.FRAMEWORKS[0]).unlink()
            with self.assertRaisesRegex(payload.PayloadError, "missing Frameworks/NodeMobile"):
                payload.verify(app)

    def test_runtime_without_a_manifest_member_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            app = make_app(Path(directory), runtime_zip(omit=payload.REQUIRED_RUNTIME_ENTRIES[0]))
            with self.assertRaisesRegex(payload.PayloadError, "lacks 1 manifest files"):
                payload.verify(app)

    def test_runtime_without_the_media_bundle_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            omitted = "node_modules/@windchat/builtin-generation/lib/image-generation.js"
            app = make_app(Path(directory), runtime_zip(omit=omitted))
            with self.assertRaisesRegex(payload.PayloadError, "lacks 1 manifest files"):
                payload.verify(app)

    def test_runtime_without_the_media_installation_dependency_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            app = make_app(Path(directory), runtime_zip(omit="node_modules/@deepseek-ai/dsh/package.json"))
            with self.assertRaisesRegex(payload.PayloadError, "does not declare the built-in generation bundle"):
                payload.verify(app)


if __name__ == "__main__":
    unittest.main()
