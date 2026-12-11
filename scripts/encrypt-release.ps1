param(
  [Parameter(Mandatory)][string]$CoreDir,
  [Parameter(Mandatory)][string]$Version,
  [Parameter(Mandatory)][string]$TargetLabel,
  [Parameter(Mandatory)][string]$TargetName,
  [Parameter(Mandatory)][string]$OutDir
)

$ErrorActionPreference = 'Stop'

$recipFile = Join-Path $env:RUNNER_TEMP "recip.txt"
$distDir = Join-Path $CoreDir "dist"
$archiveName = "kvass-core-$Version-windows-amd64.zip"
$archivePath = Join-Path $distDir $archiveName

try {
  if (-not (Test-Path $archivePath)) {
    throw "Missing release archive: $archivePath"
  }
  $plainSha = (Get-FileHash -Path $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
  New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
  $tsvPath = Join-Path $OutDir "plain-$TargetName.tsv"
  $tsvLine = "$TargetLabel`t$archiveName`t$plainSha`n"
  [System.IO.File]::WriteAllText($tsvPath, $tsvLine, [System.Text.UTF8Encoding]::new($false))
  [System.IO.File]::WriteAllText($recipFile, ($env:RELEASE_AGE_PUBLIC_KEY + "`n"), [System.Text.UTF8Encoding]::new($false))
  $encOut = Join-Path $OutDir "$archiveName.age"
  & age -R $recipFile -o $encOut $archivePath
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
  Remove-Item -Force $recipFile -ErrorAction SilentlyContinue
  if (Test-Path $distDir) { Remove-Item -Recurse -Force $distDir -ErrorAction SilentlyContinue }
}
