param(
  [Parameter(Mandatory)][string]$EncFile,
  [Parameter(Mandatory)][string]$TargetDir
)

$ErrorActionPreference = 'Stop'

$transitKey = Join-Path $env:RUNNER_TEMP "transit.key"
$plainTgz = Join-Path $env:RUNNER_TEMP "kvass-ui-dist.tar.gz"
$encDir = Split-Path -Parent $EncFile

try {
  [System.IO.File]::WriteAllText($transitKey, ($env:ARTIFACT_TRANSIT_KEY + "`n"), [System.Text.UTF8Encoding]::new($false))
  & age -d -i $transitKey -o $plainTgz $EncFile
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
  if (Test-Path $TargetDir) { Remove-Item -Recurse -Force $TargetDir }
  New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null
  & tar -xzf $plainTgz -C $TargetDir
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
  if (-not (Test-Path (Join-Path $TargetDir "index.html"))) {
    throw "index.html not found in $TargetDir after decrypt"
  }
} finally {
  Remove-Item -Force $transitKey, $plainTgz -ErrorAction SilentlyContinue
  Remove-Item -Recurse -Force $encDir -ErrorAction SilentlyContinue
}
