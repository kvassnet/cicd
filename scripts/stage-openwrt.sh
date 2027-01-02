#!/usr/bin/env bash
set -euo pipefail
umask 077

core_dir="${1:?usage: stage-openwrt.sh <core_dir> <version> <architecture> <target_label> <target_name> <out_dir>}"
version="${2:?missing version}"
arch="${3:?missing architecture}"
target_label="${4:?missing target_label}"
target_name="${5:?missing target_name}"
out_dir="${6:?missing out_dir}"

apk_name="kvass-core-${version}-openwrt-${arch}.apk"
ipk_name="kvass-core-${version}-openwrt-${arch}.ipk"
apk_path="${core_dir}/dist/${apk_name}"
ipk_path="${core_dir}/dist/${ipk_name}"
test -f "$apk_path"
test -f "$ipk_path"

trap 'rm -rf "$core_dir/dist"' EXIT

apk_sha="$(sha256sum "$apk_path" | awk '{print $1}')"
ipk_sha="$(sha256sum "$ipk_path" | awk '{print $1}')"

mkdir -p "$out_dir"
{
  printf '%s\t%s\t%s\n' "$target_label" "$apk_name" "$apk_sha"
  printf '%s\t%s\t%s\n' "$target_label" "$ipk_name" "$ipk_sha"
} > "$out_dir/plain-${target_name}.tsv"
cp "$apk_path" "$out_dir/$apk_name"
cp "$ipk_path" "$out_dir/$ipk_name"
