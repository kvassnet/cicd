#!/usr/bin/env python3
"""Pack a staged OpenWrt root as .ipk (24.10/opkg) and .apk (25.12+/apk)."""

from __future__ import annotations

import argparse
import gzip
import os
import stat
import subprocess
import tarfile
import tempfile
from io import BytesIO
from pathlib import Path


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--stage", required=True, help="staged package root")
    parser.add_argument("--apk-tool", required=True, help="OpenWrt host apk binary")
    parser.add_argument("--name", default="kvass-core")
    parser.add_argument("--pkg-version", required=True, help="opkg/apk version, e.g. 0.7.0-r1")
    parser.add_argument("--arch", required=True)
    parser.add_argument("--description", default="Kvass core proxy engine")
    parser.add_argument("--depends", default="ca-bundle,kmod-tun,curl,jsonfilter,luci-base")
    parser.add_argument("--conffiles", default="/etc/config/kvass")
    parser.add_argument("--license", default="MIT")
    parser.add_argument("--ipk", required=True)
    parser.add_argument("--apk", required=True)
    return parser.parse_args()


def iter_stage_paths(stage: Path) -> list[Path]:
    paths: list[Path] = []

    def raise_walk_error(err: OSError) -> None:
        raise err

    for root, dirs, files in os.walk(stage, followlinks=False, onerror=raise_walk_error):
        dirs.sort()
        files.sort()
        root_path = Path(root)
        for name in dirs + files:
            paths.append(root_path / name)
    return paths


def installed_size(stage: Path) -> int:
    total = 0
    for path in iter_stage_paths(stage):
        if path.is_symlink() or path.is_file():
            total += path.lstat().st_size
        elif path.is_dir():
            total += 0
    return total


def control_text(args: argparse.Namespace, size: int) -> str:
    depends = " ".join(part.strip() for part in args.depends.split(",") if part.strip())
    lines = [
        f"Package: {args.name}",
        f"Version: {args.pkg_version}",
        f"Depends: {depends}" if depends else "Depends:",
        "Source: kvass-core",
        f"License: {args.license}",
        "Section: net",
        f"Architecture: {args.arch}",
        f"Installed-Size: {size}",
        f"Description: {args.description}",
        "Conffiles:",
    ]
    for path in (part.strip() for part in args.conffiles.split(",") if part.strip()):
        lines.append(f" {path}")
    lines.append("")
    return "\n".join(lines)


def add_tar_path(tar: tarfile.TarFile, stage: Path, path: Path) -> None:
    rel = path.relative_to(stage).as_posix()
    info = tarfile.TarInfo(name=f"./{rel}")
    st = path.lstat()
    info.mtime = 0
    info.uid = 0
    info.gid = 0
    info.uname = "root"
    info.gname = "root"
    if path.is_symlink():
        info.type = tarfile.SYMTYPE
        info.linkname = os.readlink(path)
        info.mode = 0o777
        tar.addfile(info)
        return
    if path.is_dir():
        info.type = tarfile.DIRTYPE
        info.mode = stat.S_IMODE(st.st_mode) or 0o755
        tar.addfile(info)
        return
    info.type = tarfile.REGTYPE
    info.mode = stat.S_IMODE(st.st_mode)
    info.size = st.st_size
    with path.open("rb") as handle:
        tar.addfile(info, handle)


def write_tar_gz(dest: Path, add_members) -> None:
    raw = BytesIO()
    with tarfile.open(fileobj=raw, mode="w", format=tarfile.GNU_FORMAT) as tar:
        add_members(tar)
    dest.write_bytes(gzip.compress(raw.getvalue(), mtime=0))


def build_ipk(args: argparse.Namespace, stage: Path) -> None:
    size = installed_size(stage)
    control = control_text(args, size)
    with tempfile.TemporaryDirectory(prefix="kvass-ipk-") as tmp:
        tmp_path = Path(tmp)
        data_tar = tmp_path / "data.tar.gz"
        control_tar = tmp_path / "control.tar.gz"
        debian = tmp_path / "debian-binary"
        debian.write_text("2.0\n", encoding="ascii")

        def add_data(tar: tarfile.TarFile) -> None:
            for path in iter_stage_paths(stage):
                add_tar_path(tar, stage, path)

        def add_control(tar: tarfile.TarFile) -> None:
            info = tarfile.TarInfo(name="./control")
            payload = control.encode("utf-8")
            info.size = len(payload)
            info.mode = 0o644
            info.mtime = 0
            info.uid = 0
            info.gid = 0
            info.uname = "root"
            info.gname = "root"
            tar.addfile(info, BytesIO(payload))

            postinst = (
                "#!/bin/sh\n"
                '[ -n "${IPKG_INSTROOT}" ] && exit 0\n'
                "/etc/init.d/rpcd reload >/dev/null 2>&1 || true\n"
                "rm -f /tmp/luci-indexcache /tmp/luci-indexcache.*\n"
                "exit 0\n"
            ).encode("utf-8")
            post = tarfile.TarInfo(name="./postinst")
            post.size = len(postinst)
            post.mode = 0o755
            post.mtime = 0
            post.uid = 0
            post.gid = 0
            post.uname = "root"
            post.gname = "root"
            tar.addfile(post, BytesIO(postinst))

        write_tar_gz(data_tar, add_data)
        write_tar_gz(control_tar, add_control)

        outer = BytesIO()
        with tarfile.open(fileobj=outer, mode="w", format=tarfile.GNU_FORMAT) as tar:
            for name in ("debian-binary", "data.tar.gz", "control.tar.gz"):
                path = tmp_path / name
                info = tarfile.TarInfo(name=f"./{name}")
                info.size = path.stat().st_size
                info.mode = 0o644
                info.mtime = 0
                info.uid = 0
                info.gid = 0
                info.uname = "root"
                info.gname = "root"
                with path.open("rb") as handle:
                    tar.addfile(info, handle)
        Path(args.ipk).write_bytes(gzip.compress(outer.getvalue(), mtime=0))


def build_apk(args: argparse.Namespace, stage: Path) -> None:
    apk_tool = Path(args.apk_tool)
    if not apk_tool.is_file():
        raise SystemExit(f"apk tool not found: {apk_tool}")
    cmd = [
        str(apk_tool),
        "mkpkg",
        "--compat",
        "3.0.0_pre1",
        "--files",
        str(stage),
        "--info",
        f"name:{args.name}",
        "--info",
        f"version:{args.pkg_version}",
        "--info",
        f"arch:{args.arch}",
        "--info",
        f"license:{args.license}",
        "--info",
        f"description:{args.description}",
        "--output",
        args.apk,
    ]
    depends = " ".join(part.strip() for part in args.depends.split(",") if part.strip())
    if depends:
        cmd.extend(["--info", f"depends:{depends}"])
    with tempfile.TemporaryDirectory(prefix="kvass-apk-script-") as tmp:
        postinst = Path(tmp) / "post-install"
        postinst.write_text(
            "#!/bin/sh\n"
            "/etc/init.d/rpcd reload >/dev/null 2>&1 || true\n"
            "rm -f /tmp/luci-indexcache /tmp/luci-indexcache.*\n"
            "exit 0\n",
            encoding="utf-8",
        )
        postinst.chmod(0o755)
        cmd.extend(["--script", f"post-install:{postinst}"])
        subprocess.run(cmd, check=True)


def main() -> None:
    args = parse_args()
    stage = Path(args.stage).resolve()
    if not stage.is_dir():
        raise SystemExit(f"stage directory not found: {stage}")
    Path(args.ipk).parent.mkdir(parents=True, exist_ok=True)
    Path(args.apk).parent.mkdir(parents=True, exist_ok=True)
    build_ipk(args, stage)
    build_apk(args, stage)
    if not Path(args.ipk).is_file() or not Path(args.apk).is_file():
        raise SystemExit("failed to write OpenWrt packages")


if __name__ == "__main__":
    main()
