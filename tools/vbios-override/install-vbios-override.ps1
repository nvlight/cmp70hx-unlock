# SPDX-License-Identifier: GPL-2.0-only
<#
    install-vbios-override.ps1 - separate launcher for the registry VBIOS
    override (factory_gpc_offset_mhz) on the CMP 70HX.

    This is deliberately NOT part of the ESP unlock EFI: the EFI runs
    pre-OS and cannot write the Windows registry. The patched NVIDIA
    driver reads the "vbios" REG_BINARY value from the GPU driver key at
    GPU init, so this script only stores the payload in the registry
    (via vbios-loader.exe from this kit) and the change applies on the
    next Windows restart. Nothing is ever flashed to the card SPI.

    The whole kit lives in this directory (project working tree):
        install-vbios-override.ps1  this launcher (tracked in git)
        apply-vbios-override.cmd    double-click wrapper (tracked in git)
        vbios-loader.exe            Panchovix loader v0.5.1 (local only,
                                    git-ignored as *.exe)
        payload-stock.bin           stock relocated payload (local only,
                                    git-ignored as *.bin)
        payload-fgpc300.bin         factory_gpc_offset_mhz=300 (local only)
        payload-fgpc350.bin         factory_gpc_offset_mhz=350 (local only)
    Payload binaries must NEVER be committed (see AGENTS.md); they are
    verified by size+SHA-256 below before anything is written.

    Run from a local Windows copy of the project (not over UNC/WSL path):
        powershell -ExecutionPolicy Bypass -File tools\vbios-override\install-vbios-override.ps1 -DryRun
        powershell -ExecutionPolicy Bypass -File tools\vbios-override\install-vbios-override.ps1 -Offset 350
        powershell -ExecutionPolicy Bypass -File tools\vbios-override\install-vbios-override.ps1 -Offset 300
        powershell -ExecutionPolicy Bypass -File tools\vbios-override\install-vbios-override.ps1 -Unload

    -Offset 400 is intentionally not offered: it crashed Cyberpunk
    2077 3/3 on 2026-12-31 (docs/PLAN-VBIOS-OVERRIDE-2026-12-31.md).
    350 is the proven maximum (1890 MHz), 300 the conservative step
    (1845 MHz). Stock is 0 (1545 MHz, use -Unload).

    Exit codes: 0 ok, 1 refused before writing, 2 written but the
    post-write status check failed.
#>
[CmdletBinding()]
param(
    [ValidateSet(300, 350)]
    [int]$Offset = 350,
    [switch]$Unload,
    [switch]$DryRun,
    [int]$GpuIndex = 0
)

$ErrorActionPreference = 'Stop'

$kitDir = $PSScriptRoot
$loader = Join-Path $kitDir 'vbios-loader.exe'

$payloads = @{
    300 = @{ file = 'payload-fgpc300.bin'; sha = 'A75B78C75FE539516433AD46D449E2F2CB82C3685E4D9DB06FDF5B84D1A96450'; clocks = '1845 MHz' }
    350 = @{ file = 'payload-fgpc350.bin'; sha = '7FD6AF705F335A7F82FA5B57B8198B37B3AFAC371D4B03E38D562DC6C03C9BE9'; clocks = '1890 MHz' }
}
$payloadSize = 473088

function Say  ($m) { Write-Host $m -ForegroundColor Cyan }
function Good ($m) { Write-Host "  OK   $m" -ForegroundColor Green }
function Warn ($m) { Write-Host "  WARN $m" -ForegroundColor Yellow }

function Die ($m, $code = 1) {
    Write-Host ""
    Write-Host "FAIL: $m" -ForegroundColor Red
    exit $code
}

function Invoke-Loader {
    param([string[]]$LoaderArgs)
    $out = & $loader @LoaderArgs 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) {
        Die ("vbios-loader {0} failed (exit {1}):`n{2}" -f ($LoaderArgs -join ' '), $LASTEXITCODE, $out.Trim())
    }
    return $out
}

if ($Unload -and $DryRun) { Say "mode: unload (dry-run)" }
elseif ($Unload)          { Say "mode: unload" }
elseif ($DryRun)          { Say "mode: load offset +$Offset (dry-run)" }
else                      { Say "mode: load offset +$Offset" }
Say "    kit: $kitDir"

$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($id)
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    if ($DryRun) { Warn "not running as administrator (dry-run only)" }
    else { Die "run as administrator." }
}

if (-not (Test-Path -LiteralPath $loader)) {
    Die "vbios-loader.exe missing in kit ($loader). The kit is incomplete: copy the whole tools\vbios-override\ directory from the project working tree (binaries are local-only, git-ignored), or regenerate it per docs\PLAN-VBIOS-OVERRIDE-2026-12-31.md section 2."
}
Good "loader present: $loader"

$status = Invoke-Loader @('status')
Write-Host $status
if ($status -notmatch '10de:248a') {
    Die "no CMP 70HX (10de:248a) reported by vbios-loader status - refusing."
}
Good "CMP 70HX (10de:248a) confirmed by loader status"
$driverKey = $null
if ($status -match 'driver key:\s*(\{[0-9a-fA-F\-]+\}\\\d+)') { $driverKey = $Matches[1] }
if (-not $driverKey) { Die "could not parse driver key from vbios-loader status output." }
$regPath = "HKLM\SYSTEM\CurrentControlSet\Control\Class\$driverKey"
Good "driver key: $driverKey"

$payload = $null
$expectedSha = $null
if (-not $Unload) {
    $info = $payloads[$Offset]
    $payload = Join-Path $kitDir $info.file
    $expectedSha = $info.sha
    if (-not (Test-Path -LiteralPath $payload)) {
        Die "payload missing in kit ($payload). Copy the whole tools\vbios-override\ directory from the project working tree."
    }
    $size = (Get-Item -LiteralPath $payload).Length
    if ($size -ne $payloadSize) {
        Die "payload $payload has size $size, expected $payloadSize - refusing."
    }
    $actualSha = (Get-FileHash -LiteralPath $payload -Algorithm SHA256).Hash
    if ($actualSha -ne $expectedSha) {
        Die "payload $payload sha256 $actualSha != expected $expectedSha - refusing to load an unverified VBIOS."
    }
    Good "payload verified: $($info.file) ($payloadSize bytes, sha256 $expectedSha)"
}

if ($DryRun) {
    if ($Unload) {
        $out = Invoke-Loader @('unload', '--gpu', [string]$GpuIndex, '--dry-run')
        Write-Host $out
        Good "dry-run only: nothing was unloaded."
    } else {
        $out = Invoke-Loader @('load', $payload, '--gpu', [string]$GpuIndex, '--dry-run')
        Write-Host $out
        Good "dry-run only: nothing was written to the registry."
    }
    exit 0
}

# Backup the driver key before any registry write (local-only, git-ignored).
$bakDir = Join-Path $kitDir 'backups'
if (-not (Test-Path -LiteralPath $bakDir)) {
    New-Item -ItemType Directory -Path $bakDir -Force | Out-Null
}
$ts = Get-Date -Format 'yyyyMMdd-HHmmss'
$bakFile = Join-Path $bakDir ("reg-{0}-before-vbios-override-{1}.reg" -f ($driverKey -replace '.*\\', ''), $ts)
& reg.exe export $regPath $bakFile /y | Out-Null
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $bakFile)) {
    Die "registry backup failed (reg export $regPath) - refusing to write the override."
}
Good "driver key backed up to $bakFile"

if ($Unload) {
    $out = Invoke-Loader @('unload', '--gpu', [string]$GpuIndex)
    Write-Host $out
    $after = Invoke-Loader @('status')
    Write-Host $after
    if ($after -match 'override:\s*none') {
        Good "override removed from registry (applies after restart; stock VBIOS sha256 642ce084...)."
    } else {
        Die "unload done but status does not show 'override: none' - inspect manually." 2
    }
    Write-Host ""
    Write-Host "UNLOAD STORED. Restart Windows (Restart, not Shut down), then check:" -ForegroundColor Green
    Write-Host "  tools\vbios-override\vbios-loader.exe verify --gpu $GpuIndex" -ForegroundColor Green
    Write-Host "  (expect: no override, stock clocks 1545 MHz)"
    exit 0
}

$out = Invoke-Loader @('load', $payload, '--gpu', [string]$GpuIndex)
Write-Host $out

$after = Invoke-Loader @('status')
Write-Host $after
if ($after -match [regex]::Escape($expectedSha.ToLower())) {
    Good "stored override verified in status (sha256 ${expectedSha})"
} else {
    Die "load reported ok but status does not show the expected payload sha256 - inspect manually." 2
}

Write-Host ""
Write-Host "OVERRIDE STORED. It applies after the next Windows restart." -ForegroundColor Green
Write-Host "  expected after restart: Max Clocks $($payloads[$Offset].clocks) (stock 1545 MHz)" -ForegroundColor Green
Write-Host "  after restart the agent checks: vbios-loader verify --gpu $GpuIndex" -ForegroundColor Green
Write-Host "  (expect: override-active) + nvidia-smi clocks + ESP verify-log.ps1"
exit 0
