param([string]$Tag = 'wait-test', [int]$Count = 1, [int]$AbsoluteMaxSec = 3600, [int]$NoProgressSec = 240)
# Waits for the GAME process to exit, however long the benchmark takes.
# Crash-reporter windows are killed but do NOT end the wait (only the game
# process exiting does). Abort only on no-progress (GPU idle + no file
# growth + no CPU advance) or the absolute cap. Slow-but-running is waited out.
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
    $script:lastCrashKilled = 0
    $procs = @(Get-CrashProcs)
    if ($procs.Count -eq 0) { return }
    foreach ($p in $procs) {
        Write-Output ("CRASHWIN {0}: pid={1} name={2} title='{3}' -> kill (game continues)" -f $Phase, $p.Id, $p.ProcessName, $p.MainWindowTitle)
        try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch { }
    }
    Start-Sleep -Milliseconds 200
    $left = @(Get-CrashProcs)
    Write-Output ("CRASHWIN {0}: killed={1} remaining={2}" -f $Phase, $procs.Count, $left.Count)
    $script:lastCrashKilled = $procs.Count
}
$script:lastCrashKilled = 0

function Get-GpuUtilSm {
    try {
        $line = & 'C:\Windows\System32\nvidia-smi.exe' --query-gpu=utilization.gpu,clocks.sm --format=csv,noheader,nounits 2>$null
        if ($line) { $parts = $line -split ','; return @{ util = [int]($parts[0].Trim()); sm = [int]($parts[1].Trim()) } }
    } catch { }
    return @{ util = -1; sm = -1 }
}

function Get-NewFramesBytes($runBefore) {
    $total = 0
    $newDirs = @(Get-ChildItem $benchRoot -Directory -ErrorAction SilentlyContinue | Where-Object { -not $runBefore.ContainsKey($_.Name) })
    foreach ($d in $newDirs) {
        $fc = Join-Path $d.FullName 'frames.csv'
        if (Test-Path $fc) { $total += (Get-Item $fc).Length }
        $sj = Join-Path $d.FullName 'summary.json'
        if (Test-Path $sj) { $total += (Get-Item $sj).Length + 1000000 }
    }
    return $total
}

$before = @{}
if (Test-Path $benchRoot) { Get-ChildItem $benchRoot -Directory | ForEach-Object { $before[$_.Name] = $true } }
Clear-Crash 'pre'

$tel = Join-Path $dir "$Tag-telemetry.csv"
"time,sm_mhz,mem_mhz,power_w,temp_c,util_pct,throttle" | Set-Content -Encoding UTF8 $tel
$job = Start-Job -ArgumentList $tel -ScriptBlock {
    param($path)
    while ($true) {
        $line = & 'C:\Windows\System32\nvidia-smi.exe' --query-gpu=clocks.current.sm,clocks.current.memory,power.draw,temperature.gpu,utilization.gpu,clocks_throttle_reasons.active --format=csv,noheader,nounits 2>$null
        if ($line) { Add-Content -LiteralPath $path -Value ("{0},{1}" -f (Get-Date -Format 'HH:mm:ss.fff'), $line) -Encoding UTF8 }
        Start-Sleep -Milliseconds 500
    }
}
try {
    for ($i = 1; $i -le $Count; $i++) {
        $runBefore = @{}
        if (Test-Path $benchRoot) { Get-ChildItem $benchRoot -Directory | ForEach-Object { $runBefore[$_.Name] = $true } }
        $start = Get-Date
        $p = Start-Process -FilePath $gameExe -ArgumentList '-benchmark' -WorkingDirectory $gameDir -PassThru
        Write-Output ("=== RUN {0}/{1} pid={2} start {3} (waiting for process exit, no fixed timeout) ===" -f $i, $Count, $p.Id, $start.ToString('s'))
        $crashSeen = $false
        $lastProgress = Get-Date
        $lastHeartbeat = Get-Date
        $lastUtilCheck = Get-Date
        $lastFramesBytes = 0
        $lastCpuSec = 0.0
        $utilNow = -1; $smNow = -1
        $aborted = $false
        while ($true) {
            Clear-Crash ("run-{0}" -f $i)
            if ($script:lastCrashKilled -gt 0) { $crashSeen = $true }
            $p.Refresh()
            if ($p.HasExited) { break }
            $now = Get-Date
            $elapsed = ($now - $start).TotalSeconds
            # progress signals, checked about every 5 s
            if (($now - $lastUtilCheck).TotalSeconds -ge 5) {
                $lastUtilCheck = $now
                $g = Get-GpuUtilSm
                $utilNow = $g.util; $smNow = $g.sm
                $fb = Get-NewFramesBytes $runBefore
                $cpuNow = 0.0
                try { $cpuNow = $p.TotalProcessorTime.TotalSeconds } catch { }
                if ($utilNow -gt 5 -or $fb -gt $lastFramesBytes -or $cpuNow -gt ($lastCpuSec + 2.0)) {
                    $lastProgress = $now
                }
                $lastFramesBytes = $fb
                $lastCpuSec = $cpuNow
            }
            if (($now - $lastHeartbeat).TotalSeconds -ge 15) {
                $lastHeartbeat = $now
                Write-Output ("WAIT run {0}: elapsed={1:N0}s alive=true util={2}% sm={3}MHz framesBytes={4} crashSeen={5} noProgressFor={6:N0}s" -f $i, $elapsed, $utilNow, $smNow, $lastFramesBytes, $crashSeen, (($now - $lastProgress).TotalSeconds))
            }
            if ($elapsed -gt $AbsoluteMaxSec) {
                Write-Output ("RUN {0} ABORT:absolute-cap after {1}s - killing game" -f $i, $AbsoluteMaxSec)
                $aborted = $true
                try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch { }
                break
            }
            if ($elapsed -gt 60 -and (($now - $lastProgress).TotalSeconds -gt $NoProgressSec)) {
                Write-Output ("RUN {0} ABORT:no-progress for {1}s (util={2}% sm={3}MHz framesBytes={4}) - killing hung game" -f $i, $NoProgressSec, $utilNow, $smNow, $lastFramesBytes)
                $aborted = $true
                try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch { }
                break
            }
            Start-Sleep -Milliseconds 250
        }
        $elapsedTotal = ((Get-Date) - $start).TotalSeconds
        $exitCode = $null
        try { $p.Refresh(); if ($p.HasExited) { $exitCode = $p.ExitCode } } catch { }
        if ($aborted) { $exitCode = 'ABORTED' }
        Write-Output ("=== RUN {0} exit {1} elapsed {2:N1}s crash_seen={3} aborted={4} ===" -f $i, $exitCode, $elapsedTotal, $crashSeen, $aborted)
        $newDirs = @(Get-ChildItem $benchRoot -Directory -ErrorAction SilentlyContinue | Where-Object { -not $runBefore.ContainsKey($_.Name) } | Sort-Object Name)
        foreach ($d in $newDirs) {
            Write-Output ("NEWDIR_RUN {0} {1}" -f $i, $d.Name)
            $sj = Join-Path $d.FullName 'summary.json'
            if (Test-Path $sj) {
                try {
                    $j = Get-Content $sj -Raw | ConvertFrom-Json
                    Write-Output ("RESULT {0}: averageFps={1} minFps={2} frames={3} duration={4}" -f $d.Name, $j.Data.averageFps, $j.Data.minFps, $j.Data.frameNumber, $j.Data.time)
                } catch { Write-Output ("RESULT {0}: summary.json present but unparseable: {1}" -f $d.Name, $_.Exception.Message) }
            } else {
                Write-Output ("RESULT {0}: FAIL no summary.json (crash mid-benchmark or aborted)" -f $d.Name)
            }
        }
        if ($newDirs.Count -eq 0) { Write-Output ("RESULT run {0}: FAIL no new benchmark dir" -f $i) }
        for ($g = 0; $g -lt 8; $g++) {
            Start-Sleep -Milliseconds 250
            Clear-Crash ("after-run-{0}" -f $i)
            if ($script:lastCrashKilled -gt 0) { $crashSeen = $true }
        }
        if (-not $crashSeen) { Write-Output ("CRASHWIN after-run-{0}: none" -f $i) }
        Start-Sleep -Milliseconds 500
    }
} finally {
    Stop-Job $job -ErrorAction SilentlyContinue
    Receive-Job $job -ErrorAction SilentlyContinue | Out-Null
    Remove-Job $job -Force -ErrorAction SilentlyContinue
    Clear-Crash 'final'
}
$after = Get-ChildItem $benchRoot -Directory -ErrorAction SilentlyContinue | Where-Object { -not $before.ContainsKey($_.Name) } | Sort-Object Name
foreach ($d in $after) { Write-Output ("NEWDIR " + $d.Name) }
Write-Output "ALL RUNS DONE"
