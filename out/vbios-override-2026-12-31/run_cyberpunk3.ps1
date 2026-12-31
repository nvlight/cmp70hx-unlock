param([string]$Tag = 'baseline')
$ErrorActionPreference = 'Continue'
$dir = 'C:\Temp\70hx-vbios'
$benchRoot = 'C:\Users\Administrator\Documents\CD Projekt Red\Cyberpunk 2077\benchmarkResults'
$before = @{}
if (Test-Path $benchRoot) {
    Get-ChildItem $benchRoot -Directory | ForEach-Object { $before[$_.Name] = $true }
}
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
    for ($i = 1; $i -le 3; $i++) {
        $start = Get-Date
        Write-Output ("=== RUN {0} start {1} ===" -f $i, $start.ToString('s'))
        $p = Start-Process -FilePath 'C:\Games\Cyberpunk2077\bin\x64\Cyberpunk2077.exe' -ArgumentList '-benchmark' -WorkingDirectory 'C:\Games\Cyberpunk2077\bin\x64' -PassThru -Wait
        Write-Output ("=== RUN {0} exit {1} elapsed {2:N1}s ===" -f $i, $p.ExitCode, ((Get-Date) - $start).TotalSeconds)
        Start-Sleep -Seconds 5
    }
} finally {
    Stop-Job $job -ErrorAction SilentlyContinue
    Receive-Job $job -ErrorAction SilentlyContinue | Out-Null
    Remove-Job $job -Force -ErrorAction SilentlyContinue
}
$after = Get-ChildItem $benchRoot -Directory | Where-Object { -not $before.ContainsKey($_.Name) } | Sort-Object Name
foreach ($d in $after) { Write-Output ("NEWDIR " + $d.Name) }
