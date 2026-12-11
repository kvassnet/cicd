#!/usr/bin/env bash
set -euo pipefail

artifacts="$(gh api --paginate "/repos/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}/artifacts" --jq '.artifacts[] | "\(.id)\t\(.name)"' || true)"
if [ -z "$artifacts" ]; then
  exit 0
fi

while IFS=$'\t' read -r aid aname; do
  [ -n "$aid" ] || continue
  delete=false
  if [ "$aname" = "kvass-ui-dist.tar.gz.age" ]; then
    delete=true
  elif [ "${BUILD_RESULT:-}" != "success" ]; then
    delete=true
  elif [ "${DO_PUBLISH:-false}" = "true" ] && [ "${RELEASE_RESULT:-}" = "success" ]; then
    delete=true
  fi
  if [ "$delete" = "true" ]; then
    gh api -X DELETE "/repos/${GITHUB_REPOSITORY}/actions/artifacts/${aid}" >/dev/null || true
  fi
done <<< "$artifacts"
