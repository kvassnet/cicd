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
    curl -fsSL "https://dl.google.com/android/repository/commandlinetools-linux-17093898_latest.zip" -o "$tmp_zip"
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

app_build_dir="build-release-android-arm64-app"
smoke=""
trap 'rm -rf ${smoke:+"$smoke"} build-release-android-arm64 "$app_build_dir"' EXIT

KVASS_TARGETS="android/arm64" KVASS_PREBUILT_UI=1 sh tools/build.sh "$version"

# App library is a second product: KVASS_ANDROID_APP_LIB replaces kvass-core
# in apps/CMakeLists.txt, so it cannot share the binary configure.
cmake -S . -B "$app_build_dir" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_TOOLCHAIN_FILE=cmake/toolchains/android-arm64.cmake \
  -DKVASS_ENABLE_LTO="${KVASS_ENABLE_LTO:-ON}" \
  -DKVASS_BUILD_TESTS=OFF \
  -DKVASS_BUILD_TOOLS=OFF \
  -DKVASS_VERSION_OVERRIDE="$version" \
  -DKVASS_COMMIT="$commit" \
  -DKVASS_ANDROID_APP_LIB=ON
cmake --build "$app_build_dir" --target kvass_android --config Release -j -- -k 0

app_lib="$app_build_dir/apps/libkvass_android.so"
if [ ! -f "$app_lib" ] && [ -f "$app_build_dir/libkvass_android.so" ]; then
  app_lib="$app_build_dir/libkvass_android.so"
fi
test -f "$app_lib"

set -- "$ndk"/toolchains/llvm/prebuilt/*/bin/llvm-strip
llvm_strip="$1"
test -x "$llvm_strip"
# Keep JNI exports in .dynsym; --strip-all would drop them.
"$llvm_strip" --strip-unneeded "$app_lib"

smoke="$(mktemp -d)"

archive="dist/kvass-core-${version}-android-arm64.tar.gz"
test -f "$archive"
tar -xzf "$archive" -C "$smoke"
cp "$app_lib" "$smoke/kvass-core/libkvass_android.so"
COPYFILE_DISABLE=1 tar -czf "$archive" -C "$smoke" kvass-core
(
  cd dist
  set -- kvass-core-*.tar.gz kvass-core-*.zip
  kept=()
  for f in "$@"; do
    if [ -f "$f" ]; then
      kept+=("$f")
    fi
  done
  test "${#kept[@]}" -ge 1
  (shasum -a 256 "${kept[@]}" 2>/dev/null || sha256sum "${kept[@]}") > SHA256SUMS
)

bin="$smoke/kvass-core/kvass-core"
lib="$smoke/kvass-core/libkvass_android.so"
test -f "$smoke/kvass-core/resources/config/default.yaml"
test -f "$smoke/kvass-core/resources/ui/index.html"
test -x "$bin"
test -f "$lib"
file "$bin"
file "$bin" | grep -F ", stripped"
file "$lib"
file "$lib" | grep -F "shared object"
file "$lib" | grep -F ", stripped"

set -- "$ndk"/toolchains/llvm/prebuilt/*/bin/llvm-readelf
readelf_bin="$1"
test -x "$readelf_bin"
set -- "$ndk"/toolchains/llvm/prebuilt/*/bin/llvm-strings
strings_bin="$1"
test -x "$strings_bin"
set -- "$ndk"/toolchains/llvm/prebuilt/*/bin/llvm-nm
nm_bin="$1"
test -x "$nm_bin"

check_android_elf() {
  local elf="$1"
  local require_interpreter="$2"
  local hdr phdr load_count align needed
  hdr="$("$readelf_bin" -h "$elf")"
  echo "$hdr"
  echo "$hdr" | grep -E 'Type:[[:space:]]+DYN \('
  echo "$hdr" | grep -E 'Machine:[[:space:]]+AArch64$'
  phdr="$("$readelf_bin" -W -l "$elf")"
  echo "$phdr"
  if [ "$require_interpreter" = "1" ]; then
    echo "$phdr" | grep -F "[Requesting program interpreter: /system/bin/linker64]"
  fi

  load_count=0
  for align in $(echo "$phdr" | awk '$1 == "LOAD" { print $NF }'); do
    load_count=$((load_count + 1))
    if [ $((align)) -lt $((0x4000)) ]; then
      echo "LOAD segment alignment $align < 0x4000 (16 KiB)" >&2
      exit 1
    fi
  done
  test "$load_count" -ge 2

  if "$readelf_bin" -W -S "$elf" | grep -q '\.symtab'; then
    echo "Expected stripped ELF without .symtab: $elf" >&2
    exit 1
  fi

  needed="$("$readelf_bin" -W -d "$elf" | sed -n 's/.*(NEEDED).*Shared library: \[\(.*\)\]/\1/p')"
  echo "NEEDED shared libraries:"
  echo "$needed"
  echo "$needed" | grep -Fx "libc.so"
  if bad="$(echo "$needed" | grep -v -E '^(libc|libm|libdl|liblog)\.so$')"; then
    echo "Unexpected Android dynamic library dependencies:" >&2
    echo "$bad" >&2
    exit 1
  fi
}

check_android_elf "$bin" 1
check_android_elf "$lib" 0

"$strings_bin" "$bin" | grep -Fx "$version"
"$strings_bin" "$bin" | grep -Fx "$commit"
"$strings_bin" "$bin" | grep -Fx "android"
"$strings_bin" "$bin" | grep -Fx "arm64"
if "$strings_bin" "$bin" | grep -Fx "${commit}-dirty"; then
  echo "Unexpected dirty commit in binary" >&2
  exit 1
fi

dynsyms="$("$nm_bin" -D --defined-only "$lib")"
echo "$dynsyms"
for sym in \
  JNI_OnLoad \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeStart \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeStop \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeRunning \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeStatus \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeSetRootGranted \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeReload \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeSetProtect \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeUpdateNetworkSnapshot \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeRuntimeSnapshot \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeSelectPolicy \
  Java_com_kvassnet_kfa_engine_NativeCore_nativePatchSettings \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeQueryDns \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeFlushDns \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeTrimMemory \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeTestPolicy \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeMatchRule \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeAddTemporaryRule \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeRemoveTemporaryRule \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeStartCaptureSession \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeStopCaptureSession \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeReadCaptureSession \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeStartPacketCaptureSession \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeStopPacketCaptureSession \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeReadPacketCaptureSession \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeGenerateMitmCa \
  Java_com_kvassnet_kfa_engine_NativeCore_nativeExportMitmCa
do
  echo "$dynsyms" | grep -E "[[:space:]]${sym}$"
done
if echo "$dynsyms" | grep -F "KvassAndroidJniHostAnchor"; then
  echo "App library exported the host JNI stub" >&2
  exit 1
fi
