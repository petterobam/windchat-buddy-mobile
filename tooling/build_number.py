#!/usr/bin/env python3
"""Android versionCode for dsh-go builds: the build minute, readable.

    code = 2,030,000,000 + minutes since 2026-01-01 00:00 UTC+8

The floor is above the legacy public release's 2026120303 code. It keeps the
first productized release upgradeable while leaving Android's 2,100,000,000
limit more than a century away. A later minute is always a larger number, across
months and years, so dev and release builds share one sequence: whatever is
built later installs over whatever was built earlier. The clock is fixed UTC+8,
not the machine's zone, so a timezone or DST change can't make it go backwards.

    python3 tooling/build_number.py                              # now
    python3 tooling/build_number.py --at 2026-10-25T12:34+08:00
    python3 tooling/build_number.py --decode 2030431240
    python3 tooling/build_number.py --check 2030431240           # exit 1 if not a valid versionCode
"""

import argparse
import datetime
import sys

EPOCH = datetime.datetime(2026, 1, 1, tzinfo=datetime.timezone(datetime.timedelta(hours=8), "UTC+8"))
LEGACY_FLOOR = 2_030_000_000
UTC_OFFSET = EPOCH.tzinfo
MAX_VERSION_CODE = 2_100_000_000


def build_number(at: datetime.datetime | None = None) -> int:
    """The versionCode for a build at [at] (timezone-aware; default now)."""
    if at is None:
        at = datetime.datetime.now(datetime.timezone.utc)
    if at.tzinfo is None or at.utcoffset() is None:
        raise ValueError("build time needs a timezone")
    t = at.astimezone(UTC_OFFSET)
    if t < EPOCH:
        raise ValueError(f"{t:%Y-%m-%d %H:%M} is before {EPOCH:%Y-%m-%d}")
    code = LEGACY_FLOOR + int((t - EPOCH).total_seconds() // 60)
    if code > MAX_VERSION_CODE:
        raise ValueError(f"{code} is over Android's versionCode limit {MAX_VERSION_CODE}")
    return code


def decode(code: int) -> datetime.datetime:
    """The build minute [code] stands for (UTC+8). ValueError when it isn't one."""
    if not LEGACY_FLOOR <= code <= MAX_VERSION_CODE:
        raise ValueError(f"{code} is not a post-migration versionCode")
    try:
        return EPOCH + datetime.timedelta(minutes=code - LEGACY_FLOOR)
    except OverflowError:
        raise ValueError(f"{code} is not a build time") from None


def check(code: int) -> None:
    """ValueError unless [code] can be an Android versionCode."""
    if not 1 <= code <= MAX_VERSION_CODE:
        raise ValueError(f"versionCode must be 1..{MAX_VERSION_CODE}: {code}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--at", help="ISO time with offset, e.g. 2026-10-25T12:34+08:00")
    group.add_argument("--decode", type=int, metavar="CODE", help="print the build time a versionCode stands for")
    group.add_argument("--check", type=int, metavar="CODE", help="exit 1 unless CODE is a valid versionCode")
    args = parser.parse_args()
    try:
        if args.decode is not None:
            print(f"{decode(args.decode):%Y-%m-%d %H:%M} UTC+8")
        elif args.check is not None:
            check(args.check)
        else:
            print(build_number(datetime.datetime.fromisoformat(args.at) if args.at else None))
    except ValueError as e:
        sys.exit(f"build_number: {e}")


if __name__ == "__main__":
    main()
