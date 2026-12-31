$ErrorActionPreference = 'Continue'
$csv = 'C:\Temp\70hx-vbios\voltage-validate-benchfp.csv'
if (Test-Path $csv) { Remove-Item $csv -Force }
$sampler = Start-Process -FilePath 'python' -ArgumentList @('C:\Temp\70hx-vbios\sample_telemetry_voltage.py', $csv, '250', '45') -PassThru -WindowStyle Hidden
Write-Output ("sampler pid={0}" -f $sampler.Id)
Start-Sleep -Seconds 2
for ($i = 1; $i -le 5; $i++) {
    $out = & 'C:\Temp\70hx-work\bench_fp.exe' 2>&1
    $rc = $LASTEXITCODE
    $line = ($out | Select-String -Pattern 'FP32_FMA_TFLOPS').Line
    Write-Output ("RUN {0} rc={1} {2}" -f $i, $rc, $line)
}
Start-Sleep -Seconds 2
if (-not $sampler.HasExited) { Stop-Process -Id $sampler.Id -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 1
Write-Output ("csv exists={0} size={1}" -f (Test-Path $csv), (Get-Item $csv).Length)
Get-Content $csv -Head 6
