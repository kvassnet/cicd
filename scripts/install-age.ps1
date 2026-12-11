$ErrorActionPreference = 'Stop'

$url = "https://github.com/FiloSottile/age/releases/download/v1.4.0/age-v1.4.0-windows-amd64.zip"
$expected = "127128b0b996b289f83515cf623665c720260cbfbb3546fbf5954e5f50b7b45f"
$tmpZip = Join-Path $env:RUNNER_TEMP "age.zip"
$ageDir = Join-Path $env:RUNNER_TEMP "age-bin"

try {
  Invoke-WebRequest -Uri $url -OutFile $tmpZip
  $actual = (Get-FileHash -Path $tmpZip -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actual -ne $expected) {
    throw "age SHA-256 mismatch: $actual != $expected"
  }
  if (Test-Path $ageDir) { Remove-Item -Recurse -Force $ageDir }
  Expand-Archive -Path $tmpZip -DestinationPath $ageDir -Force
  $ageExe = Get-ChildItem -Path $ageDir -Filter "age.exe" -Recurse | Select-Object -First 1
  if (-not $ageExe) { throw "age.exe not found after extraction" }
  Add-Content -Path $env:GITHUB_PATH -Value $ageExe.Directory.FullName
} finally {
  Remove-Item -Force $tmpZip -ErrorAction SilentlyContinue
}
