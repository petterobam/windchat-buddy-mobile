#!/usr/bin/env python3
"""Apply repository-owned source fixes to hosted Flutter packages.

Flutter has no supported hook for patching a hosted package's Darwin sources.
The iOS build resolves flutter_webrtc through its package_config entry (and the
generated Swift package links to that same checkout), so this script patches the
pinned checkout before Xcode compiles it.

The patcher is deliberately fail-closed: an unknown flutter_webrtc version or an
unexpected source file aborts the build instead of silently shipping an
unpatched WebRTC plugin.
"""
from __future__ import annotations

import argparse
import json
import os
import pathlib
import re
import sys
import tempfile
import urllib.parse
import urllib.request

PACKAGE = 'flutter_webrtc'
VERSION = '1.7.0'
SOURCES = (
    'ios/flutter_webrtc/Sources/flutter_webrtc/FlutterWebRTCPlugin.m',
    'common/darwin/Classes/FlutterWebRTCPlugin.m',
)
UNPATCHED = '''    for (RTCDataChannel* dataChannel in peerConnection.dataChannels) {
      dataChannel.eventSink = nil;
    }'''
PATCHED = '''    for (RTCDataChannel* dataChannel in peerConnection.dataChannels.allValues) {
      if ([dataChannel respondsToSelector:@selector(setEventSink:)]) {
        dataChannel.eventSink = nil;
      }
    }'''


def _file_uri_path(uri: str, base: pathlib.Path) -> pathlib.Path:
    parsed = urllib.parse.urlparse(uri)
    if parsed.scheme == 'file':
        return pathlib.Path(urllib.request.url2pathname(parsed.path))
    if parsed.scheme:
        raise ValueError(f'unsupported package root URI: {uri}')
    return (base / uri).resolve()


def package_root(package_config: pathlib.Path) -> pathlib.Path:
    try:
        config = json.loads(package_config.read_text())
    except FileNotFoundError:
        raise SystemExit(
            f'error: {package_config} is missing; run "cd app && flutter pub get --enforce-lockfile" first'
        ) from None
    except (OSError, json.JSONDecodeError) as error:
        raise SystemExit(f'error: cannot read {package_config}: {error}') from error

    for package in config.get('packages', []):
        if package.get('name') != PACKAGE:
            continue
        uri = package.get('rootUri')
        if not isinstance(uri, str):
            break
        try:
            return _file_uri_path(uri, package_config.parent)
        except ValueError as error:
            raise SystemExit(f'error: invalid {PACKAGE} package root: {error}') from error
    raise SystemExit(f'error: {PACKAGE} is not present in {package_config}')


def check_version(root: pathlib.Path) -> None:
    pubspec = root / 'pubspec.yaml'
    try:
        text = pubspec.read_text()
    except OSError as error:
        raise SystemExit(f'error: cannot read {pubspec}: {error}') from error
    match = re.search(r'^version:\s*([^\s+]+)', text, re.MULTILINE)
    if not match:
        raise SystemExit(f'error: {pubspec} has no package version')
    version = match.group(1)
    if version != VERSION:
        raise SystemExit(
            f'error: {PACKAGE} {version} is not covered by the pinned {VERSION} '
            'iOS exit-crash patch; update tooling/ios/patch-pub-dependencies.py'
        )


def patch_source(path: pathlib.Path) -> str:
    """Patch one source file and return patched/already-patched."""
    try:
        text = path.read_text()
    except OSError as error:
        raise SystemExit(f'error: cannot read {path}: {error}') from error

    before = text.count(UNPATCHED)
    after = text.count(PATCHED)
    if before == 1 and after == 0:
        patched = text.replace(UNPATCHED, PATCHED, 1)
        tmp_path: pathlib.Path | None = None
        try:
            mode = path.stat().st_mode
            with tempfile.NamedTemporaryFile(
                'w', encoding='utf-8', dir=path.parent, prefix=f'.{path.name}.', delete=False
            ) as tmp:
                tmp.write(patched)
                tmp_path = pathlib.Path(tmp.name)
            os.chmod(tmp_path, mode)
            os.replace(tmp_path, path)
        except OSError as error:
            if tmp_path is not None:
                try:
                    tmp_path.unlink(missing_ok=True)
                except OSError:
                    pass
            raise SystemExit(f'error: cannot patch {path}: {error}') from error
        return 'patched'
    if before == 0 and after == 1:
        return 'already-patched'
    raise SystemExit(
        f'error: unexpected {PACKAGE} source in {path}; '
        'refusing to build with an unverified WebRTC teardown path'
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        '--package-config',
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parents[2] / 'app/.dart_tool/package_config.json',
    )
    args = parser.parse_args()

    root = package_root(args.package_config)
    check_version(root)
    seen = 0
    for relative in SOURCES:
        path = root / relative
        if not path.is_file():
            continue
        seen += 1
        status = patch_source(path)
        print(f'{PACKAGE} {VERSION}: {status} {relative}')
    if seen == 0:
        raise SystemExit(
            f'error: {PACKAGE} {VERSION} has no expected Darwin source; update the patch script'
        )
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
