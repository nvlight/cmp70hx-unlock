param([string]$Tag = 'test', [int]$Count = 3)
$ErrorActionPreference = 'Continue'
$dir = 'C:\Temp\70hx-vbios'
$benchRoot = 'C:\Users\Administrator\Documents\CD Projekt Red\Cyberpunk 2077\benchmarkResults'
$gameExe = 'C:\Games\Cyberpunk2077\bin\x64\Cyberpunk2077.exe'
$gameDir = 'C:\Games\Cyberpunk2077\bin\x64'

function Close-CrashWindows([string]$Phase) {
    # Cyberpunk 2077's REDEngineErrorReporter / CrashReporter window can stay
    # open after a completed benchmark when the game fails on exit. The owner
    # asked the agent to notice and close these windows automatically.
    Start-Sleep -Milliseconds 1500
    $pattern = 'REDEngineErrorReporter|ErrorReportManager|CrashReporter|WerFault'
    $procs = @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
        $_.ProcessName -match "^($pattern)$" -or
        ($_.MainWindowTitle -and $_.MainWindowTitle -match 'REDEngineErrorReporter|Crash Reporter|Cyberpunk 2077|Error Report|Ошибка')
    })
    if ($procs.Count -eq 0) {
        Write-Output ("CRASHWIN {0}: none" -f $Phase)
        return
    }
    foreach ($p in $procs) {
        Write-Output ("CRASHWIN {0}: pid={1} name={2} title='{3}'" -f $Phase, $p.Id, $p.ProcessName, $p.MainWindowTitle)
        try {
            if ($p.MainWindowHandle -ne 0) {
                [void]$p.CloseMainWindow()
                Start-Sleep -Milliseconds 700
            }
        } catch { }
        try {
            $still = Get-Process -Id $p.Id -ErrorAction SilentlyContinue
            if ($still) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
        } catch { }
    }
    Start-Sleep -Milliseconds 700
    $left = @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
        $_.ProcessName -match "^($pattern)$" -or
        ($_.MainWindowTitle -and $_.MainWindowTitle -match 'REDEngineErrorReporter|Crash Reporter|Cyberpunk 2077|Error Report|Ошибка')
    })
    Write-Output ("CRASHWIN {0}: cleared={1} remaining={2}" -f $Phase, $procs.Count, $left.Count)
}

$before = @{}
if (Test-Path $benchRoot) {
    Get-ChildItem $benchRoot -Directory | ForEach-Object { $before[$_.Name] = $true }
}

Close-CrashWindows 'pre'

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
        Write-Output ("=== RUN {0}/{1} start {2} ===" -f $i, $Count, $start.ToString('s'))
        $p = Start-Process -FilePath $gameExe -ArgumentList '-benchmark' -WorkingDirectory $gameDir -PassThru -Wait
        Write-Output ("=== RUN {0} exit {1} elapsed {2:N1}s ===" -f $i, $p.ExitCode, ((Get-Date) - $start).TotalSeconds)
        $newDirs = @(Get-ChildItem $benchRoot -Directory | Where-Object { -not $runBefore.ContainsKey($_.Name) } | Sort-Object Name)
        foreach ($d in $newDirs) { Write-Output ("NEWDIR_RUN {0} {1}" -f $i, $d.Name) }
        Close-CrashWindows ("after-run-{0}" -f $i)
        Start-Sleep -Seconds 2
    }
} finally {
    Stop-Job $job -ErrorAction SilentlyContinue
    Receive-Job $job -ErrorAction SilentlyContinue | Out-Null
    Remove-Job $job -Force -ErrorAction SilentlyContinue
    Close-CrashWindows 'final'
}
$after = Get-ChildItem $benchRoot -Directory | Where-Object { -not $before.ContainsKey($_.Name) } | Sort-Object Name
foreach ($d in $after) { Write-Output ("NEWDIR " + $d.Name) }
