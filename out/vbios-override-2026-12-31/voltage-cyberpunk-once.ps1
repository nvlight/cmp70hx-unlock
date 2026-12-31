$ErrorActionPreference = 'Continue'
$dir = 'C:\Temp\70hx-vbios'
$samplerCsv = Join-Path $dir 'voltage-fgpc350-sampler.csv'
Write-Output "=== PRE-STATE ==="
& 'C:\Windows\System32\nvidia-smi.exe' --query-gpu=name,clocks.sm,clocks.max.sm,power.draw,power.limit,temperature.gpu,driver_version --format=csv
& (Join-Path $dir 'vbios-loader.exe') verify --gpu 0
$gameRunning = @(Get-Process Cyberpunk2077 -ErrorAction SilentlyContinue)
Write-Output ("cyberpunk already running: {0}" -f ($gameRunning.Count -gt 0))
if ($gameRunning.Count -gt 0) { Write-Output "ABORT: game already running"; exit 1 }

Write-Output "=== START SAMPLER ==="
if (Test-Path $samplerCsv) { Remove-Item $samplerCsv -Force }
$sampler = Start-Process -FilePath 'python' -ArgumentList @((Join-Path $dir 'sample_telemetry_voltage.py'), $samplerCsv, '250', '300') -PassThru -WindowStyle Hidden
Write-Output ("sampler pid={0}" -f $sampler.Id)
Start-Sleep -Seconds 2

Write-Output "=== CYBERPUNK RUN 1/1 ==="
& (Join-Path $dir 'run_cyberpunk_fast.ps1') -Tag 'voltage-fgpc350' -Count 1

Write-Output "=== STOP SAMPLER ==="
Start-Sleep -Seconds 2
if (-not $sampler.HasExited) { Stop-Process -Id $sampler.Id -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 1
if (Test-Path $samplerCsv) { Write-Output ("sampler csv size={0}" -f (Get-Item $samplerCsv).Length) }
Write-Output "=== POST-STATE ==="
& 'C:\Windows\System32\nvidia-smi.exe' --query-gpu=name,clocks.sm,clocks.max.sm,power.draw,temperature.gpu --format=csv
Get-CimInstance Win32_Process -Filter "Name='GPU-Z.2.71.0.exe'" | ForEach-Object { Write-Output ("gpu-z pid={0} cmd={1}" -f $_.ProcessId, $_.CommandLine) }
