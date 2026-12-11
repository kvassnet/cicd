#!/usr/bin/env bash
set -euo pipefail
umask 077

recip_file="$RUNNER_TEMP/recip.txt"
transit_file="$RUNNER_TEMP/transit.key"
trap 'rm -f "$recip_file" "$transit_file"' EXIT

if [ -z "${RELEASE_AGE_PUBLIC_KEY//[[:space:]]/}" ]; then
  echo "ERROR: secret RELEASE_AGE_PUBLIC_KEY is empty" >&2
  exit 1
fi
printf '%s\n' "$RELEASE_AGE_PUBLIC_KEY" > "$recip_file"
if ! grep -Eq '^[[:space:]]*age1' "$recip_file"; then
  echo "ERROR: RELEASE_AGE_PUBLIC_KEY has no valid age1 recipient line" >&2
  exit 1
fi
printf 'check' | age -R "$recip_file" -o /dev/null

if [ -z "${ARTIFACT_TRANSIT_KEY//[[:space:]]/}" ]; then
  echo "ERROR: secret ARTIFACT_TRANSIT_KEY is empty" >&2
  exit 1
fi
printf '%s\n' "$ARTIFACT_TRANSIT_KEY" > "$transit_file"
age-keygen -y "$transit_file" >/dev/null
