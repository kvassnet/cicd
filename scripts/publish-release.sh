#!/usr/bin/env bash
set -euo pipefail

dist_dir="${1:-dist}"
targets=(darwin-arm64 linux-arm64 linux-amd64 windows-amd64 android-arm64)

test -f "${dist_dir}/kvass-core-${VERSION}-darwin-arm64.tar.gz.age"
test -f "${dist_dir}/kvass-core-${VERSION}-linux-arm64.tar.gz.age"
test -f "${dist_dir}/kvass-core-${VERSION}-linux-amd64.tar.gz.age"
test -f "${dist_dir}/kvass-core-${VERSION}-windows-amd64.zip.age"
test -f "${dist_dir}/kvass-core-${VERSION}-android-arm64.tar.gz.age"
for name in "${targets[@]}"; do
  test -f "${dist_dir}/plain-${name}.tsv"
done

(
  cd "$dist_dir"
  LC_ALL=C sha256sum kvass-core-*.age > SHA256SUMS
  sha256sum -c SHA256SUMS
  cat SHA256SUMS
)

notes_file="$(mktemp)"
trap 'rm -f "$notes_file"' EXIT

{
  echo "## ${VERSION}"
  echo ""
  echo "- kvass-core: \`${CORE_SHORT}\`"
  echo "- kvass-ui: \`${UI_SHORT}\`"
  echo ""
  echo "| Platform | Archive | Plaintext SHA-256 |"
  echo "|---|---|---|"
  for name in "${targets[@]}"; do
    IFS=$'\t' read -r target filename sha256 < <(tr -d '\r' < "${dist_dir}/plain-${name}.tsv")
    echo "| \`${target}\` | \`${filename}\` | \`${sha256}\` |"
  done
} > "$notes_file"

cat "$notes_file"

args=(
  release create "$VERSION"
  "${dist_dir}"/kvass-core-*.age
  "${dist_dir}/SHA256SUMS"
  --repo "$GITHUB_REPOSITORY"
  --target "${GITHUB_REF_NAME:-main}"
  --title "$VERSION"
  --notes-file "$notes_file"
)
if [ "${PRERELEASE:-false}" = "true" ]; then
  args+=(--prerelease)
fi
gh "${args[@]}"
