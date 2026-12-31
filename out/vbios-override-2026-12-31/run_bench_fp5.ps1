$codes=@()
for ($i=1; $i -le 5; $i++) {
  $out = & 'C:\Temp\70hx-work\bench_fp.exe' 2>&1
  $rc = $LASTEXITCODE
  $codes += $rc
  $lines = $out | Select-String -Pattern 'FP32_FMA_TFLOPS|FP64_FMA_TFLOPS|CUDA error'
  Write-Output ("RUN $i rc=$rc " + ($lines -join '; '))
}
Write-Output ("CODES " + ($codes -join ','))
