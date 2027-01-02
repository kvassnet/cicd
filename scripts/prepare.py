#!/usr/bin/env python3
import json
import os
import re
import subprocess
import sys


def main() -> None:
    core_ref = os.environ["INPUT_CORE_REF"].strip()
    raw_ver = os.environ["INPUT_VERSION"].strip()
    publish = os.environ["INPUT_PUBLISH"].strip().lower() == "true"
    raw_targets = os.environ["INPUT_TARGETS"].strip()
    repo = os.environ["GITHUB_REPOSITORY"]

    if raw_ver:
        version = raw_ver
    elif core_ref.startswith("v"):
        version = core_ref
    elif publish:
        print(
            "ERROR: version is required when publish=true and core_ref does not start with 'v'",
            file=sys.stderr,
        )
        sys.exit(1)
    else:
        version = core_ref.replace("/", "-")

    if not version or re.search(r"[\s/]", version):
        print(f"ERROR: invalid version string '{version}'", file=sys.stderr)
        sys.exit(1)

    catalog = [
        {"name": "darwin-arm64", "target": "darwin/arm64", "os": "darwin", "arch": "arm64", "runner": "macos-latest"},
        {"name": "linux-arm64", "target": "linux/arm64", "os": "linux", "arch": "arm64", "libc": "musl", "runner": "ubuntu-26.04-arm"},
        {"name": "linux-aarch64-cortex-a53", "target": "linux/aarch64-cortex-a53", "os": "linux", "arch": "aarch64-cortex-a53", "libc": "glibc", "runner": "ubuntu-24.04-arm"},
        {"name": "linux-amd64", "target": "linux/amd64", "os": "linux", "arch": "amd64", "libc": "glibc", "runner": "ubuntu-24.04"},
        {"name": "windows-amd64", "target": "windows/amd64", "os": "windows", "arch": "amd64", "runner": "windows-2025"},
        {"name": "android-arm64", "target": "android/arm64", "os": "android", "arch": "arm64", "runner": "ubuntu-26.04"},
        {"name": "openwrt-aarch64_generic", "target": "openwrt/aarch64_generic", "os": "openwrt", "arch": "aarch64_generic", "runner": "ubuntu-26.04"},
        {"name": "openwrt-aarch64_cortex-a76", "target": "openwrt/aarch64_cortex-a76", "os": "openwrt", "arch": "aarch64_cortex-a76", "runner": "ubuntu-26.04"},
        {"name": "openwrt-aarch64_cortex-a72", "target": "openwrt/aarch64_cortex-a72", "os": "openwrt", "arch": "aarch64_cortex-a72", "runner": "ubuntu-26.04"},
        {"name": "openwrt-aarch64_cortex-a53", "target": "openwrt/aarch64_cortex-a53", "os": "openwrt", "arch": "aarch64_cortex-a53", "runner": "ubuntu-26.04"},
    ]
    by_name = {item["name"]: item for item in catalog}

    if not raw_targets or raw_targets.lower() == "all":
        selected = catalog
    else:
        tokens = [t.strip() for t in re.split(r"[\s,]+", raw_targets) if t.strip()]
        unknown = [t for t in tokens if t not in by_name]
        if unknown:
            print(f"ERROR: unknown targets {unknown}; allowed: {list(by_name.keys())}", file=sys.stderr)
            sys.exit(1)
        seen = set()
        selected = []
        for item in catalog:
            if item["name"] in tokens and item["name"] not in seen:
                seen.add(item["name"])
                selected.append(item)

    if not selected:
        print("ERROR: no targets selected", file=sys.stderr)
        sys.exit(1)

    if publish and len(selected) != len(catalog):
        print("ERROR: publish=true requires targets=all", file=sys.stderr)
        sys.exit(1)

    if publish:
        import urllib.parse

        encoded_ver = urllib.parse.quote(version, safe="")
        proc = subprocess.run(
            ["gh", "release", "view", version, "--repo", repo],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        if proc.returncode == 0:
            print(f"ERROR: release '{version}' already exists in {repo}", file=sys.stderr)
            sys.exit(1)

        tag_proc = subprocess.run(
            ["gh", "api", f"repos/{repo}/git/ref/tags/{encoded_ver}"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        if tag_proc.returncode == 0:
            print(f"ERROR: tag '{version}' already exists in {repo}", file=sys.stderr)
            sys.exit(1)

        branch_proc = subprocess.run(
            ["gh", "api", f"repos/{repo}/branches/build"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        if branch_proc.returncode != 0:
            print(f"ERROR: branch 'build' does not exist in {repo}", file=sys.stderr)
            sys.exit(1)

    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as out:
        out.write(f"version={version}\n")
        out.write(f"do_publish={'true' if publish else 'false'}\n")
        out.write(f"matrix={json.dumps({'include': selected}, separators=(',', ':'))}\n")


if __name__ == "__main__":
    main()
