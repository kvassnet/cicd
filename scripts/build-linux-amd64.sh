#!/usr/bin/env bash
set -euo pipefail

core_dir="${1:?usage: build-linux-amd64.sh <core_dir> <version>}"
version="${2:?missing version}"

cd "$core_dir"

test "$(uname -m)" = "x86_64"
sudo apt-get update -qq
sudo apt-get install -y -qq ninja-build file binutils
KVASS_TARGETS="linux/amd64" KVASS_PREBUILT_UI=1 sh tools/build.sh "$version"

smoke="$(mktemp -d)"
trap 'rm -rf "$smoke" build-release-linux-amd64' EXIT

tar -xzf "dist/kvass-core-${version}-linux-amd64.tar.gz" -C "$smoke"
test -f "$smoke/kvass-core/resources/config/default.yaml"
test -f "$smoke/kvass-core/resources/ui/index.html"
file "$smoke/kvass-core/kvass-core"
file "$smoke/kvass-core/kvass-core" | grep -F ", stripped"
if ! (objdump -d "$smoke/kvass-core/kvass-core" || true) | grep -q -E '\b(vmov|vpxor|vpadd|shlx|shrx|rorx|bzhi)'; then
  echo "Expected x86-64-v3 (AVX2/BMI2) instructions in linux-amd64 release binary" >&2
  exit 1
fi
ldd "$smoke/kvass-core/kvass-core"
if readelf -d "$smoke/kvass-core/kvass-core" 2>/dev/null | grep "(NEEDED)" | grep -E "libstdc\+\+|libgcc_s"; then
  echo "Unexpected dynamic C++ runtime dependency" >&2
  exit 1
fi
if bad_glibc="$(readelf --version-info "$smoke/kvass-core/kvass-core" 2>/dev/null | sed -n 's/.*Name: \(GLIBC_[0-9.]*\).*/\1/p' | sort -u | awk -F'[_.]+' '$2 + 0 > 2 || ($2 + 0 == 2 && $3 + 0 > 39)')" && [ -n "$bad_glibc" ]; then
  echo "Unexpected GLIBC > 2.39 symbol requirement:" >&2
  echo "$bad_glibc" >&2
  exit 1
fi

ver="$("$smoke/kvass-core/kvass-core" version)"
echo "version output: $ver"
echo "$ver" | grep -F "$version"
echo "$ver" | grep -F "linux/amd64"
if echo "$ver" | grep -q -E "unknown|-dirty"; then
  echo "Unexpected dirty or unknown commit in version string: $ver" >&2
  exit 1
fi
