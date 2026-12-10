param(
  [string[]]$Targets = @("arm64-v8a", "x86_64"),
  [switch]$Release,
  [int]$MinSdk = 24
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$coreManifest = Join-Path $repoRoot "core\Cargo.toml"
$jniLibs = Join-Path $repoRoot "app\android\app\src\main\jniLibs"

if (-not $env:ANDROID_NDK_HOME) {
  $ndkRoot = "D:\Android\Sdk\ndk"
  if ($env:ANDROID_HOME) { $ndkRoot = Join-Path $env:ANDROID_HOME "ndk" }
  $latest = Get-ChildItem $ndkRoot -Directory -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending |
    Select-Object -First 1
  if ($latest) {
    $env:ANDROID_NDK_HOME = $latest.FullName
  }
}

if (-not $env:ANDROID_NDK_HOME -or -not (Test-Path $env:ANDROID_NDK_HOME)) {
  throw "ANDROID_NDK_HOME tidak ditemukan. Pasang Android NDK terlebih dahulu."
}

$argsList = @("ndk", "--platform", "$MinSdk", "-o", $jniLibs)
foreach ($t in $Targets) {
  $argsList += @("-t", $t)
}
$argsList += @("build", "-p", "lumen-core")
if ($Release) {
  $argsList += "--release"
}

Write-Host "Running: cargo $($argsList -join ' ')"
Push-Location (Join-Path $repoRoot "core")
try {
  & cargo @argsList
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
  Pop-Location
}

Get-ChildItem $jniLibs -Recurse -Filter "liblumen_core.so" |
  Select-Object FullName, Length |
  Format-Table -AutoSize
