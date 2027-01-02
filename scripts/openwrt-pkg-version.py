#!/usr/bin/env python3
"""Map a CI version string to an opkg/apk package version."""

from __future__ import annotations

import re
import sys


def package_version(raw: str) -> str:
    version = raw.strip()
    if version.startswith("v") and len(version) > 1 and version[1].isdigit():
        version = version[1:]
    version = version.replace("/", "-").replace("_", ".")
    match = re.match(r"(\d+(?:\.\d+)*)", version)
    if match:
        base = match.group(1)
        rest = version[match.end() :].strip(".-")
        if rest:
            base = f"{base}_git"
    else:
        base = "0.0.0_git"
    if "-r" not in base:
        base = f"{base}-r1"
    return base


def main() -> None:
    if len(sys.argv) != 2:
        print("usage: openwrt-pkg-version.py <version>", file=sys.stderr)
        raise SystemExit(1)
    print(package_version(sys.argv[1]))


if __name__ == "__main__":
    main()
