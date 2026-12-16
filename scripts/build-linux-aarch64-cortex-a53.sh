#!/usr/bin/env bash
set -euo pipefail

core_dir="${1:?usage: build-linux-aarch64-cortex-a53.sh <core_dir> <version>}"
version="${2:?missing version}"

cd "$core_dir"

test "$(uname -m)" = "aarch64"
sudo apt-get update -qq
sudo apt-get install -y -qq ninja-build file binutils
KVASS_TARGETS="linux/aarch64-cortex-a53" KVASS_PREBUILT_UI=1 sh tools/build.sh "$version"

smoke="$(mktemp -d)"
trap 'rm -rf "$smoke" build-release-linux-aarch64-cortex-a53' EXIT

tar -xzf "dist/kvass-core-${version}-linux-aarch64-cortex-a53.tar.gz" -C "$smoke"
bin="$smoke/kvass-core/kvass-core"
test -f "$smoke/kvass-core/resources/config/default.yaml"
test -f "$smoke/kvass-core/resources/ui/index.html"
test -x "$bin"
file "$bin"
file "$bin" | grep -F "ARM aarch64"
file "$bin" | grep -F ", stripped"
if ! (objdump -d "$bin" || true) | grep -q -E '\bcrc32c?[bhwx]\b'; then
  echo "Expected ARMv8-A CRC32 instructions in linux-aarch64-cortex-a53 release binary" >&2
  exit 1
fi
ldd "$bin"
if readelf -d "$bin" 2>/dev/null | grep "(NEEDED)" | grep -E "libstdc\+\+|libgcc_s"; then
  echo "Unexpected dynamic C++ runtime dependency" >&2
  exit 1
fi
if bad_glibc="$(readelf --version-info "$bin" 2>/dev/null | sed -n 's/.*Name: \(GLIBC_[0-9.]*\).*/\1/p' | sort -u | awk -F'[_.]+' '$2 + 0 > 2 || ($2 + 0 == 2 && $3 + 0 > 39)')" && [ -n "$bad_glibc" ]; then
  echo "Unexpected GLIBC > 2.39 symbol requirement:" >&2
  echo "$bad_glibc" >&2
  exit 1
fi

ver="$("$bin" version)"
echo "version output: $ver"
echo "$ver" | grep -F "$version"
echo "$ver" | grep -F "linux/arm64"
if echo "$ver" | grep -q -E "unknown|-dirty"; then
  echo "Unexpected dirty or unknown commit in version string: $ver" >&2
  exit 1
fi
