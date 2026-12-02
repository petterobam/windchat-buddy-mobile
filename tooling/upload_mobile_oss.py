#!/usr/bin/env python3
"""Upload mobile release artifacts through the AIGC backend's Qiniu config."""
from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("--backend", default=os.getenv("AIGC_WIND_CHAT_BACKEND", ""))
parser.add_argument("--env-file", default=os.getenv("AIGC_WIND_CHAT_ENV_FILE", ""))
parser.add_argument("path")
parser.add_argument("key")
args = parser.parse_args()

backend = Path(args.backend).expanduser().resolve() if args.backend else None
if backend is None or not (backend / "app" / "oss.py").is_file():
    raise SystemExit("set AIGC_WIND_CHAT_BACKEND to the aigc-wind-chat/backend directory")
sys.path.insert(0, str(backend))
from app.config import load_env_file  # noqa: E402
from app.oss import QiniuOssUploader  # noqa: E402

if args.env_file:
    load_env_file(Path(args.env_file).expanduser().resolve())

result = QiniuOssUploader().upload_file_at_key(Path(args.path), args.key)
if result is None:
    raise SystemExit("Qiniu OSS is disabled")
print(result.url)
