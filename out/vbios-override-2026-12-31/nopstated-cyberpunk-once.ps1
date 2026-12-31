$ErrorActionPreference = 'Continue'
$dir = 'C:\Temp\70hx-vbios'
$samplerCsv = Join-Path $dir 'nopstated-check1-sampler.csv'
Write-Output "=== PRE-STATE (pstated must be absent) ==="
$pst = Get-Process nvidia-pstated -ErrorAction SilentlyContinue
if ($pst) { Write-Output ("ABORT: nvidia-pstated still running pid={0}" -f $pst.Id); exit 1 }
Write-Output "pstated: not running (confirmed)"
& 'C:\Windows\System32\nvidia-smi.exe' --query-gpu=name,pstate,clocks.sm,clocks.max.sm,power.draw,power.limit,temperature.gpu,driver_version --format=csv
& (Join-Path $dir 'vbios-loader.exe') verify --gpu 0
& 'C:\Temp\70hx-work\ssdiag.exe' > (Join-Path $dir 'ssdiag-nopstated-pre.txt') 2>&1
Select-String -Path (Join-Path $dir 'ssdiag-nopstated-pre.txt') -Pattern 'VERDICT|\[PASS\] SS' | ForEach-Object { Write-Output $_.Line }
$gameRunning = @(Get-Process Cyberpunk2077 -ErrorAction SilentlyContinue)
Write-Output ("cyberpunk already running: {0}" -f ($gameRunning.Count -gt 0))
if ($gameRunning.Count -gt 0) { Write-Output "ABORT: game already running"; exit 1 }

Write-Output "=== START SAMPLER ==="
if (Test-Path $samplerCsv) { Remove-Item $samplerCsv -Force }
$sampler = Start-Process -FilePath 'python' -ArgumentList @((Join-Path $dir 'sample_telemetry_voltage.py'), $samplerCsv, '250', '300') -PassThru -WindowStyle Hidden
Write-Output ("sampler pid={0}" -f $sampler.Id)
Start-Sleep -Seconds 2

Write-Output "=== CYBERPUNK RUN 1/1 (no pstated) ==="
& (Join-Path $dir 'run_cyberpunk_fast.ps1') -Tag 'nopstated-check1' -Count 1

Write-Output "=== STOP SAMPLER ==="
Start-Sleep -Seconds 2
if (-not $sampler.HasExited) { Stop-Process -Id $sampler.Id -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 1
if (Test-Path $samplerCsv) { Write-Output ("sampler csv size={0}" -f (Get-Item $samplerCsv).Length) }
Write-Output "=== POST-STATE ==="
& 'C:\Windows\System32\nvidia-smi.exe' --query-gpu=name,pstate,clocks.sm,clocks.max.sm,power.draw,temperature.gpu --format=csv
& 'C:\Temp\70hx-work\ssdiag.exe' > (Join-Path $dir 'ssdiag-nopstated-post.txt') 2>&1
Select-String -Path (Join-Path $dir 'ssdiag-nopstated-post.txt') -Pattern 'VERDICT|\[PASS\] SS' | ForEach-Object { Write-Output $_.Line }
