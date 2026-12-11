#!/usr/bin/env bash
set -euo pipefail
umask 077

core_dir="${1:?usage: encrypt-release.sh <core_dir> <version> <target_label> <target_name> <os> <arch> <out_dir>}"
version="${2:?missing version}"
target_label="${3:?missing target_label}"
target_name="${4:?missing target_name}"
os_name="${5:?missing os}"
arch_name="${6:?missing arch}"
out_dir="${7:?missing out_dir}"

recip_file="$RUNNER_TEMP/recip.txt"
trap 'rm -f "$recip_file"; rm -rf "$core_dir/dist"' EXIT

archive_name="kvass-core-${version}-${os_name}-${arch_name}.tar.gz"
archive_path="${core_dir}/dist/${archive_name}"
test -f "$archive_path"

if command -v sha256sum >/dev/null 2>&1; then
  plain_sha="$(sha256sum "$archive_path" | awk '{print $1}')"
else
  plain_sha="$(shasum -a 256 "$archive_path" | awk '{print $1}')"
fi

mkdir -p "$out_dir"
printf '%s\t%s\t%s\n' "$target_label" "$archive_name" "$plain_sha" > "$out_dir/plain-${target_name}.tsv"
printf '%s\n' "$RELEASE_AGE_PUBLIC_KEY" > "$recip_file"
age -R "$recip_file" -o "$out_dir/${archive_name}.age" "$archive_path"
