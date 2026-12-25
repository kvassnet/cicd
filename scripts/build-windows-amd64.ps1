param(
  [Parameter(Mandatory)][string]$CoreDir,
  [Parameter(Mandatory)][string]$Version
)

$ErrorActionPreference = 'Stop'

Push-Location $CoreDir
try {
  $vsPath = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -property installationPath
  Import-Module "$vsPath\Common7\Tools\Microsoft.VisualStudio.DevShell.dll"
  Enter-VsDevShell -VsInstallPath $vsPath -SkipAutomaticLocation -DevCmdArguments "-arch=x64 -host_arch=x64"

  if (-not (Get-Command ninja -ErrorAction SilentlyContinue)) {
    choco install ninja -y
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
  }
  if (-not (Get-Command nasm -ErrorAction SilentlyContinue)) {
    choco install nasm -y
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
  }
  if (Test-Path "C:\Program Files\NASM") {
    $env:PATH = "C:\Program Files\NASM;$env:PATH"
  }
  if (-not (Test-Path "resources\ui\index.html")) {
    throw "resources\ui\index.html not found"
  }

  $commit = (git rev-parse --short=8 HEAD).Trim()
  if ([string]::IsNullOrWhiteSpace($commit)) { throw "failed to read git commit" }

  # Disable MSVC /LTCG on Windows CI: monolithic pass-2 LTO exceeds 16 GiB runner heap (C1002).
  $buildDir = "build-release-windows-amd64"
  & cmake -S . -B $buildDir -G Ninja `
    -DCMAKE_BUILD_TYPE=Release `
    -DKVASS_AMD64_V3=ON `
    -DKVASS_STATIC_WINDOWS=ON `
    -DKVASS_REQUIRE_ASM=ON `
    -DKVASS_ENABLE_LTO=OFF `
    -DKVASS_BUILD_TESTS=OFF `
    -DKVASS_BUILD_TOOLS=OFF `
    -DKVASS_VERSION_OVERRIDE="$Version" `
    -DKVASS_COMMIT="$commit"
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

  & cmake --build $buildDir --target kvass-core -j -- -k 0
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

  if (Test-Path dist) { Remove-Item -Recurse -Force dist }
  $stage = "dist\stage-windows-amd64\kvass-core"
  New-Item -ItemType Directory -Force -Path "$stage\resources\config" | Out-Null
  Copy-Item "$buildDir\kvass-core.exe" "$stage\kvass-core.exe"
  $wintunDll = Join-Path $buildDir "wintun.dll"
  if (-not (Test-Path $wintunDll)) {
    $vendored = "third_party\wintun\bin\amd64\wintun.dll"
    if (Test-Path $vendored) {
      $wintunDll = $vendored
    } else {
      $zip = Join-Path $env:TEMP "wintun-0.14.1.zip"
      $extract = Join-Path $env:TEMP ("wintun-" + [System.Guid]::NewGuid().ToString("N"))
      Invoke-WebRequest -Uri "https://www.wintun.net/builds/wintun-0.14.1.zip" -OutFile $zip
      $hash = (Get-FileHash -Algorithm SHA256 -Path $zip).Hash.ToLowerInvariant()
      if ($hash -ne "07c256185d6ee3652e09fa55c0b673e2624b565e02c4b9091c79ca7d2f24ef51") {
        throw "wintun-0.14.1.zip SHA-256 mismatch: $hash"
      }
      Expand-Archive -Path $zip -DestinationPath $extract -Force
      $wintunDll = Join-Path $extract "wintun\bin\amd64\wintun.dll"
    }
  }
  if (-not (Test-Path $wintunDll)) { throw "missing wintun.dll for Windows release archive" }
  Copy-Item $wintunDll "$stage\wintun.dll"
  $wintunLicense = "third_party\wintun\prebuilt-binaries-license.txt"
  if (Test-Path $wintunLicense) {
    Copy-Item $wintunLicense "$stage\wintun-LICENSE.txt"
  }
  Copy-Item "resources\config\default.yaml" "$stage\resources\config\default.yaml"
  Copy-Item -Recurse "resources\ui" "$stage\resources\ui"

  $archive = "dist\kvass-core-$Version-windows-amd64.zip"
  Compress-Archive -Path $stage -DestinationPath $archive -Force

  $smoke = Join-Path ([System.IO.Path]::GetTempPath()) ("kvass-smoke-" + [System.Guid]::NewGuid().ToString("N"))
  Expand-Archive -Path $archive -DestinationPath $smoke -Force
  try {
    if (-not (Test-Path "$smoke\kvass-core\resources\config\default.yaml")) { throw "missing default.yaml" }
    if (-not (Test-Path "$smoke\kvass-core\resources\ui\index.html")) { throw "missing ui/index.html" }
    if (-not (Test-Path "$smoke\kvass-core\wintun.dll")) { throw "missing wintun.dll" }
    $deps = (& dumpbin /dependents "$smoke\kvass-core\kvass-core.exe" | Out-String)
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Write-Host $deps
    if ($deps -match "(?i)(VCRUNTIME140|MSVCP140|ucrtbased)") {
      throw "Unexpected dynamic MSVC runtime dependency in kvass-core.exe:`n$deps"
    }
    $ver = (& "$smoke\kvass-core\kvass-core.exe" version | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Write-Host "version output: $ver"
    if (-not $ver.Contains($Version)) { throw "version output missing $Version" }
    if (-not $ver.Contains("windows/amd64")) { throw "version output missing windows/amd64" }
    if ($ver -match "unknown|-dirty") { throw "unexpected dirty or unknown commit: $ver" }
  } finally {
    Remove-Item -Recurse -Force $smoke, "dist\stage-windows-amd64", $buildDir -ErrorAction SilentlyContinue
  }
} finally {
  Pop-Location
}
