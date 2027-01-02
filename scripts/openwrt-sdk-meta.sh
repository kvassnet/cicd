#!/usr/bin/env bash
# Print OpenWrt SDK identity for one package architecture.
# Usage: openwrt-sdk-meta.sh <architecture>
# Output lines: sdk_target=... sdk_file=... sdk_sha=...

set -euo pipefail

arch="${1:?usage: openwrt-sdk-meta.sh <architecture>}"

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

printf 'sdk_target=%s\n' "$sdk_target"
printf 'sdk_file=%s\n' "$sdk_file"
printf 'sdk_sha=%s\n' "$sdk_sha"
