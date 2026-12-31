param([string]$Tag = 'test', [int]$Count = 3, [int]$MaxWaitSec = 180)
$ErrorActionPreference = 'Continue'
$dir = 'C:\Temp\70hx-vbios'
$benchRoot = 'C:\Users\Administrator\Documents\CD Projekt Red\Cyberpunk 2077\benchmarkResults'
$gameExe = 'C:\Games\Cyberpunk2077\bin\x64\Cyberpunk2077.exe'
$gameDir = 'C:\Games\Cyberpunk2077\bin\x64'

function Get-CrashProcs {
    return @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
        $_.ProcessName -match '^(CrashReporter|REDEngineErrorReporter|ErrorReportManager|WerFault)$'
    })
}

function Clear-Crash([string]$Phase) {
    # Never use Start-Process -Wait: it waits for the crash-reporter child
    # process too. The reporter means the benchmark already finished; kill it
    # immediately and keep going.
    $script:lastCrashKilled = 0
    $procs = @(Get-CrashProcs)
    if ($procs.Count -eq 0) { return }
    foreach ($p in $procs) {
        Write-Output ("CRASHWIN {0}: pid={1} name={2} title='{3}' -> kill" -f $Phase, $p.Id, $p.ProcessName, $p.MainWindowTitle)
        try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch { }
    }
    Start-Sleep -Milliseconds 200
    $left = @(Get-CrashProcs)
    Write-Output ("CRASHWIN {0}: killed={1} remaining={2}" -f $Phase, $procs.Count, $left.Count)
    $script:lastCrashKilled = $procs.Count
}
$script:lastCrashKilled = 0

$before = @{}
if (Test-Path $benchRoot) {
    Get-ChildItem $benchRoot -Directory | ForEach-Object { $before[$_.Name] = $true }
}

Clear-Crash 'pre'

$tel = Join-Path $dir "$Tag-telemetry.csv"
"time,sm_mhz,mem_mhz,power_w,temp_c,util_pct,throttle" | Set-Content -Encoding UTF8 $tel
$job = Start-Job -ArgumentList $tel -ScriptBlock {
    param($path)
    while ($true) {
        $line = & 'C:\Windows\System32\nvidia-smi.exe' --query-gpu=clocks.current.sm,clocks.current.memory,power.draw,temperature.gpu,utilization.gpu,clocks_throttle_reasons.active --format=csv,noheader,nounits 2>$null
        if ($line) {
            Add-Content -LiteralPath $path -Value ("{0},{1}" -f (Get-Date -Format 'HH:mm:ss.fff'), $line) -Encoding UTF8
        }
        Start-Sleep -Milliseconds 500
    }
}
try {
    for ($i = 1; $i -le $Count; $i++) {
        $runBefore = @{}
        if (Test-Path $benchRoot) {
            Get-ChildItem $benchRoot -Directory | ForEach-Object { $runBefore[$_.Name] = $true }
        }
        $start = Get-Date
        $p = Start-Process -FilePath $gameExe -ArgumentList '-benchmark' -WorkingDirectory $gameDir -PassThru
        Write-Output ("=== RUN {0}/{1} pid={2} start {3} ===" -f $i, $Count, $p.Id, $start.ToString('s'))
        $deadline = (Get-Date).AddSeconds($MaxWaitSec)
        $crashSeen = $false
        while ($true) {
            Clear-Crash ("run-{0}" -f $i)
            if ($script:lastCrashKilled -gt 0) { $crashSeen = $true }
            $p.Refresh()
            if ($p.HasExited) { break }
            if ((Get-Date) -gt $deadline) {
                Write-Output ("RUN {0} TIMEOUT after {1}s - killing game" -f $i, $MaxWaitSec)
                try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch { }
                Clear-Crash ("run-{0}-timeout" -f $i)
                break
            }
            Start-Sleep -Milliseconds 250
        }
        $exitCode = $null
        try { $exitCode = $p.ExitCode } catch { }
        Write-Output ("=== RUN {0} exit {1} elapsed {2:N1}s crash_seen={3} ===" -f $i, $exitCode, ((Get-Date) - $start).TotalSeconds, $crashSeen)
        $newDirs = @(Get-ChildItem $benchRoot -Directory | Where-Object { -not $runBefore.ContainsKey($_.Name) } | Sort-Object Name)
        foreach ($d in $newDirs) { Write-Output ("NEWDIR_RUN {0} {1}" -f $i, $d.Name) }
        # 2-second grace to catch a crash reporter spawned right after exit
        $afterKilled = 0
        for ($g = 0; $g -lt 8; $g++) {
            Start-Sleep -Milliseconds 250
            Clear-Crash ("after-run-{0}" -f $i)
            $afterKilled += $script:lastCrashKilled
        }
        if ($afterKilled -gt 0) { $crashSeen = $true }
        if (-not $crashSeen) { Write-Output ("CRASHWIN after-run-{0}: none" -f $i) }
        Start-Sleep -Milliseconds 500
    }
} finally {
    Stop-Job $job -ErrorAction SilentlyContinue
    Receive-Job $job -ErrorAction SilentlyContinue | Out-Null
    Remove-Job $job -Force -ErrorAction SilentlyContinue
    Clear-Crash 'final'
}
$after = Get-ChildItem $benchRoot -Directory | Where-Object { -not $before.ContainsKey($_.Name) } | Sort-Object Name
foreach ($d in $after) { Write-Output ("NEWDIR " + $d.Name) }
