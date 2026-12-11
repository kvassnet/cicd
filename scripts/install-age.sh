#!/usr/bin/env bash
set -euo pipefail

os="$(uname -s | tr '[:upper:]' '[:lower:]')"
arch="$(uname -m)"

case "$os/$arch" in
  linux/x86_64)
    url="https://github.com/FiloSottile/age/releases/download/v1.4.0/age-v1.4.0-linux-amd64.tar.gz"
    expected="63d2f666efd5456eff86c956449ecb322f2b6eb6c5a5af4714ebb318650867cd"
    ;;
  linux/aarch64|linux/arm64)
    url="https://github.com/FiloSottile/age/releases/download/v1.4.0/age-v1.4.0-linux-arm64.tar.gz"
    expected="2d6f8a8c3eb30f365103993601a71fce71e57eeccf6a4c43c42192f899eab436"
    ;;
  darwin/arm64)
    url="https://github.com/FiloSottile/age/releases/download/v1.4.0/age-v1.4.0-darwin-arm64.tar.gz"
    expected="4df1e454ac5385da12332df159e74c1c834cd59aac80dc084d0dcac3a9ce4876"
    ;;
  *)
    echo "Unsupported runner platform: $os/$arch" >&2
    exit 1
    ;;
esac

tmp_tgz="$RUNNER_TEMP/age.tar.gz"
age_dir="$RUNNER_TEMP/age-bin"
trap 'rm -f "$tmp_tgz"' EXIT

curl -fsSL "$url" -o "$tmp_tgz"
if command -v sha256sum >/dev/null 2>&1; then
  actual="$(sha256sum "$tmp_tgz" | awk '{print $1}')"
else
  actual="$(shasum -a 256 "$tmp_tgz" | awk '{print $1}')"
fi
if [ "$actual" != "$expected" ]; then
  echo "age SHA-256 mismatch: $actual != $expected" >&2
  exit 1
fi

rm -rf "$age_dir"
mkdir -p "$age_dir"
tar -xzf "$tmp_tgz" -C "$age_dir"
age_bin="$(find "$age_dir" -maxdepth 3 -type f -name age -perm -u+x | head -n 1)"
test -n "$age_bin"
dirname "$age_bin" >> "$GITHUB_PATH"
