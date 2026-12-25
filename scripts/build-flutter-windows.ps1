$ErrorActionPreference = "Stop"

$RootDir = Split-Path -Parent $PSScriptRoot
Push-Location $RootDir

try {
    Write-Host "==> Building openscq30-flutter-ffi.dll (release)"
    cargo build --release -p openscq30-flutter-ffi

    $DllPath = Join-Path $RootDir "target\release\openscq30_flutter_ffi.dll"
    if (-not (Test-Path $DllPath)) {
        throw "Expected DLL not found at $DllPath"
    }

    Write-Host "==> Building Flutter Windows release"
    Push-Location (Join-Path $RootDir "flutter_app")
    try {
        flutter pub get
        flutter build windows --release
    } finally {
        Pop-Location
    }

    $ReleaseDir = Join-Path $RootDir "flutter_app\build\windows\x64\runner\Release"
    Copy-Item -Force $DllPath $ReleaseDir

    $OutZip = Join-Path $RootDir "flutter_app\build\windows\openscq30-flutter-windows-x64.zip"
    if (Test-Path $OutZip) {
        Remove-Item -Force $OutZip
    }
    Compress-Archive -Path (Join-Path $ReleaseDir "*") -DestinationPath $OutZip -Force

    Write-Host "==> Built Windows bundle: $ReleaseDir"
    Write-Host "==> Packaged archive:     $OutZip"
    Get-Item $OutZip | Format-Table Name, Length, LastWriteTime
} finally {
    Pop-Location
}
