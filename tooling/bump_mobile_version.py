#!/usr/bin/env python3
"""Increment the mobile patch version and write the new unique build number."""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

VERSION_LINE = re.compile(
    r'^(version:[ \t]*)([0-9]+)\.([0-9]+)\.([0-9]+)(?:-[0-9A-Za-z.-]+)?(?:\+([0-9]+))?[ \t]*$',
    re.MULTILINE,
)


def bump(path: Path, build_number: int, *, dry_run: bool = False) -> dict:
    text = path.read_text(encoding='utf-8')
    match = VERSION_LINE.search(text)
    if not match:
        raise ValueError(f'{path}: no semver version line')
    old_build = int(match.group(5) or 0)
    if build_number <= old_build:
        raise ValueError(f'new build {build_number} must be greater than current build {old_build}')
    major, minor, patch = (int(match.group(index)) for index in (2, 3, 4))
    old_version = match.group(0).split(':', 1)[1].strip()
    new_version = f'{major}.{minor}.{patch + 1}'
    replacement = f'{match.group(1)}{new_version}+{build_number}'
    updated = text[:match.start()] + replacement + text[match.end():]
    if not dry_run:
        path.write_text(updated, encoding='utf-8')
    return {
        'path': str(path),
        'old_version': old_version,
        'old_marketing_version': f'{major}.{minor}.{patch}',
        'new_version': new_version,
        'build_number': build_number,
        'new_pubspec_version': f'{new_version}+{build_number}',
        'dry_run': dry_run,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pubspec', type=Path, default=Path('app/pubspec.yaml'))
    parser.add_argument('--build-number', type=int, required=True)
    parser.add_argument('--dry-run', action='store_true')
    args = parser.parse_args()
    try:
        result = bump(args.pubspec, args.build_number, dry_run=args.dry_run)
    except (OSError, ValueError) as error:
        print(f'error: {error}', file=sys.stderr)
        return 1
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
