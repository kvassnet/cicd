#!/usr/bin/env bash
set -euo pipefail

core_dir="${1:?usage: build-android-arm64.sh <core_dir> <version>}"
version="${2:?missing version}"

cd "$core_dir"

NDK_VERSION="30.0.16248370"
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}"
if [ ! -d "$sdk" ]; then
  sdk="$HOME/android-sdk"
  mkdir -p "$sdk"
elif [ ! -w "$sdk" ]; then
  sudo chown -R "$(id -u):$(id -g)" "$sdk"
fi

ndk="$sdk/ndk/$NDK_VERSION"
if [ ! -f "$ndk/build/cmake/android.toolchain.cmake" ]; then
  if ! command -v java >/dev/null 2>&1; then
    sudo apt-get update -qq
    sudo apt-get install -y -qq default-jdk-headless unzip curl
  fi
  sdkmgr="$(command -v sdkmanager || true)"
  if [ -z "$sdkmgr" ]; then
    for cand in "$sdk"/cmdline-tools/latest/bin/sdkmanager "$sdk"/cmdline-tools/*/bin/sdkmanager "$sdk"/tools/bin/sdkmanager; do
      if [ -x "$cand" ]; then
        sdkmgr="$cand"
        break
      fi
    done
  fi
  if [ -z "$sdkmgr" ]; then
    tmp_zip="$(mktemp)"
    curl -fsSL "https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip" -o "$tmp_zip"
    mkdir -p "$sdk/cmdline-tools"
    unzip -q "$tmp_zip" -d "$sdk/cmdline-tools"
    rm -f "$tmp_zip"
    mv "$sdk/cmdline-tools/cmdline-tools" "$sdk/cmdline-tools/latest"
    sdkmgr="$sdk/cmdline-tools/latest/bin/sdkmanager"
  fi
  test -x "$sdkmgr"
  yes | "$sdkmgr" --sdk_root="$sdk" --licenses >/dev/null 2>&1 || true
  "$sdkmgr" --sdk_root="$sdk" --install "ndk;$NDK_VERSION"
fi
test -f "$ndk/build/cmake/android.toolchain.cmake"

export ANDROID_HOME="$sdk"
export ANDROID_SDK_ROOT="$sdk"
export ANDROID_NDK_HOME="$ndk"
export ANDROID_NDK_LATEST_HOME="$ndk"
export ANDROID_NDK_ROOT="$ndk"
export ANDROID_NDK="$ndk"
echo "Using Android NDK: $ndk"

if ! command -v ninja >/dev/null 2>&1 || ! command -v file >/dev/null 2>&1; then
  sudo apt-get update -qq
  sudo apt-get install -y -qq ninja-build file
fi

test -z "$(git status --porcelain --untracked-files=no)"
commit="$(git rev-parse --short=8 HEAD)"
test -n "$commit"
KVASS_TARGETS="android/arm64" KVASS_PREBUILT_UI=1 sh tools/build.sh "$version"

smoke="$(mktemp -d)"
trap 'rm -rf "$smoke" build-release-android-arm64' EXIT

tar -xzf "dist/kvass-core-${version}-android-arm64.tar.gz" -C "$smoke"
bin="$smoke/kvass-core/kvass-core"
test -f "$smoke/kvass-core/resources/config/default.yaml"
test -f "$smoke/kvass-core/resources/ui/index.html"
test -x "$bin"
file "$bin"
file "$bin" | grep -F ", stripped"

set -- "$ndk"/toolchains/llvm/prebuilt/*/bin/llvm-readelf
readelf_bin="$1"
test -x "$readelf_bin"
set -- "$ndk"/toolchains/llvm/prebuilt/*/bin/llvm-strings
strings_bin="$1"
test -x "$strings_bin"

hdr="$("$readelf_bin" -h "$bin")"
echo "$hdr"
echo "$hdr" | grep -E 'Type:[[:space:]]+DYN \('
echo "$hdr" | grep -E 'Machine:[[:space:]]+AArch64$'
phdr="$("$readelf_bin" -W -l "$bin")"
echo "$phdr"
echo "$phdr" | grep -F "[Requesting program interpreter: /system/bin/linker64]"

load_count=0
for align in $(echo "$phdr" | awk '$1 == "LOAD" { print $NF }'); do
  load_count=$((load_count + 1))
  if [ $((align)) -lt $((0x4000)) ]; then
    echo "LOAD segment alignment $align < 0x4000 (16 KiB)" >&2
    exit 1
  fi
done
test "$load_count" -ge 2

if "$readelf_bin" -W -S "$bin" | grep -q '\.symtab'; then
  echo "Expected stripped binary without .symtab" >&2
  exit 1
fi

needed="$("$readelf_bin" -W -d "$bin" | sed -n 's/.*(NEEDED).*Shared library: \[\(.*\)\]/\1/p')"
echo "NEEDED shared libraries:"
echo "$needed"
echo "$needed" | grep -Fx "libc.so"
if bad="$(echo "$needed" | grep -v -E '^(libc|libm|libdl|liblog)\.so$')"; then
  echo "Unexpected Android dynamic library dependencies:" >&2
  echo "$bad" >&2
  exit 1
fi

"$strings_bin" "$bin" | grep -Fx "$version"
"$strings_bin" "$bin" | grep -Fx "$commit"
"$strings_bin" "$bin" | grep -Fx "android"
"$strings_bin" "$bin" | grep -Fx "arm64"
if "$strings_bin" "$bin" | grep -Fx "${commit}-dirty"; then
  echo "Unexpected dirty commit in binary" >&2
  exit 1
fi
