# CI/CD

Release Build.

## Dispatch

`.github/workflows/release.yml` is `workflow_dispatch` only.

- `core_ref`: kvass-core tag, branch, or commit SHA. Default `main`.
- `ui_ref`: kvass-ui tag, branch, or commit SHA. Default `main`.
- `version`: release tag and artifact version string. Required when `publish=true` and `core_ref` does not start with `v`. The string is used as-is in Git tags and artifact names. Published tags have used a `v` prefix (`v0.6.9`, `v0.7.0-rc.6`). Recent 0.7.0 dry-runs used `0.7.0`.
- `publish`: `true` creates the GitHub Release. `false` is a dry-run.
- `prerelease`: default `true`.
- `targets`: `all`, or a comma/space-separated subset. `publish=true` requires `targets=all`.

kvass-core `CMakeLists.txt` project version is `0.7.0`. Release binaries take the version from the workflow input through `KVASS_VERSION_OVERRIDE`. Untagged local builds report `dev`.

## Artifacts

When `version` is `0.7.0`, a full publish expects:

- `kvass-core-0.7.0-darwin-arm64.tar.gz.age`
- `kvass-core-0.7.0-linux-arm64.tar.gz.age`
- `kvass-core-0.7.0-linux-aarch64-cortex-a53.tar.gz.age`
- `kvass-core-0.7.0-linux-amd64.tar.gz.age`
- `kvass-core-0.7.0-windows-amd64.zip.age`
- `kvass-core-0.7.0-android-arm64.tar.gz.age`
- `kvass-core-0.7.0-openwrt-aarch64_generic.apk`
- `kvass-core-0.7.0-openwrt-aarch64_generic.ipk`
- `kvass-core-0.7.0-openwrt-aarch64_cortex-a76.apk`
- `kvass-core-0.7.0-openwrt-aarch64_cortex-a76.ipk`
- `kvass-core-0.7.0-openwrt-aarch64_cortex-a72.apk`
- `kvass-core-0.7.0-openwrt-aarch64_cortex-a72.ipk`
- `kvass-core-0.7.0-openwrt-aarch64_cortex-a53.apk`
- `kvass-core-0.7.0-openwrt-aarch64_cortex-a53.ipk`
- `SHA256SUMS`

OpenWrt package metadata version is `0.7.0-r1`. Desktop and Android archives are age-encrypted. OpenWrt apk/ipk files are published in plaintext.

The `build` branch is updated by the publish job. Do not merge it into `main`.
