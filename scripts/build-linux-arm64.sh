#!/usr/bin/env bash
set -euo pipefail

core_dir="$(cd "${1:?usage: build-linux-arm64.sh <core_dir> <version>}" && pwd)"
version="${2:?missing version}"

test "$(uname -m)" = "aarch64"

docker run --rm \
  -e VERSION="$version" \
  -e TARGET="linux/arm64" \
  -e ARCH="arm64" \
  -e HOST_UID="$(id -u)" \
  -e HOST_GID="$(id -g)" \
  -v "$core_dir:/work" -w /work \
  alpine:3.24 sh -euxc '
    apk add --no-cache build-base cmake ninja git perl linux-headers tar gzip file
    git config --global --add safe.directory /work
    KVASS_TARGETS="$TARGET" KVASS_PREBUILT_UI=1 KVASS_STATIC_EXECUTABLE=1 sh tools/build.sh "$VERSION"
    mkdir -p /tmp/smoke
    tar -xzf "dist/kvass-core-${VERSION}-linux-${ARCH}.tar.gz" -C /tmp/smoke
    test -f /tmp/smoke/kvass-core/resources/config/default.yaml
    test -f /tmp/smoke/kvass-core/resources/ui/index.html
    file /tmp/smoke/kvass-core/kvass-core
    file /tmp/smoke/kvass-core/kvass-core | grep -F ", stripped"
    if readelf -d /tmp/smoke/kvass-core/kvass-core 2>/dev/null | grep -q "(NEEDED)"; then
      readelf -d /tmp/smoke/kvass-core/kvass-core
      exit 1
    fi
    ver="$(/tmp/smoke/kvass-core/kvass-core version)"
    echo "version output: $ver"
    echo "$ver" | grep -F "$VERSION"
    echo "$ver" | grep -F "linux/$ARCH"
    if echo "$ver" | grep -q -E "unknown|-dirty"; then
      echo "Unexpected dirty or unknown commit in version string: $ver" >&2
      exit 1
    fi
    rm -rf /tmp/smoke "build-release-linux-${ARCH}"
    chown -R "$HOST_UID:$HOST_GID" dist
  '
