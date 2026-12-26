param(
    [switch]$ForceRust
)

$ErrorActionPreference = "Stop"

$RootDir = Split-Path -Parent $PSScriptRoot
Push-Location $RootDir

try {
    $DllPath = Join-Path $RootDir "target\debug\openscq30_flutter_ffi.dll"
    $NeedsRustBuild = $ForceRust -or -not (Test-Path $DllPath)

    if (-not $NeedsRustBuild) {
        $DllTime = (Get-Item $DllPath).LastWriteTimeUtc
        $RustDirs = @("flutter_ffi", "lib", "lib-has", "lib-macros", "i18n", "i18n-macros") |
            ForEach-Object { Join-Path $RootDir $_ } |
            Where-Object { Test-Path $_ }
        $NewestRust = Get-ChildItem -Path $RustDirs -Recurse -File -Include *.rs, Cargo.toml |
            Sort-Object LastWriteTimeUtc -Descending |
            Select-Object -First 1
        $LockTime = if (Test-Path (Join-Path $RootDir "Cargo.lock")) {
            (Get-Item (Join-Path $RootDir "Cargo.lock")).LastWriteTimeUtc
        } else {
            [DateTime]::MinValue
        }
        if (($NewestRust -and $NewestRust.LastWriteTimeUtc -gt $DllTime) -or $LockTime -gt $DllTime) {
            $NeedsRustBuild = $true
        }
    }

    if ($NeedsRustBuild) {
        Write-Host "==> Building openscq30-flutter-ffi.dll (debug)"
        # Use system git CLI so SSH host aliases (e.g. insteadOf) resolve via ~/.ssh/config.
        $env:CARGO_NET_GIT_FETCH_WITH_CLI = "true"
        cargo build -p openscq30-flutter-ffi
        if (-not (Test-Path $DllPath)) {
            throw "Expected DLL not found at $DllPath"
        }
    } else {
        Write-Host "==> Rust unchanged, reusing $DllPath"
    }

    Write-Host "==> Starting Flutter Windows dev"
    Push-Location (Join-Path $RootDir "flutter_app")
    try {
        flutter run -d windows
    } finally {
        Pop-Location
    }
} finally {
    Pop-Location
}
