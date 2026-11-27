# Builds Victory AMD Megafork natively tuned for AMD Ryzen 7 5800X3D (Zen 3 / znver3)
# and optionally pre-translates shaders & warms D3D12 pipelines for AMD RX 7800 XT (RDNA 3).
#
# Examples:
#   .\scripts\build-5800x3d.ps1
#   .\scripts\build-5800x3d.ps1 -Build diag
#   .\scripts\build-5800x3d.ps1 -Shaders 'D:\victory-data\game\...'
#   .\scripts\build-5800x3d.ps1 -Warm
param(
    [ValidateSet('release', 'diag')][string]$Build = 'release',
    [string[]]$Shaders = @(),
    [switch]$Warm,
    [switch]$NoPortCbv,
    [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path

Push-Location -LiteralPath $root
try {
    if (-not $SkipBuild) {
        $prevRustFlags = $env:RUSTFLAGS
        try {
            $znver3 = '-C target-cpu=znver3'
            if ($prevRustFlags) {
                $env:RUSTFLAGS = "$prevRustFlags $znver3"
            } else {
                $env:RUSTFLAGS = $znver3
            }

            if ($Build -eq 'release') {
                Write-Host "Building release binary for Ryzen 7 5800X3D (RUSTFLAGS='$env:RUSTFLAGS', thin-LTO, CGU=1)..."
                & cargo build --locked --release -p victory
            } else {
                Write-Host "Building diagnostics binary for Ryzen 7 5800X3D (RUSTFLAGS='$env:RUSTFLAGS')..."
                & cargo build --locked --profile diag -p victory --features diagnostics
            }
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        } finally {
            if ($null -eq $prevRustFlags) {
                Remove-Item Env:RUSTFLAGS -ErrorAction SilentlyContinue
            } else {
                $env:RUSTFLAGS = $prevRustFlags
            }
        }
    }

    $victory = Join-Path $root "target\$Build\victory.exe"
    if (($Shaders.Count -gt 0 -or $Warm) -and -not (Test-Path -LiteralPath $victory -PathType Leaf)) {
        throw "Binary not found at $victory. Run without -SkipBuild first."
    }

    if ($Shaders.Count -gt 0) {
        # Offline shader translation has no D3D12 device unless --pipelines is passed,
        # so set VICTORY_HOST_RDNA=1 (RX 7800 XT is RDNA 3) and VICTORY_PORT_CBV=1
        # (matching Ported* profiles) so the cached DXIL matches runtime keys.
        $prevRdna = $env:VICTORY_HOST_RDNA
        $prevCbv = $env:VICTORY_PORT_CBV
        try {
            $env:VICTORY_HOST_RDNA = '1'
            if ($NoPortCbv) {
                Remove-Item Env:VICTORY_PORT_CBV -ErrorAction SilentlyContinue
            } else {
                $env:VICTORY_PORT_CBV = '1'
            }
            $cbvLabel = if ($NoPortCbv) { '0' } else { '1' }
            Write-Host "Pre-translating shaders for RDNA 3 (VICTORY_HOST_RDNA=1, VICTORY_PORT_CBV=$cbvLabel)..."
            & $victory shaders @Shaders
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        } finally {
            if ($null -eq $prevRdna) { Remove-Item Env:VICTORY_HOST_RDNA -ErrorAction SilentlyContinue } else { $env:VICTORY_HOST_RDNA = $prevRdna }
            if ($null -eq $prevCbv) { Remove-Item Env:VICTORY_PORT_CBV -ErrorAction SilentlyContinue } else { $env:VICTORY_PORT_CBV = $prevCbv }
        }
    }

    if ($Warm) {
        $prevCbv = $env:VICTORY_PORT_CBV
        try {
            if ($NoPortCbv) {
                Remove-Item Env:VICTORY_PORT_CBV -ErrorAction SilentlyContinue
            } else {
                $env:VICTORY_PORT_CBV = '1'
            }
            $cbvLabel = if ($NoPortCbv) { '0' } else { '1' }
            Write-Host "Warming used D3D12 pipelines on RX 7800 XT (VICTORY_PORT_CBV=$cbvLabel)..."
            & $victory warm --used
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        } finally {
            if ($null -eq $prevCbv) { Remove-Item Env:VICTORY_PORT_CBV -ErrorAction SilentlyContinue } else { $env:VICTORY_PORT_CBV = $prevCbv }
        }
    }
} finally {
    Pop-Location
}
