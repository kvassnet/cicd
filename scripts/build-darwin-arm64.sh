#!/usr/bin/env bash
set -euo pipefail

core_dir="${1:?usage: build-darwin-arm64.sh <core_dir> <version>}"
version="${2:?missing version}"

cd "$core_dir"

test "$(uname -m)" = "arm64"
command -v ninja >/dev/null 2>&1 || brew install ninja
KVASS_TARGETS="darwin/arm64" KVASS_PREBUILT_UI=1 sh tools/build.sh "$version"

smoke="$(mktemp -d)"
trap 'rm -rf "$smoke" build-release-darwin-arm64' EXIT

tar -xzf "dist/kvass-core-${version}-darwin-arm64.tar.gz" -C "$smoke"
test -f "$smoke/kvass-core/resources/config/default.yaml"
test -f "$smoke/kvass-core/resources/ui/index.html"
test "$(lipo -archs "$smoke/kvass-core/kvass-core")" = "arm64"
otool -L "$smoke/kvass-core/kvass-core"
if bad="$(otool -L "$smoke/kvass-core/kvass-core" | tail -n +2 | awk '{print $1}' | grep -v -E '^(/usr/lib/|/System/Library/)')"; then
  echo "Unexpected non-system dynamic libraries:" >&2
  echo "$bad" >&2
  exit 1
fi

ver="$("$smoke/kvass-core/kvass-core" version)"
echo "version output: $ver"
echo "$ver" | grep -F "$version"
echo "$ver" | grep -F "darwin/arm64"
if echo "$ver" | grep -q -E "unknown|-dirty"; then
  echo "Unexpected dirty or unknown commit in version string: $ver" >&2
  exit 1
fi
