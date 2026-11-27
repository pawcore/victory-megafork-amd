# Tuned Windows 11 launcher for:
#   CPU: AMD Ryzen 7 5800X3D (8C/16T, single-CCD Zen 3, 96 MB 3D V-Cache)
#   GPU: AMD Radeon RX 7800 XT (Navi 32 gfx1101, RDNA 3, 60 CUs, 16 GB VRAM)
#   RAM: 32 GB   |   Display: 2560x1440
#
# Profiles:
#   Ported1080    (default) Series X at 1920x1080 + renderer ports 1/2/5/6/7 + 5800X3D/7800XT tuning
#   Ported1440              Series X at 2560x1440 (0.80 render scale) + renderer ports 1/2/5/6/7
#   PortedSeriesS           Series S + renderer ports 1/2/5/6/7 (lowest RAM/VRAM, highest FPS)
#   Performance             Series S + 5800X3D/7800XT tuning without renderer ports
#   Stable                  Series S + Safe mode + Radeon safeguards (troubleshooting baseline)
#
# Examples:
#   .\scripts\play-7800xt.ps1 -Exe 'D:\Games\Example\game.exe'
#   .\scripts\play-7800xt.ps1 -Exe 'D:\Games\Example\game.exe' -Profile Ported1440 -RenderScale 0.85
#   .\scripts\play-7800xt.ps1 -Exe 'D:\Games\Example\game.exe' -Profile PortedSeriesS -LowRam
#   .\scripts\play-7800xt.ps1 -Exe 'D:\Games\Example\game.exe' -Build diag -Panel
param(
    [Parameter(Mandatory)][string]$Exe,
    [ValidateSet('Ported1080', 'Ported1440', 'PortedSeriesS', 'Performance', 'Stable')][string]$Profile = 'Ported1080',
    [ValidateSet('release', 'diag')][string]$Build = 'release',
    [double]$RenderScale = 0,
    [switch]$LowRam,
    [switch]$SmallCardBuffers,
    [switch]$Unlock60,
    [switch]$RayTracing,
    [switch]$Panel,
    [switch]$Aggressive,
    [hashtable]$More = @{}
)

$ErrorActionPreference = 'Stop'

# Verify build exists with a helpful hint pointing at build-5800x3d.ps1.
$victory = Join-Path $PSScriptRoot "..\target\$Build\victory.exe"
if (-not (Test-Path -LiteralPath $victory -PathType Leaf)) {
    Write-Host "No $victory found."
    Write-Host "Build it tuned for your 5800X3D first with:"
    Write-Host "  .\scripts\build-5800x3d.ps1 -Build $Build"
    exit 1
}

# Base tuning for Ryzen 7 5800X3D (8C/16T) + RX 7800 XT (16 GB RDNA 3):
# - Keeps Victory AMD Megafork's Radeon texture/indirect safeguards (unless -Aggressive)
# - Dedicates 1 physical Zen 3 core to victory-submit (VICTORY_LANE_CORE=1, fixed in cores.rs)
# - Right-sizes worker pools for 8C/16T so title + submit + workers don't thrash 16 threads
# - Lowers 16 GB card-buffer threshold from 4 MiB to 1 MiB (cuts CPU compare work heavily)
# - Records used pipelines (VICTORY_PIPELINE_BOOK=1) for `build-5800x3d.ps1 -Warm`
$tuned = @{
    # Radeon safeguards (from play-amd.ps1)
    VICTORY_INDIRECT_WINDOW     = '0'
    VICTORY_TEXTURE_NO_WAIT     = '0'

    # Ryzen 7 5800X3D (8C/16T single-CCD) thread & core layout
    VICTORY_LANE_CORE           = '1'
    VICTORY_THIN_THREADS        = '6'
    VICTORY_UNDER_THREADS       = '4'
    VICTORY_VIEW_THREADS        = '4'
    VICTORY_LAND_THREADS        = '4'
    VICTORY_PIPELINE_WORKERS    = '6'

    # RX 7800 XT (16 GB VRAM) buffer & pipeline cache settings
    VICTORY_CARD_BUFFERS_MIN_MB = '1'
    VICTORY_PIPELINE_BOOK       = '1'
}

$options = @{
    Exe     = (Resolve-Path -LiteralPath $Exe).Path
    Build   = $Build
    Console = 'series-x'
    More    = $tuned
}

$usePorts = $false
switch ($Profile) {
    'Ported1080' {
        $options.Console = 'series-x'
        $tuned.VICTORY_OUTPUT = '1920x1080'
        $usePorts = $true
    }
    'Ported1440' {
        $options.Console = 'series-x'
        $tuned.VICTORY_OUTPUT = '2560x1440'
        $tuned.VICTORY_RENDER_SCALE = '0.80'
        $usePorts = $true
    }
    'PortedSeriesS' {
        $options.Console = 'series-s'
        $usePorts = $true
    }
    'Performance' {
        $options.Console = 'series-s'
    }
    'Stable' {
        $options.Console = 'series-s'
        $options.Safe = $true
    }
}

if ($usePorts) {
    # Renderer ports 1, 2, 5, 6 and 7 (see README.belobug.md)
    $tuned.VICTORY_PORT_CONSTANTS   = '1'
    $tuned.VICTORY_PORT_DESCRIPTORS = '1'
    $tuned.VICTORY_PORT_CBV         = '1'
    $tuned.VICTORY_PORT_GUARD       = '1'
    $tuned.VICTORY_PORT_JOURNAL     = '1'
}

if ($RenderScale -gt 0) {
    if ($RenderScale -lt 0.5 -or $RenderScale -gt 1.0) {
        throw "RenderScale must be between 0.5 and 1.0 (got $RenderScale)."
    }
    $tuned.VICTORY_RENDER_SCALE = $RenderScale.ToString([System.Globalization.CultureInfo]::InvariantCulture)
}

if ($LowRam) {
    # Trims unused padding in 4 MiB shadow windows for 32 GB RAM headroom.
    $tuned.VICTORY_WINDOW_KB    = '1024'
    $tuned.VICTORY_WINDOW_TAILS = '1'
    if ($Build -eq 'diag') {
        $tuned.VICTORY_D3D12_DRED = 'faults'
    }
}

if ($SmallCardBuffers) {
    # Moves <1 MiB shader buffers off PCIe into the RX 7800 XT's 16 GB VRAM.
    $tuned.VICTORY_CARD_BUFFERS_MIN_KB = '64'
}

if ($Unlock60) {
    $tuned.VICTORY_FRAME_INTERVAL_MS = '16.667'
}

if ($RayTracing) {
    $options.RayTracing = $true
}

if ($Panel) {
    $tuned.VICTORY_PANEL = '1'
}

if ($Aggressive) {
    $tuned.VICTORY_INDIRECT_WINDOW = '1'
    $tuned.VICTORY_TEXTURE_NO_WAIT = '1'
}

foreach ($k in $More.Keys) {
    $tuned[$k] = $More[$k]
}

Write-Host "Victory 5800X3D + RX 7800 XT: $Profile ($($options.Console), build=$Build, ports=$usePorts)"
& (Join-Path $PSScriptRoot 'play.ps1') @options
exit $LASTEXITCODE
