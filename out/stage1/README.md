# Stage 1 evidence (CMP 70HX, 30 SM)

Это read-only доказательства Stage 1, собранные 2026-12-13 на CMP 70HX
(`10de:248a`, 8 ГБ) с драйвером 616.92.

- `stage1-capabilities.json` — машиночитаемая сводка возможностей;
- `EVIDENCE-SHA256.txt` — SHA-256 и размеры файлов этого каталога, а также
  `out/rm-topology-cmp70hx.json`, исторические логи `out/usb-log-e0.txt`,
  `out/usb-log-e1-dry.txt`;
- `rom-scan.json` — CRC/строки локальных ROM; совпадения с E0 CRC нет;
- `cyberpunk-cmp70hx.json` — 34 прогона, включая 28 текущих D3D12 raster;
- `nvidia-smi-*.txt/csv`, `dxdiag.txt`, `vulkaninfo*.txt`,
  `cudaprops-30sm.txt` — сырые inventory-данные;
- `stage1_cuda_*`, `nvjpeg-*` — CUDA/nvJPEG прогоны;
- `ffmpeg-*.txt` — отказы NVENC/NVDEC.

Логи, которые PowerShell сохранил в UTF-16, в этом каталоге нормализованы в
UTF-8 для ревью. Исходные UTF-16-файлы остались в рабочем дереве
`..\exp-e0\out\stage1`; хэши в `EVIDENCE-SHA256.txt` относятся к
нормализованным копиям. Правило `.gitattributes` `out/stage1/** -text`
сохраняет байты (включая исходные CRLF), поэтому SHA-256 не зависят от
`core.autocrlf`. Никаких GPU-записей, OTP/fuse-программирования или установки
загрузчика на ESP при сборе этих данных не выполнялось.
