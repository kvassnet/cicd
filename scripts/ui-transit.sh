#!/usr/bin/env bash
set -euo pipefail
umask 077

mode="${1:?usage: ui-transit.sh <encrypt|decrypt> <src> <dst>}"
src="${2:?missing source path}"
dst="${3:?missing destination path}"

transit_key="$RUNNER_TEMP/transit.key"
transit_pub="$RUNNER_TEMP/transit.pub"
plain_tgz="$RUNNER_TEMP/kvass-ui-dist.tar.gz"

case "$mode" in
  encrypt)
    trap 'rm -f "$transit_key" "$transit_pub" "$plain_tgz"' EXIT
    mkdir -p "$(dirname "$dst")"
    printf '%s\n' "$ARTIFACT_TRANSIT_KEY" > "$transit_key"
    age-keygen -y "$transit_key" > "$transit_pub"
    COPYFILE_DISABLE=1 tar -czf "$plain_tgz" -C "$src" .
    age -R "$transit_pub" -o "$dst" "$plain_tgz"
    ;;
  decrypt)
    enc_dir="$(dirname "$src")"
    trap 'rm -rf "$transit_key" "$plain_tgz" "$enc_dir"' EXIT
    printf '%s\n' "$ARTIFACT_TRANSIT_KEY" > "$transit_key"
    age -d -i "$transit_key" -o "$plain_tgz" "$src"
    rm -rf "$dst"
    mkdir -p "$dst"
    tar -xzf "$plain_tgz" -C "$dst"
    test -f "$dst/index.html"
    ;;
  *)
    echo "Unknown mode: $mode (expected encrypt|decrypt)" >&2
    exit 1
    ;;
esac
