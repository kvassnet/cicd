#!/usr/bin/env bash
set -euo pipefail

dist_dir="${1:-dist}"
release_repo="${2:?usage: publish-release.sh <dist_dir> <release_repo> [base_readme]}"
script_dir="$(cd "$(dirname "$0")" && pwd)"
base_readme="${3:-${script_dir}/../README.md}"
targets=(darwin-arm64 linux-arm64 linux-aarch64-cortex-a53 linux-amd64 windows-amd64 android-arm64)
openwrt_arches=(aarch64_generic aarch64_cortex-a76 aarch64_cortex-a72 aarch64_cortex-a53)

test -f "${dist_dir}/kvass-core-${VERSION}-darwin-arm64.tar.gz.age"
test -f "${dist_dir}/kvass-core-${VERSION}-linux-arm64.tar.gz.age"
test -f "${dist_dir}/kvass-core-${VERSION}-linux-aarch64-cortex-a53.tar.gz.age"
test -f "${dist_dir}/kvass-core-${VERSION}-linux-amd64.tar.gz.age"
test -f "${dist_dir}/kvass-core-${VERSION}-windows-amd64.zip.age"
test -f "${dist_dir}/kvass-core-${VERSION}-android-arm64.tar.gz.age"
for arch in "${openwrt_arches[@]}"; do
  test -f "${dist_dir}/kvass-core-${VERSION}-openwrt-${arch}.apk"
  test -f "${dist_dir}/kvass-core-${VERSION}-openwrt-${arch}.ipk"
done
for name in "${targets[@]}" openwrt-aarch64_generic openwrt-aarch64_cortex-a76 openwrt-aarch64_cortex-a72 openwrt-aarch64_cortex-a53; do
  test -f "${dist_dir}/plain-${name}.tsv"
done

(
  cd "$dist_dir"
  LC_ALL=C sha256sum kvass-core-*.age kvass-core-*-openwrt-*.apk kvass-core-*-openwrt-*.ipk > SHA256SUMS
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
  for name in "${targets[@]}" openwrt-aarch64_generic openwrt-aarch64_cortex-a76 openwrt-aarch64_cortex-a72 openwrt-aarch64_cortex-a53; do
    while IFS=$'\t' read -r target filename sha256; do
      [ -n "${filename:-}" ] || continue
      echo "| \`${target}\` | \`${filename}\` | \`${sha256}\` |"
    done < <(tr -d '\r' < "${dist_dir}/plain-${name}.tsv")
  done
} > "$notes_file"

cat "$notes_file"

test -f "$base_readme"
readme="${release_repo}/README.md"
cp "$base_readme" "$readme"
if [ -s "$readme" ]; then
  if [ "$(tail -c 1 "$readme" | wc -l)" -eq 0 ]; then
    printf '\n' >> "$readme"
  fi
  printf '\n' >> "$readme"
fi
printf '## %s\n\n- kvass-core: `%s`\n- kvass-ui: `%s`\n' \
  "$VERSION" "$CORE_SHORT" "$UI_SHORT" >> "$readme"

git -C "$release_repo" config user.name "github-actions[bot]"
git -C "$release_repo" config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git -C "$release_repo" add README.md
git -C "$release_repo" commit -m "release: ${VERSION}"
git -C "$release_repo" tag -a "$VERSION" -m "Release ${VERSION}"
git -C "$release_repo" push --atomic origin HEAD:refs/heads/build "refs/tags/${VERSION}"

args=(
  release create "$VERSION"
  "${dist_dir}"/kvass-core-*.age
  "${dist_dir}"/kvass-core-*-openwrt-*.apk
  "${dist_dir}"/kvass-core-*-openwrt-*.ipk
  "${dist_dir}/SHA256SUMS"
  --repo "$GITHUB_REPOSITORY"
  --verify-tag
  --title "$VERSION"
  --notes-file "$notes_file"
)
if [ "${PRERELEASE:-false}" = "true" ]; then
  args+=(--prerelease)
fi
gh "${args[@]}"
