<#
.SYNOPSIS
    Membangun paket rilis Lumen (Windows installer + ZIP portabel + Android APK per ABI)
    beserta berkas release-manifest.json untuk pembaruan otomatis GitHub Releases.

.PARAMETER Mode
    - public (default): build rilis publik tanpa opsi pembaruan APK lewat PC Hub.
    - dev: build development dengan LUMEN_DEV_HUB_UPDATE=true serta memperbarui dist/android-update.json.
#>
param(
    [ValidateSet('public', 'dev')]
    [string]$Mode = 'public',
    [string]$ReleaseRepo = 'JhonyKurniawan/Lumen',
    [string]$Notes = '',
    [switch]$SkipWindows,
    [switch]$SkipAndroid,
    [switch]$NoPub
)

$ErrorActionPreference = 'Stop'

$RootDir = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$AppDir = Join-Path $RootDir 'app'
$DistDir = Join-Path $RootDir 'dist'
$PubspecPath = Join-Path $AppDir 'pubspec.yaml'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

if (-not (Test-Path $DistDir)) {
    New-Item -ItemType Directory -Path $DistDir | Out-Null
}

# Baca versi dari app/pubspec.yaml (format: version: 0.2.0+20)
$pubspecRaw = Get-Content -Path $PubspecPath -Raw
if ($pubspecRaw -notmatch '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)(?:\+([0-9]+))?') {
    throw "Gagal membaca versi dari $PubspecPath"
}
$AppVersion = $Matches[1]
$BuildNum = if ($Matches[2]) { [int]$Matches[2] } else { 1 }

$DevFlag = if ($Mode -eq 'dev') { 'true' } else { 'false' }
$DartDefines = @(
    '--dart-define', "LUMEN_DEV_HUB_UPDATE=$DevFlag",
    '--dart-define', "LUMEN_RELEASE_REPO=$ReleaseRepo"
)
$PubFlags = if ($NoPub) { @('--no-pub') } else { @() }

Write-Host "=== Lumen Build ($Mode) v$AppVersion+$BuildNum ===" -ForegroundColor Cyan

function Find-Iscc {
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
        'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
        'C:\Program Files\Inno Setup 6\ISCC.exe'
    )
    foreach ($p in $candidates) {
        if ($p -and (Test-Path $p)) { return $p }
    }
    $cmd = Get-Command iscc -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

$WinInstallerName = "Lumen-Setup-$AppVersion-x64.exe"
$WinInstallerPath = Join-Path $DistDir $WinInstallerName
$WinZipName = "Lumen-$AppVersion-windows-x64.zip"
$WinZipPath = Join-Path $DistDir $WinZipName

if (-not $SkipWindows) {
    $CoreDll = Join-Path $RootDir 'core\target\release\lumen_core.dll'
    if (-not (Test-Path $CoreDll)) {
        throw "lumen_core.dll tidak ditemukan di $CoreDll. Bangun dulu dengan cargo build --release."
    }

    Stop-Process -Name lumen_app -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 600

    Write-Host "[1/3] Membangun Flutter Windows release..." -ForegroundColor Yellow
    Push-Location $AppDir
    try {
        $winArgs = @('build', 'windows', '--release') + $PubFlags + $DartDefines
        & flutter $winArgs
        if ($LASTEXITCODE -ne 0) { throw "flutter build windows gagal (exit $LASTEXITCODE)" }
    } finally {
        Pop-Location
    }

    $WinReleaseDir = Join-Path $AppDir 'build\windows\x64\runner\Release'
    Copy-Item -Path $CoreDll -Destination (Join-Path $WinReleaseDir 'lumen_core.dll') -Force

    Write-Host "[2/3] Membuat arsip portabel $WinZipName..." -ForegroundColor Yellow
    if (Test-Path $WinZipPath) { Remove-Item $WinZipPath -Force }
    Compress-Archive -Path (Join-Path $WinReleaseDir '*') -DestinationPath $WinZipPath -CompressionLevel Optimal

    $IsccPath = Find-Iscc
    if (-not $IsccPath) {
        throw 'Inno Setup (ISCC.exe) tidak ditemukan. Pasang Inno Setup 6 terlebih dahulu.'
    }
    Write-Host "[3/3] Membuat installer Windows $WinInstallerName..." -ForegroundColor Yellow
    $IssPath = Join-Path $PSScriptRoot 'lumen_windows.iss'
    & $IsccPath "/DMyAppVersion=$AppVersion" $IssPath
    if ($LASTEXITCODE -ne 0) { throw "ISCC.exe gagal (exit $LASTEXITCODE)" }
}

$Arm64Name = "Lumen-$AppVersion-android-arm64-v8a.apk"
$X64Name = "Lumen-$AppVersion-android-x86_64.apk"
$Arm64Path = Join-Path $DistDir $Arm64Name
$X64Path = Join-Path $DistDir $X64Name
$Arm64Code = 2000 + $BuildNum
$X64Code = 4000 + $BuildNum

if (-not $SkipAndroid) {
    $Arm64So = Join-Path $AppDir 'android\app\src\main\jniLibs\arm64-v8a\liblumen_core.so'
    $X64So = Join-Path $AppDir 'android\app\src\main\jniLibs\x86_64\liblumen_core.so'
    if (-not (Test-Path $Arm64So) -or -not (Test-Path $X64So)) {
        throw 'liblumen_core.so belum tersedia di jniLibs. Jalankan scripts/build_android_rust.ps1 terlebih dahulu.'
    }

    Write-Host "[Android] Membangun APK split-per-abi..." -ForegroundColor Yellow
    Push-Location $AppDir
    try {
        $apkArgs = @('build', 'apk', '--release', '--split-per-abi') + $PubFlags + $DartDefines
        & flutter $apkArgs
        if ($LASTEXITCODE -ne 0) { throw "flutter build apk gagal (exit $LASTEXITCODE)" }
    } finally {
        Pop-Location
    }

    $ApkOutDir = Join-Path $AppDir 'build\app\outputs\flutter-apk'
    Copy-Item -Path (Join-Path $ApkOutDir 'app-arm64-v8a-release.apk') -Destination $Arm64Path -Force
    Copy-Item -Path (Join-Path $ApkOutDir 'app-x86_64-release.apk') -Destination $X64Path -Force

    $MetaPath = Join-Path $ApkOutDir 'output-metadata.json'
    if (Test-Path $MetaPath) {
        $meta = Get-Content -Path $MetaPath -Raw | ConvertFrom-Json
        foreach ($el in $meta.elements) {
            foreach ($f in $el.filters) {
                if ($f.filterType -eq 'ABI' -and $f.value -eq 'arm64-v8a') {
                    $Arm64Code = [int]$el.versionCode
                } elseif ($f.filterType -eq 'ABI' -and $f.value -eq 'x86_64') {
                    $X64Code = [int]$el.versionCode
                }
            }
        }
    }
}

$ReleaseBaseUrl = "https://github.com/$ReleaseRepo/releases/download/v$AppVersion"
$Manifest = [ordered]@{
    version_name = $AppVersion
    notes        = $Notes
}

if (Test-Path $WinInstallerPath) {
    $winInfo = Get-Item $WinInstallerPath
    $winSha = (Get-FileHash -Algorithm SHA256 -Path $WinInstallerPath).Hash.ToLowerInvariant()
    $Manifest['windows'] = [ordered]@{
        filename   = $WinInstallerName
        url        = "$ReleaseBaseUrl/$WinInstallerName"
        sha256     = $winSha
        size_bytes = [int64]$winInfo.Length
    }
}

$AndroidEntries = [ordered]@{}
if (Test-Path $Arm64Path) {
    $a64Info = Get-Item $Arm64Path
    $a64Sha = (Get-FileHash -Algorithm SHA256 -Path $Arm64Path).Hash.ToLowerInvariant()
    $AndroidEntries['arm64-v8a'] = [ordered]@{
        filename     = $Arm64Name
        url          = "$ReleaseBaseUrl/$Arm64Name"
        sha256       = $a64Sha
        size_bytes   = [int64]$a64Info.Length
        version_code = $Arm64Code
    }
}
if (Test-Path $X64Path) {
    $x64Info = Get-Item $X64Path
    $x64Sha = (Get-FileHash -Algorithm SHA256 -Path $X64Path).Hash.ToLowerInvariant()
    $AndroidEntries['x86_64'] = [ordered]@{
        filename     = $X64Name
        url          = "$ReleaseBaseUrl/$X64Name"
        sha256       = $x64Sha
        size_bytes   = [int64]$x64Info.Length
        version_code = $X64Code
    }
}
if ($AndroidEntries.Count -gt 0) {
    $Manifest['android'] = $AndroidEntries
}

$ManifestPath = Join-Path $DistDir 'release-manifest.json'
$ManifestJson = $Manifest | ConvertTo-Json -Depth 6
[System.IO.File]::WriteAllText($ManifestPath, $ManifestJson + "`n", $Utf8NoBom)
Write-Host "Manifest rilis ditulis ke $ManifestPath" -ForegroundColor Green

if ($Mode -eq 'dev' -and $AndroidEntries.Count -gt 0) {
    $DevAbis = [ordered]@{}
    if (Test-Path $Arm64Path) {
        $DevAbis['arm64-v8a'] = [ordered]@{
            filename     = $Arm64Name
            version_code = $Arm64Code
        }
    }
    if (Test-Path $X64Path) {
        $DevAbis['x86_64'] = [ordered]@{
            filename     = $X64Name
            version_code = $X64Code
        }
    }
    $DevUpdate = [ordered]@{
        version_name = $AppVersion
        version_code = $Arm64Code
        abis         = $DevAbis
    }
    $DevUpdatePath = Join-Path $DistDir 'android-update.json'
    [System.IO.File]::WriteAllText($DevUpdatePath, ($DevUpdate | ConvertTo-Json -Depth 5) + "`n", $Utf8NoBom)
    Write-Host "Manifest dev PC Hub ditulis ke $DevUpdatePath" -ForegroundColor Green
}

Write-Host "Selesai! Artefak tersedia di $DistDir" -ForegroundColor Green
