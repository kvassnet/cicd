#!/usr/bin/env bash
set -euo pipefail

core_dir="$(cd "${1:?usage: build-openwrt.sh <core_dir> <version> <architecture>}" && pwd)"
version="${2:?missing version}"
arch="${3:?missing architecture}"
script_dir="$(cd "$(dirname "$0")" && pwd)"

case "$arch" in
  aarch64_generic)
    sdk_target="armsr/armv8"
    sdk_file="openwrt-sdk-25.12.7-armsr-armv8_gcc-14.3.0_musl.Linux-x86_64.tar.zst"
    sdk_sha="ad105188a7a5152096a49123c679d0a2ffdb921dedb3c0d048b726568abf4d34"
    ;;
  aarch64_cortex-a53)
    sdk_target="mediatek/filogic"
    sdk_file="openwrt-sdk-25.12.7-mediatek-filogic_gcc-14.3.0_musl.Linux-x86_64.tar.zst"
    sdk_sha="de190954b4beff475f1b1a4dcd076ad55612a66ab3db4e01abada876ef8348bb"
    ;;
  aarch64_cortex-a72)
    sdk_target="bcm27xx/bcm2711"
    sdk_file="openwrt-sdk-25.12.7-bcm27xx-bcm2711_gcc-14.3.0_musl.Linux-x86_64.tar.zst"
    sdk_sha="8b3a13f5ab99037556db6bd52e3c0e337b44f817d222e65cddde322cf31c4d50"
    ;;
  aarch64_cortex-a76)
    sdk_target="bcm27xx/bcm2712"
    sdk_file="openwrt-sdk-25.12.7-bcm27xx-bcm2712_gcc-14.3.0_musl.Linux-x86_64.tar.zst"
    sdk_sha="b2af26efdf503dec5b58a6743074b177f3c13c176696b2c6260fe0413c3285ef"
    ;;
  *)
    echo "unsupported OpenWrt architecture: $arch" >&2
    exit 1
    ;;
esac

test "$(uname -s)" = "Linux"
test "$(uname -m)" = "x86_64"

need_pkgs=()
command -v zstd >/dev/null 2>&1 || need_pkgs+=(zstd)
command -v ninja >/dev/null 2>&1 || need_pkgs+=(ninja-build)
command -v cmake >/dev/null 2>&1 || need_pkgs+=(cmake)
command -v file >/dev/null 2>&1 || need_pkgs+=(file)
command -v readelf >/dev/null 2>&1 || need_pkgs+=(binutils)
# ubuntu-26.04 no longer ships an installable qemu-user-static package.
# qemu-user provides /usr/bin/qemu-aarch64, which the smoke test already accepts.
if ! command -v qemu-aarch64-static >/dev/null 2>&1 && ! command -v qemu-aarch64 >/dev/null 2>&1; then
  need_pkgs+=(qemu-user)
fi
if [ "${#need_pkgs[@]}" -gt 0 ]; then
  sudo apt-get update -qq
  sudo apt-get install -y -qq "${need_pkgs[@]}"
fi
command -v zstd >/dev/null
command -v cmake >/dev/null
command -v ninja >/dev/null
command -v python3 >/dev/null
command -v qemu-aarch64-static >/dev/null 2>&1 || command -v qemu-aarch64 >/dev/null

cache_root="${OPENWRT_CACHE_DIR:-${RUNNER_TEMP:-/tmp}/openwrt-sdk}"
mkdir -p "$cache_root"
sdk_archive="$cache_root/$sdk_file"
sdk_dir="$cache_root/${sdk_file%.tar.zst}"

download_archive() {
  local dest="$1" sha="$2" url_path="$3"
  if [ -f "$dest" ] && echo "$sha  $dest" | sha256sum -c --status; then
    return 0
  fi
  local url
  for url in \
    "https://downloads.cdn.openwrt.org/releases/25.12.7/targets/${url_path}" \
    "https://downloads.openwrt.org/releases/25.12.7/targets/${url_path}"; do
    if curl -fL --retry 4 --retry-delay 4 -C - -o "$dest.partial" "$url"; then
      if echo "$sha  $dest.partial" | sha256sum -c; then
        mv "$dest.partial" "$dest"
        return 0
      fi
    fi
    rm -f "$dest.partial"
  done
  echo "failed to download $url_path" >&2
  return 1
}

if [ ! -x "$sdk_dir/staging_dir/host/bin/apk" ]; then
  download_archive "$sdk_archive" "$sdk_sha" "${sdk_target}/${sdk_file}"
  rm -rf "$sdk_dir"
  mkdir -p "$sdk_dir"
  tar --zstd -xf "$sdk_archive" -C "$sdk_dir" --strip-components=1
fi
test -x "$sdk_dir/staging_dir/host/bin/apk"

export OPENWRT_SDK="$sdk_dir"
export OPENWRT_ARCH="$arch"
export STAGING_DIR="$sdk_dir/staging_dir"
export CMAKE_TOOLCHAIN_FILE="$script_dir/openwrt-toolchain.cmake"

toolchain_bin="$(echo "$sdk_dir"/staging_dir/toolchain-*/bin)"
test -d "$toolchain_bin"
cross_gcc="$(echo "$toolchain_bin"/*-openwrt-linux-musl-gcc)"
cross_gxx="$(echo "$toolchain_bin"/*-openwrt-linux-musl-g++)"
cross_strip="$(echo "$toolchain_bin"/*-openwrt-linux-musl-strip)"
test -x "$cross_gcc"
test -x "$cross_gxx"
test -x "$cross_strip"
host_bin="$cache_root/host-bin-$arch"
mkdir -p "$host_bin"
# OpenWrt strip is a wrapper that resolves host loader paths from $0. A symlink
# placed in host-bin would make dirname($0) miss staging_dir/host/lib.
# Remove any previous symlink first so this write cannot follow it into the SDK.
rm -f "$host_bin/strip"
cat > "$host_bin/strip" <<EOF
#!/usr/bin/env bash
exec "$cross_strip" "\$@"
EOF
chmod 0755 "$host_bin/strip"
# kvass-core builds with -Wsign-conversion -Werror; musl CMSG_NXTHDR trips that warning.
# Fully static C++ links also need libgcc_eh after the other archives.
cat > "$host_bin/openwrt-cc" <<EOF
#!/usr/bin/env bash
compile=0
for arg in "\$@"; do
  if [ "\$arg" = "-c" ]; then
    compile=1
    break
  fi
done
if [ "\$compile" = "1" ]; then
  exec "$cross_gcc" "\$@" -Wno-sign-conversion
fi
exec "$cross_gcc" "\$@" -Wl,--no-as-needed -lgcc_eh -lgcc
EOF
cat > "$host_bin/openwrt-cxx" <<EOF
#!/usr/bin/env bash
compile=0
for arg in "\$@"; do
  if [ "\$arg" = "-c" ]; then
    compile=1
    break
  fi
done
if [ "\$compile" = "1" ]; then
  exec "$cross_gxx" "\$@" -Wno-sign-conversion
fi
exec "$cross_gxx" "\$@" -Wl,--no-as-needed -lgcc_eh -lgcc
EOF
chmod 0755 "$host_bin/openwrt-cc" "$host_bin/openwrt-cxx"
export OPENWRT_CC="$host_bin/openwrt-cc"
export OPENWRT_CXX="$host_bin/openwrt-cxx"
export PATH="$host_bin:$toolchain_bin:$PATH"

pkg_version="$(python3 "$script_dir/openwrt-pkg-version.py" "$version")"
apk_name="kvass-core-${version}-openwrt-${arch}.apk"
ipk_name="kvass-core-${version}-openwrt-${arch}.ipk"

work="$(mktemp -d)"
stage="$work/root"
cleanup() {
  if [ -n "${work:-}" ] && [ -d "$work" ]; then
    rm -rf "$work" 2>/dev/null || sudo rm -rf "$work"
  fi
}
trap cleanup EXIT

kvass_target="linux/arm64"
build_dir="build-release-linux-arm64"
if [ "$arch" = "aarch64_cortex-a53" ]; then
  kvass_target="linux/aarch64-cortex-a53"
  build_dir="build-release-linux-aarch64-cortex-a53"
fi

# linux/arm64 is shared by generic, cortex-a72 and cortex-a76. Reusing objects
# compiled for another OpenWrt CPU would ship the wrong binary.
(
  cd "$core_dir"
  test -f resources/ui/index.html
  stamp="$build_dir/.kvass-openwrt-arch"
  if [ -d "$build_dir" ]; then
    prev="$(cat "$stamp" 2>/dev/null || true)"
    if [ "$prev" != "$arch" ]; then
      rm -rf "$build_dir"
    fi
  fi
  KVASS_TARGETS="$kvass_target" KVASS_PREBUILT_UI=1 KVASS_STATIC_EXECUTABLE=1 sh tools/build.sh "$version"
  mkdir -p "$build_dir"
  printf '%s\n' "$arch" > "$stamp"
)

archive=""
if [ -f "$core_dir/dist/kvass-core-${version}-linux-arm64.tar.gz" ]; then
  archive="$core_dir/dist/kvass-core-${version}-linux-arm64.tar.gz"
elif [ -f "$core_dir/dist/kvass-core-${version}-linux-aarch64-cortex-a53.tar.gz" ]; then
  archive="$core_dir/dist/kvass-core-${version}-linux-aarch64-cortex-a53.tar.gz"
else
  echo "missing linux release archive after OpenWrt build" >&2
  ls -l "$core_dir/dist" >&2 || true
  exit 1
fi

smoke="$work/smoke"
mkdir -p "$smoke" "$stage/usr/bin" "$stage/usr/lib/kvass"
tar -xzf "$archive" -C "$smoke"
test -x "$smoke/kvass-core/kvass-core"
test -f "$smoke/kvass-core/resources/config/default.yaml"
test -f "$smoke/kvass-core/resources/ui/index.html"
file "$smoke/kvass-core/kvass-core"
file "$smoke/kvass-core/kvass-core" | grep -F "ARM aarch64"
file "$smoke/kvass-core/kvass-core" | grep -F ", stripped"
if readelf -d "$smoke/kvass-core/kvass-core" 2>/dev/null | grep -q "(NEEDED)"; then
  readelf -d "$smoke/kvass-core/kvass-core"
  exit 1
fi

if command -v qemu-aarch64-static >/dev/null 2>&1; then
  ver="$(qemu-aarch64-static "$smoke/kvass-core/kvass-core" version)"
elif command -v qemu-aarch64 >/dev/null 2>&1; then
  ver="$(qemu-aarch64 "$smoke/kvass-core/kvass-core" version)"
else
  echo "qemu-aarch64 is required to smoke-test the OpenWrt binary" >&2
  exit 1
fi
echo "version output: $ver"
echo "$ver" | grep -F "$version"
echo "$ver" | grep -F "linux/"
if echo "$ver" | grep -q -E "unknown|-dirty"; then
  echo "Unexpected dirty or unknown commit in version string: $ver" >&2
  exit 1
fi

install -m 0755 "$smoke/kvass-core/kvass-core" "$stage/usr/lib/kvass/kvass-core"
mkdir -p "$stage/usr/lib/kvass/resources"
cp -R "$smoke/kvass-core/resources/." "$stage/usr/lib/kvass/resources/"
ln -s ../lib/kvass/kvass-core "$stage/usr/bin/kvass-core"

overlay="$script_dir/openwrt-overlay"
test -d "$overlay"
cp -R "$overlay/." "$stage/"
chmod 0755 "$stage/etc/init.d/kvass" \
  "$stage/etc/uci-defaults/99-kvass" \
  "$stage/usr/libexec/kvass/ctl" \
  "$stage/usr/libexec/rpcd/luci.kvass"
chmod 0644 "$stage/etc/config/kvass" \
  "$stage/usr/share/luci/menu.d/luci-app-kvass.json" \
  "$stage/usr/share/rpcd/acl.d/luci-app-kvass.json" \
  "$stage/www/luci-static/resources/view/kvass/overview.js"
test -x "$stage/usr/libexec/kvass/ctl"
test -f "$stage/www/luci-static/resources/view/kvass/overview.js"
grep -F "gatewayLocked" "$stage/usr/libexec/kvass/ctl" >/dev/null
grep -F "cannot be turned off" "$stage/usr/libexec/kvass/ctl" >/dev/null

mkdir -p "$core_dir/dist"
# apk mkpkg records on-disk ownership. OpenWrt's host apk uses a bundled loader
# that cannot preload fakeroot, so chown the staged tree to root first.
if [ "$(id -u)" -ne 0 ]; then
  sudo chown -R 0:0 "$stage"
fi
python3 "$script_dir/pack-openwrt.py" \
  --stage "$stage" \
  --apk-tool "$sdk_dir/staging_dir/host/bin/apk" \
  --pkg-version "$pkg_version" \
  --arch "$arch" \
  --depends "ca-bundle,kmod-tun,curl,jsonfilter,luci-base" \
  --ipk "$core_dir/dist/$ipk_name" \
  --apk "$core_dir/dist/$apk_name"

test -f "$core_dir/dist/$apk_name"
test -f "$core_dir/dist/$ipk_name"
ls -l "$core_dir/dist/$apk_name" "$core_dir/dist/$ipk_name"

# Drop the intermediate tarball so later encrypt/publish steps only see OpenWrt packages.
rm -f "$core_dir/dist"/kvass-core-*-linux-*.tar.gz "$core_dir/dist/SHA256SUMS"