# Stage 1 read-only tools

Эти утилиты собраны для аудита CMP 70HX (30 SM) и **не пишут** в GPU:
нет MMIO-записей, нет OTP/fuse, нет прошивки. Они не входят в релизный
`unlock_v3r.efi` и не используются сборочным скриптом.

## Состав

- `stage1_cuda_bench.cu` — CUDA properties, D2D/SM copy, TF32 GEMM, FP32 FMA
  и опциональный sustained-прогон.
- `stage1_nvjpeg.cpp` — nvJPEG decode 1024×1024 JPEG с числом итераций.
- `stage1_d3d.cpp` — D3D11/D3D12 capability report, без raster workload.
- `rom_scan.py` — read-only CRC32/строки локальных `*.rom`.
- `cyberpunk_census.py` — read-only разбор `summary.json` Cyberpunk 2077.

## Сборка и запуск (Windows, пример)

```powershell
# CUDA
nvcc -O2 -o stage1_cuda_bench.exe stage1_cuda_bench.cu
.\stage1_cuda_bench.exe 0        # быстрый прогон
.\stage1_cuda_bench.exe 15       # sustained 15 s

# nvJPEG; PATH должен содержать nvjpeg64_13.dll
cl /nologo /EHsc /O2 /std:c++17 stage1_nvjpeg.cpp /Fe:stage1_nvjpeg.exe /link nvjpeg.lib
.\stage1_nvjpeg.exe test.jpg 1000

# D3D
cl /nologo /EHsc /O2 /std:c++17 stage1_d3d.cpp /Fe:stage1_d3d.exe /link d3d11.lib d3d12.lib dxgi.lib
.\stage1_d3d.exe

# Python
python rom_scan.py
python cyberpunk_census.py
```

`rom_scan.py` и `cyberpunk_census.py` содержат локальные пути этой машины;
при переносе на другой хост поменяйте константы `ROOT`/`OUT`.

## Что считается доказательством

- `stage1_d3d-run.txt` — capability report, но **не** raster workload.
- `cyberpunk-cmp70hx.json` — реальные D3D12 raster-прогоны, сгруппированные
  по драйверу, разрешению, RT/DLSS.
- `nvjpeg-1000-run.txt` — библиотечный nvJPEG; `utilization.jpeg=0` означает,
  что отдельный JPEG-движок не подтверждён.
- `ffmpeg-media-tests.txt` / `ffmpeg-decode-tests.txt` — отказы NVENC/NVDEC.
