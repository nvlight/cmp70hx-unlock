# SPDX-License-Identifier: GPL-2.0-only
<#
    install-esp.ps1 - install the CMP 70HX unlock EFI onto the SYSTEM ESP
    so the unlock runs on every boot with no USB stick and no F12 selection.

    This is the ESP counterpart of out\flash-build.ps1 (which writes the
    USB stick). The unlock itself is unchanged and volatile: it runs pre-OS
    on every POST and disappears on reset, exactly as from the stick. What
    changes is only where the EFI lives and where its log goes:

        \EFI\70HX\70HXUNLK.EFI     the unlock binary (this build)
        \EFI\70HX\70HXLOG.DAT      preallocated zeroed log file (4 MiB);
                                    the EFI writes it with its own FAT
                                    writer over BlockIo - it never uses
                                    SimpleFileSystem and never writes raw
                                    sectors into the system disk.
        \EFI\Boot\bootx64.efi      firmware fallback copy of the same EFI
                                    (original backed up to
                                    bootx64.efi.70hx.bak first)
        BCD firmware entry         "CMP 70HX Unlock" -> \EFI\70HX\70HXUNLK.EFI

    \EFI\Microsoft\Boot\bootmgfw.efi is never modified (its hash is taken
    before and after and a change aborts the install).

    Usage:
        powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -DryRun
        powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -BootNextOnly
        powershell -ExecutionPolicy Bypass -File out\install-esp.ps1
        powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -Remove

    Modes:
        (default)      deploy files, create the entry, put it FIRST in
                       BootOrder. A hang in the EFI then blocks boot until
                       recovery media is used - test with -BootNextOnly
                       first on a new board.
        -BootNextOnly  deploy files and arm the entry for ONE boot only
                       (BCD bootsequence). If that boot fails, the next
                       one is the stock Windows entry again. Promote later
                       with a plain run (no -BootNextOnly).
        -Promote       same as the default; explicit for scripts.
        -Remove        delete the entry, \EFI\70HX and the log, restore
                       the fallback bootx64.efi from its .70hx.bak.
        -DryRun        print every planned change; write nothing.
        -AllowNewBuild accept an EFI whose md5 is not the verified
                       reference (same policy as flash-build.ps1).

    Firmware prerequisites are unchanged: Secure Boot OFF (the EFI is
    unsigned), CSM OFF, Fast Boot OFF, Above 4G Decoding ON.

    Recovery if the machine does not boot after install: boot any
    Windows installation media -> troubleshoot -> command prompt:
        bcdedit /delete {<guid of CMP 70HX Unlock>}
        del \EFI\70HX /s
    and restore \EFI\Boot\bootx64.efi.70hx.bak over bootx64.efi.
    The script exports a BCD backup and a manifest into out\ before
    touching anything.

    Exit codes: 0 ok, 1 refused before writing, 2 written but a
    verification step failed afterwards.
#>
[CmdletBinding()]
param(
    [switch]$BootNextOnly,
    [switch]$Promote,
    [switch]$Remove,
    [switch]$DryRun,
    [switch]$AllowNewBuild,
    [switch]$SkipCardCheck,
    [string]$EspLetter = '',
    [int]$LogSizeMB = 4,
    [string]$EfiPath = ''
)

$ErrorActionPreference = 'Stop'

$root      = Split-Path -Parent $PSScriptRoot
$outDir    = $PSScriptRoot
$EntryLabel = 'CMP 70HX Unlock'
$EspDirRel  = 'EFI\70HX'
$EfiName    = '70HXUNLK.EFI'
$LogName    = '70HXLOG.DAT'

# Same reference policy as out\flash-build.ps1: the md5 below is the last
# build proven on hardware (from USB). An ESP deployment of a NEW build is
# an explicit experiment until its log passes on metal.
$REF_MD5  = '3C076AF7CF7C2BDA65FDA01F7678982C'
$REF_SIZE = 680960

$script:written  = $false
$script:mounted  = $null

function Say  ($m) { Write-Host $m -ForegroundColor Cyan }
function Good ($m) { Write-Host "  OK   $m" -ForegroundColor Green }
function Warn ($m) { Write-Host "  WARN $m" -ForegroundColor Yellow }
function Plan ($m) { Write-Host "  [dry-run] $m" -ForegroundColor DarkYellow }

function Die ($m, $code = 1) {
    Write-Host ""
    Write-Host "FAIL: $m" -ForegroundColor Red
    if ($script:written) {
        Write-Host "NOTE: some files were already written to the ESP. Roll back with" -ForegroundColor Red
        Write-Host "      out\install-esp.ps1 -Remove" -ForegroundColor Red
        exit 2
    }
    Write-Host "      Nothing was written to the ESP." -ForegroundColor DarkGray
    exit $code
}

function Get-MD5 ($path) { (Get-FileHash -LiteralPath $path -Algorithm MD5).Hash }

function Test-Blob ($path) {
    $bytes = [IO.File]::ReadAllBytes($path)
    if ($bytes.Length -lt 2 -or $bytes[0] -ne 0x4D -or $bytes[1] -ne 0x5A) {
        Die "$path is not a PE image (no MZ magic)."
    }
    $text = [Text.Encoding]::ASCII.GetString($bytes) + "`n" +
            [Text.Encoding]::Unicode.GetString($bytes)
    $required = @(
        @{ name = 'profile70'; text = 'CMP 70HX (GA104)' },
        @{ name = 'gfx';       text = 'GFX_SPEED_SELECT' },
        @{ name = 'rmask';     text = 'G2RMS' },
        @{ name = 'canary';    text = 'G2RCC' },
        @{ name = 'loghdr';    text = 'CMPUNLOG v1' },
        @{ name = 'esplog';    text = 'ESPLOG' },
        @{ name = 'logname';   text = '70HXLOG.DAT' }
    )
    foreach ($r in $required) {
        if (-not $text.Contains($r.text)) {
            Die ("$path is missing marker {0} ('{1}'). This is not the ESP-capable" -f $r.name, $r.text) +
                " build - rebuild src\unlock_v3r.efi from current sources."
        }
    }
    if ($text.Contains('CMP 90HX (GA102)')) {
        Die "$path carries the CMP 90HX (GA102) profile - wrong card, refusing."
    }
    Good "markers present (70HX profile, GFX, canary, ESPLOG)"
}

function Invoke-Bcd {
    param([string[]]$BcdArgs)
    $out = & bcdedit @BcdArgs 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) {
        Die ("bcdedit {0} failed (exit {1}):`n{2}" -f ($BcdArgs -join ' '), $LASTEXITCODE, $out.Trim())
    }
    return $out
}

function Get-BcdBlocks {
    param([string[]]$BcdArgs)
    $lines = (& bcdedit @BcdArgs 2>&1 | Out-String) -split "`r?`n"
    $blocks = @()
    $cur = @{}
    foreach ($line in $lines) {
        if ($line -match '^\s*$') {
            if ($cur.ContainsKey('identifier')) { $blocks += $cur }
            $cur = @{}
        } elseif ($line -match '^\s*([^ ].*?)\s{2,}(.+?)\s*$') {
            $cur[$Matches[1].Trim().ToLower()] = $Matches[2].Trim()
        }
    }
    if ($cur.ContainsKey('identifier')) { $blocks += $cur }
    return $blocks
}

function Find-UnlockEntry {
    foreach ($b in (Get-BcdBlocks @('/enum', 'firmware'))) {
        if ($b['description'] -eq $EntryLabel) { return $b }
    }
    return $null
}

function Get-FwDisplayOrder {
    # bcdedit has no '/setbootentryorder' command; the firmware boot
    # manager keeps the order in {fwbootmgr} displayorder.  The first
    # entry is on the displayorder line, the rest are indented lines.
    # Entry names include '{bootmgr}' as well as {guid} values.
    $lines = (& bcdedit /enum '{fwbootmgr}' 2>&1 | Out-String) -split "`r?`n"
    $ids = @()
    $inOrder = $false
    foreach ($line in $lines) {
        if ($line -match '^\s*displayorder\s+(.*)$') {
            $inOrder = $true
            $rest = $Matches[1].Trim()
            if ($rest -match '^(\{[^}\s]+\})') { $ids += $Matches[1] }
            continue
        }
        if ($inOrder -and ($line -match '^\s+(\{[^}\s]+\})\s*$')) {
            $ids += $Matches[1]
            continue
        }
        if ($inOrder -and $line.Trim() -ne '') { $inOrder = $false }
    }
    return $ids
}

function Find-EspPartition {
    if ($EspLetter) {
        $letter = $EspLetter.TrimEnd(':')
        $part = Get-Partition -DriveLetter $letter -ErrorAction SilentlyContinue
        if (-not $part) { Die "no partition with drive letter $EspLetter." }
        return $part
    }
    $all = Get-Partition -ErrorAction Stop |
           Where-Object { $_.GPTType -match 'c12a7328' -or $_.Type -eq 'System' }
    if (-not $all) {
        Die "no GPT ESP (System partition) found. This installer only supports GPT/UEFI Windows."
    }
    if (@($all).Count -eq 1) { return @($all)[0] }
    $osLetter = $env:SystemDrive.TrimEnd(':')
    $osPart = Get-Partition -DriveLetter $osLetter -ErrorAction SilentlyContinue
    if ($osPart) {
        $same = @($all | Where-Object { $_.DiskNumber -eq $osPart.DiskNumber })
        if ($same.Count -eq 1) { return $same[0] }
    }
    Die ("{0} ESP candidates found; pass -EspLetter X: to pick one:" -f @($all).Count) +
        (($all | ForEach-Object { "disk $($_.DiskNumber) partition $($_.PartitionNumber)" }) -join ', ')
}

function Mount-Esp ($part) {
    foreach ($p in @($part.AccessPaths)) {
        if ($p -match '^([A-Z]):\\?$') {
            return [pscustomobject]@{ Letter = $Matches[1]; Added = $false }
        }
    }
    for ($i = 90; $i -ge 68; $i--) {
        $c = [char]$i
        if (-not (Get-Partition -DriveLetter $c -ErrorAction SilentlyContinue)) {
            Set-Partition -DiskNumber $part.DiskNumber -PartitionNumber $part.PartitionNumber `
                          -NewDriveLetter $c -ErrorAction Stop
            return [pscustomobject]@{ Letter = [string]$c; Added = $true }
        }
    }
    Die "no free drive letter to mount the ESP."
}

function Unmount-Esp {
    if ($script:mounted -and $script:mounted.Added) {
        & mountvol.exe ($script:mounted.Letter + ':') /D 2>&1 | Out-Null
    }
    $script:mounted = $null
}

function Copy-Verify ($src, $dst, $what) {
    if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Force }
    Copy-Item -LiteralPath $src -Destination $dst -Force
    $script:written = $true
    if ((Get-MD5 $src) -ne (Get-MD5 $dst)) {
        Die "$what copy verification failed: md5 mismatch after writing $dst"
    }
    Good "$what -> $dst (md5 verified)"
}

function Write-ZeroFile ($path, [long]$size) {
    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    $fs = [IO.File]::Create($path)
    try {
        $zeros = New-Object byte[] (1MB)
        $left = $size
        while ($left -gt 0) {
            $chunk = [int][Math]::Min($left, $zeros.Length)
            $fs.Write($zeros, 0, $chunk)
            $left -= $chunk
        }
        $fs.Flush()
    } finally {
        $fs.Dispose()
    }
    $script:written = $true
    $actual = (Get-Item -LiteralPath $path).Length
    if ($actual -ne $size) { Die "log file $path has size $actual, expected $size" }
    Good "preallocated log file $path ($size bytes, zeroed)"
}

# ------------------------------------------------------------------ preflight
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

if ($BootNextOnly -and $Promote) { Die "-BootNextOnly and -Promote are mutually exclusive." }
if ($Remove -and ($BootNextOnly -or $Promote)) { Die "-Remove cannot be combined with -BootNextOnly/-Promote." }
if ($LogSizeMB -lt 1 -or $LogSizeMB -gt 16) { Die "-LogSizeMB must be between 1 and 16 (must match the EFI sink range)." }
$logBytes = [long]$LogSizeMB * 1MB

$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($id)
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    if ($DryRun) { Warn "not running as administrator (dry-run only)" }
    else { Die "run as administrator (right-click PowerShell -> Run as administrator)." }
}

$sbState = $null
try { $sbState = Confirm-SecureBootUEFI -ErrorAction Stop } catch { $sbState = $null }
if ($sbState -eq $true) {
    Die "Secure Boot is ON. The unlock EFI is unsigned and firmware will refuse it. Disable Secure Boot in firmware setup first."
}

if (-not $SkipCardCheck -and -not $Remove) {
    $card = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
            Where-Object { $_.InstanceId -like '*VEN_10DE&DEV_248A*' }
    if ($card) { Good "CMP 70HX found: $($card[0].FriendlyName)" }
    else { Warn "no VEN_10DE&DEV_248A visible - installing anyway; the EFI only acts when the card is present" }
}

if (-not $EfiPath) { $EfiPath = Join-Path $root 'src\unlock_v3r.efi' }

if (-not $Remove) {
    if (-not (Test-Path -LiteralPath $EfiPath)) {
        Die "EFI not found: $EfiPath (build it first: WSL, cd src, BLOBS=<blobs> bash build.sh)"
    }
    $srcMd5 = Get-MD5 $EfiPath
    $srcSize = (Get-Item -LiteralPath $EfiPath).Length
    Say "=== CMP 70HX unlock: install on system ESP ==="
    Say "    EFI: $EfiPath"
    Test-Blob $EfiPath
    if ($srcMd5 -eq $REF_MD5) {
        Good "matches hardware-verified reference $REF_MD5"
    } elseif ($AllowNewBuild) {
        Warn "EFI md5 $srcMd5 ($srcSize bytes) differs from reference $REF_MD5 - acknowledged via -AllowNewBuild"
        Warn "this build becomes the reference only after a PASS log on hardware."
    } else {
        Die ("EFI md5 $srcMd5 ($srcSize bytes) is not the verified reference $REF_MD5 ($REF_SIZE bytes). " +
             "Rebuild the reference, or pass -AllowNewBuild for a deliberate new build.")
    }
} else {
    # MD5 нужен только чтобы опознать наш fallback, если бэкапа не было;
    # сам артефакт для отката не обязателен.
    $srcMd5 = $null
    if (Test-Path -LiteralPath $EfiPath) { $srcMd5 = Get-MD5 $EfiPath }
    Say "=== CMP 70HX unlock: REMOVE from system ESP ==="
}

# ------------------------------------------------------------------ locate ESP
$part = Find-EspPartition
Say "    ESP: disk $($part.DiskNumber) partition $($part.PartitionNumber) ($([long]$part.Size / 1MB) MiB)"

if ($DryRun) {
    Plan "would mount ESP disk $($part.DiskNumber) partition $($part.PartitionNumber) temporarily"
    if (-not $Remove) {
        Plan "would back up BCD with: bcdedit /export $outDir\esp-bcd-backup-<timestamp>.bcd"
        Plan "would write \EFI\70HX\70HXUNLK.EFI, \EFI\70HX\70HXLOG.DAT ($logBytes bytes), fallback \EFI\Boot\bootx64.efi (original -> bootx64.efi.70hx.bak)"
        if ($BootNextOnly) { Plan "would arm the entry for one boot only (bcdedit bootsequence)" }
        else { Plan "would create/refresh entry '$EntryLabel' and put it FIRST in BootOrder (bcdedit /set {fwbootmgr} displayorder)" }
    } else {
        Plan "would delete the '$EntryLabel' entry, remove \EFI\70HX, restore bootx64.efi from .70hx.bak"
    }
    exit 0
}

try {
    $script:mounted = Mount-Esp $part
    $esp = $script:mounted.Letter + ':'
    $espDir  = Join-Path $esp $EspDirRel
    $efiDst  = Join-Path $espDir $EfiName
    $logDst  = Join-Path $espDir $LogName
    $bootDir = Join-Path $esp 'EFI\Boot'
    $bootDst = Join-Path $bootDir 'bootx64.efi'
    $bootBak = "$bootDst.70hx.bak"
    $bmDst   = Join-Path $esp 'EFI\Microsoft\Boot\bootmgfw.efi'
    Good "ESP mounted at $esp"

    if ($Remove) {
        $entry = Find-UnlockEntry
        if ($entry) {
            $guid = $entry['identifier']
            Say "Removing boot entry $guid ('$EntryLabel')..."
            $left = @(@(Get-FwDisplayOrder) | Where-Object { $_ -ne $guid })
            if ($left.Count -eq 0) { $left = @('{bootmgr}') }
            & bcdedit /set '{fwbootmgr}' displayorder @left 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) { Warn "could not reset BootOrder via bcdedit (continuing)" }
            & bcdedit /delete $guid /f 2>&1 | Out-Null
            if ($LASTEXITCODE -eq 0) { Good "boot entry deleted" }
            else { Warn "bcdedit /delete $guid failed - remove it manually (bcdedit /enum firmware)" }
        } else {
            Warn "no '$EntryLabel' entry found (already removed?)"
        }
        if (Test-Path -LiteralPath $espDir) {
            Remove-Item -LiteralPath $espDir -Recurse -Force
            $script:written = $true
            Good "removed $espDir"
        }
        if (Test-Path -LiteralPath $bootBak) {
            $bakMd5 = Get-MD5 $bootBak
            if ((Test-Path -LiteralPath $bootDst)) { Remove-Item -LiteralPath $bootDst -Force }
            Copy-Item -LiteralPath $bootBak -Destination $bootDst -Force
            if ((Get-MD5 $bootDst) -ne $bakMd5) { Die "restoring bootx64.efi from backup failed md5 check" }
            Remove-Item -LiteralPath $bootBak -Force
            $script:written = $true
            Good "restored original \EFI\Boot\bootx64.efi from .70hx.bak"
        } elseif ((Test-Path -LiteralPath $bootDst) -and $srcMd5 -and (Get-MD5 $bootDst) -eq $srcMd5) {
            Remove-Item -LiteralPath $bootDst -Force
            $script:written = $true
            Good "removed our fallback \EFI\Boot\bootx64.efi (no backup existed)"
        } elseif (Test-Path -LiteralPath $bootDst) {
            Warn "left \EFI\Boot\bootx64.efi untouched: it is neither our binary nor backed up by us"
        }
        Write-Host ""
        Write-Host "REMOVED. Reboot to return to stock boot behaviour." -ForegroundColor Green
        return
    }

    # ------------------------------------------------------------ backups first
    $ts = Get-Date -Format 'yyyyMMdd-HHmmss'
    $bcdBackup = Join-Path $outDir "esp-bcd-backup-$ts.bcd"
    Invoke-Bcd @('/export', $bcdBackup) | Out-Null
    Good "BCD backed up to $bcdBackup"

    $fwEnum = Invoke-Bcd @('/enum', 'firmware')
    $manifest = Join-Path $outDir "esp-install-manifest-$ts.txt"
    @(
        "CMP 70HX ESP install manifest $ts",
        "entry label: $EntryLabel",
        "esp: disk $($part.DiskNumber) partition $($part.PartitionNumber)",
        "efi md5: $srcMd5 size $srcSize",
        "mode: $(if ($BootNextOnly) {'BootNextOnly'} else {'Promote (first in BootOrder)'})",
        "",
        "--- bcdedit /enum firmware (before) ---",
        $fwEnum
    ) | Set-Content -LiteralPath $manifest -Encoding ASCII
    Good "manifest written to $manifest"

    $bmBefore = $null
    if (Test-Path -LiteralPath $bmDst) { $bmBefore = Get-MD5 $bmDst }

    # free-space gate: EFI + log + a possible bootx64 backup, plus margin
    $drive = Get-PSDrive -Name $script:mounted.Letter -ErrorAction SilentlyContinue
    $need = $srcSize + $logBytes + 4MB
    if ($drive -and $drive.Free -ge 0 -and $drive.Free -lt $need) {
        Die ("ESP has only {0:N1} MiB free, need at least {1:N1} MiB (EFI + log + margin). Free space or use a smaller -LogSizeMB." -f ($drive.Free/1MB), ($need/1MB))
    }

    # fallback backup must exist before we ever touch \EFI\Boot\bootx64.efi
    if ((Test-Path -LiteralPath $bootDst) -and (Get-MD5 $bootDst) -ne $srcMd5) {
        if (Test-Path -LiteralPath $bootBak) {
            # Reinstall of our own previous build: .bak already holds the
            # original fallback from the first install - keep it, and only
            # overwrite bootDst when it is recognisably a previous 70HX
            # install (markers), never a foreign loader.
            $curBytes = [IO.File]::ReadAllBytes($bootDst)
            $curText = [Text.Encoding]::ASCII.GetString($curBytes) + "`n" +
                       [Text.Encoding]::Unicode.GetString($curBytes)
            if ($curText.Contains('CMP 70HX (GA104)') -and $curText.Contains('70HXLOG.DAT')) {
                Warn "fallback bootx64.efi is a previous 70HX install; keeping existing .70hx.bak, updating in place"
            } else {
                Die "$bootBak already exists - refusing to overwrite the first backup of the original fallback loader."
            }
        } else {
            Copy-Item -LiteralPath $bootDst -Destination $bootBak -Force
            if ((Get-MD5 $bootDst) -ne (Get-MD5 $bootBak)) { Die "backup copy of bootx64.efi failed md5 check" }
            $script:written = $true
            Good "original fallback backed up to bootx64.efi.70hx.bak"
        }
    }

    # ------------------------------------------------------------ deploy files
    if (-not (Test-Path -LiteralPath $espDir)) {
        New-Item -ItemType Directory -Path $espDir -Force | Out-Null
    }
    if (-not (Test-Path -LiteralPath $bootDir)) {
        New-Item -ItemType Directory -Path $bootDir -Force | Out-Null
    }
    Copy-Verify $EfiPath $efiDst 'unlock EFI'
    Write-ZeroFile $logDst $logBytes
    Copy-Verify $EfiPath $bootDst 'fallback bootx64.efi'

    if ($bmBefore -and (Test-Path -LiteralPath $bmDst)) {
        if ((Get-MD5 $bmDst) -ne $bmBefore) { Die "bootmgfw.efi changed during install - aborting (see manifest)" }
        Good "bootmgfw.efi untouched (md5 unchanged)"
    }

    # ------------------------------------------------------------ boot entry
    $entry = Find-UnlockEntry
    if ($entry) {
        $guid = $entry['identifier']
        Good "reusing existing '$EntryLabel' entry $guid"
    } else {
        $copyOut = Invoke-Bcd @('/copy', '{bootmgr}', '/d', $EntryLabel)
        if ($copyOut -match '\{[0-9a-fA-F-]+\}') { $guid = $Matches[0] }
        else { Die "could not parse new entry GUID from bcdedit /copy output:`n$copyOut" }
        Good "created entry $guid"
    }
    Invoke-Bcd @('/set', $guid, 'path', "\EFI\70HX\70HXUNLK.EFI") | Out-Null

    if ($BootNextOnly) {
        Invoke-Bcd @('/set', '{fwbootmgr}', 'bootsequence', $guid) | Out-Null
        Good "BootNext armed: entry runs ONCE on the next boot, then stock order resumes"
    } else {
        # Preserve every existing firmware displayorder entry (for example a
        # second CMP unlock entry), move this unlock entry to the front and
        # keep Windows Boot Manager right after it.
        $order = @(Get-FwDisplayOrder)
        $newOrder = @($guid)
        foreach ($id in $order) {
            if ($id -ne $guid -and ($newOrder -notcontains $id)) { $newOrder += $id }
        }
        if ($newOrder -notcontains '{bootmgr}') { $newOrder += '{bootmgr}' }
        Invoke-Bcd (@('/set', '{fwbootmgr}', 'displayorder') + $newOrder) | Out-Null
        Good "entry is FIRST in BootOrder; existing firmware entries preserved"
    }

    $check = Find-UnlockEntry
    if (-not $check -or $check['identifier'] -ne $guid) {
        Die "entry '$EntryLabel' not found after creation - check bcdedit /enum firmware manually"
    }
    Good "entry verified: $($check['identifier']) path=$($check['path'])"

    Write-Host ""
    Write-Host "================================================================================" -ForegroundColor Green
    Write-Host " INSTALLED ON ESP" -ForegroundColor Green
    Write-Host "================================================================================" -ForegroundColor Green
    Write-Host "  EFI      $efiDst (md5 $srcMd5)"
    Write-Host "  log      $logDst ($logBytes bytes; read with out\pull-log.ps1 -EspFile)"
    Write-Host "  fallback \EFI\Boot\bootx64.efi (original: bootx64.efi.70hx.bak)"
    Write-Host "  BCD      backup $bcdBackup, manifest $manifest"
    if ($BootNextOnly) {
        Write-Host "  next boot: unlock runs once, then normal Windows Boot Manager order."
        Write-Host "  after a PASS log (out\verify-log.ps1 exit 0): run without -BootNextOnly to promote."
    } else {
        Write-Host "  every boot: unlock runs pre-OS, then Windows loads with no POST in between."
    }
    Write-Host "  rollback: out\install-esp.ps1 -Remove"
    Write-Host "  The change is NOT tested until the next boot's log passes verify-log."
} finally {
    Unmount-Esp
}
exit 0
