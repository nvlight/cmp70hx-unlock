$ErrorActionPreference='Continue'
$dir='C:\Temp\70hx-work'
$job = Start-Job -ScriptBlock {
  for ($i=0; $i -lt 40; $i++) {
    $g = & 'C:\Windows\System32\nvidia-smi.exe' --query-gpu=clocks.current.sm,clocks.current.memory,power.draw,temperature.gpu,pstate --format=csv,noheader 2>$null
    "$(Get-Date -Format HH:mm:ss.fff) $g"
    Start-Sleep -Milliseconds 200
  }
}
& "$dir\bench_fp.exe"
Stop-Job $job | Out-Null
"=== telemetry samples ==="
Receive-Job $job
