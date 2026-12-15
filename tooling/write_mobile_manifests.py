#!/usr/bin/env python3
"""Write the public Mobile download manifest and the in-app update feed."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import urlparse


DEFAULT_PACKAGE = "com.huace.windchatbuddy.mobile"
DEFAULT_PAGE = "https://chat.huacemedia.com/product"


def http_url(value: str, name: str = "URL") -> str:
    parsed = urlparse(value)
    if parsed.scheme not in {"http", "https"} or not parsed.netloc:
        raise argparse.ArgumentTypeError(f"{name} must be an absolute HTTP(S) URL")
    return value


def digest(value: str) -> str:
    value = value.strip().lower()
    if not re.fullmatch(r"[0-9a-f]{64}", value):
        raise argparse.ArgumentTypeError("signer SHA-256 must be 64 hexadecimal characters")
    return value


def write_json(path: Path, value: dict[str, object]) -> None:
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk", type=Path)
    parser.add_argument("version")
    parser.add_argument("build_number", type=int)
    parser.add_argument("android_url", type=http_url)
    parser.add_argument("update_apk_url", type=http_url)
    parser.add_argument("output_dir", type=Path)
    parser.add_argument("--published-at")
    parser.add_argument("--notes", default="")
    parser.add_argument("--page", default=DEFAULT_PAGE, type=http_url)
    parser.add_argument("--package-name", default=DEFAULT_PACKAGE)
    parser.add_argument("--signer-sha256", type=digest)
    parser.add_argument("--manifest-name", default="latest.json")
    parser.add_argument("--update-name", default="update.json")
    parser.add_argument("--channel", default="oss_apk")
    parser.add_argument("--min-sdk", default=26, type=int)
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    if not args.apk.is_file():
        raise SystemExit(f"APK not found: {args.apk}")
    if args.build_number <= 0:
        raise SystemExit("build number must be positive")
    if args.min_sdk < 21:
        raise SystemExit("min SDK must be at least 21")
    if not re.fullmatch(r"[0-9A-Za-z._-]+", args.manifest_name):
        raise SystemExit("manifest name contains unsafe characters")
    if not re.fullmatch(r"[0-9A-Za-z._-]+", args.update_name):
        raise SystemExit("update name contains unsafe characters")

    data = args.apk.read_bytes()
    sha256 = hashlib.sha256(data).hexdigest()
    published_at = args.published_at or datetime.now(timezone.utc).isoformat()
    notes = args.notes.strip() or f"有风 Buddy Mobile {args.version}"
    args.output_dir.mkdir(parents=True, exist_ok=True)

    latest: dict[str, object] = {
        "version": args.version,
        "build_number": args.build_number,
        "published_at": published_at,
        "android": {
            "url": args.android_url,
            "sha256": sha256,
            "size": len(data),
            "min_sdk": args.min_sdk,
            "channel": args.channel,
            "package_name": args.package_name,
            **({"signer_sha256": args.signer_sha256} if args.signer_sha256 else {}),
        },
        "ios": {"channel": "testflight", "url": ""},
    }
    update: dict[str, object] = {
        "schema": 1,
        "version": f"{args.version}+{args.build_number}",
        "tag": f"v{args.version}",
        "title": f"有风 Buddy Mobile {args.version}",
        "publishedAt": published_at,
        "notes": notes,
        "page": args.page,
        "assets": {
            "arm64": {
                "name": args.apk.name,
                "url": args.update_apk_url,
                "size": len(data),
                "sha256": sha256,
                "packageName": args.package_name,
                **({"signerSha256": args.signer_sha256} if args.signer_sha256 else {}),
            }
        },
    }
    write_json(args.output_dir / args.manifest_name, latest)
    write_json(args.output_dir / args.update_name, update)


if __name__ == "__main__":
    main()
