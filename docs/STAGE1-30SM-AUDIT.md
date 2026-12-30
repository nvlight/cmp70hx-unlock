# Stage 1: read-only аудит CMP 70HX на 30 SM

Дата: 2026-12-13.

Область: текущая загрузка с E1 dry-run, драйвер 616.92, без записи fuse/OTP,
без установки загрузчика на ESP и без перезагрузки. Все измерения ниже сделаны
на одной физической карте `10de:248a`, 8 ГБ, GA104.

## 1. Железо, драйвер и режим работы

| Параметр | Значение |
|---|---|
| `nvidia-smi` Product Name | `NVIDIA CMP 70HX` |
| PCI ID | `10de:248a`, subsystem `248a:10de`, rev `a1` |
| GPU part number | `248A-100-A1` |
| Board ID | `0x100` |
| VBIOS | `94.04.5d.00.07` |
| Драйвер | `616.92`, CUDA UMD `13.4` |
| Память | `8192 MiB`, 256-bit, 2 MiB L2 |
| Power limit | `220 W` |
| PCIe | Gen1 x16 сейчас, Gen2 x16 максимум |
| Display | `Render-Only Device`, `Display Active: Disabled`, `Display Attached: No` |
| Температура / idle | `27 °C`, `12.76 W`, `420/405 MHz` |

`dxdiag` на той же загрузке:

- Windows 10 IoT LTSC, build `19044`, 40 960 MB RAM;
- card name: `NVIDIA GeForce RTX 3070 Ti`;
- chip type: `NVIDIA CMP 70HX`;
- device type: `Render-Only Device`, problem code: `No Problem`;
- driver file version `32.00.0016.1692`, DDI `12`, WDDM `2.7`;
- feature levels: `12_1, 12_0, 11_1, 11_0, ...` (без `12_2`);
- драйвер не WHQL — ожидаемо для render-патча, Code 43 нет.

Имя `RTX 3070 Ti` в Windows — это результат render-патча/INF, а не вторая
карта. `nvidia-smi` видит ровно один GPU. Известная дублирующая запись
`FIND total targets=2` в UEFI-логе относится к фантомному duplicate
enumeration, а не к второй физической карте.

Источники: `out/stage1/nvidia-smi-q.txt`,
`out/stage1/nvidia-smi-query.csv`, `out/stage1/dxdiag.txt`,
`out/stage1/win32-videocontroller.txt`.

## 2. Топология: 30 SM — это 15 TPC

Native RM (`out/rm-topology-cmp70hx.json`, только GET-команды):

```text
gpcMask              = 0x3C
physGfxGpcMask       = 0x3C
numGfxTpc            = 15
TPC mask per GPC     = 0x0, 0x0, 0xE, 0xF, 0xF, 0xF
```

Расшифровка:

- GPC0 и GPC1 выключены (`gpcMask` имеет биты 2..5, а не 0..5);
- в GPC2 включены TPC1..TPC3, TPC0 выключен (`0xE`);
- в GPC3, GPC4, GPC5 включены все 4 TPC (`0xF`);
- `3 + 4 + 4 + 4 = 15` TPC, по 2 SM на TPC = `30 SM`.

CUDA подтверждает ту же картину: `multiProcessorCount=30`,
`compute_capability=8.6`, 1536 threads/SM, 16 blocks/SM, 65 536 regs/SM,
102 400 shared/SM, 2 MiB L2, 256-bit bus, `asyncEngineCount=5`,
`cooperativeLaunch=1`, `ECCEnabled=0`. Теоретическая память:
`608.1 GB/s` при 9501 MHz и 256-bit.

RM-путь изменения топологии отсутствует:

- `GET_TPC_RECONFIG_MASK` для всех GPC вернул `NV_ERR_NOT_SUPPORTED` (86);
- `GET_PHYS_GPC_MASK` вернул `NV_ERR_INSUFFICIENT_PERMISSIONS` (27);
- `gpcMask` и `numGfxTpc` — это OUT-поля query-команд, не SET.

Вывод: 30 SM — устойчивый fuse-пол. E1 потенциально может включить GPC0/GPC1
и добавить 8 TPC = 16 SM, то есть максимум 46 SM. Для 48 SM нужен ещё
GPC2 TPC0 (1 TPC = 2 SM), а это отдельный, субтрактивный механизм, которого
E1 не адресует.

## 3. Что работает

| Возможность | Статус | Факт |
|---|---|---|
| CUDA / SM | работает | 30 SM, CC 8.6, 3840 CUDA cores |
| Tensor TF32 | работает | 20.2–20.4 TFLOPS, sustained 20.30 TFLOPS / 15.23 s |
| FP32 FMA | работает | ~5.49 TFLOPS |
| Память | работает | D2D copy 282.5 GB/s учтённых байт (~565 GB/s трафика), SM copy 284.0 GB/s |
| D3D11 | context created | feature level `11_1` (`0xb100`), raster workload не запускался |
| D3D12 raster | workload completed | Cyberpunk 2077, 28 прогонов на 616.92, 1920×1080 High, RT off, DLSS off, медиана `51.929 fps` |
| D3D12 DXR | declared | `D3D12_RAYTRACING_TIER_1_0` (numeric `10`), workload не запускался |
| D3D12 mesh shader | declared | tier `1` (numeric `10`) |
| D3D12 VRS | declared | tier `2` |
| Vulkan raster | declared | device enumerated, `apiVersion 1.4.351`, драйвер 616.92 |
| Vulkan RT pipeline | declared | `VK_KHR_acceleration_structure`, `VK_KHR_ray_tracing_pipeline`, `VK_KHR_ray_tracing_maintenance1` |
| Vulkan cooperative matrix | declared | `VK_KHR_cooperative_matrix` rev 2 |
| Vulkan mesh shader | declared | `VK_EXT_mesh_shader` rev 1 |
| nvJPEG library | работает, движок не подтверждён | 1000 декодов 1024×1024 за 1.336 s, 784.6 MP/s; JPEG utilization 0% |

### D3D12 raster: точные цифры

28 прогонов Cyberpunk 2077 с `gpuDriverVersion = Nvidia v 61692 [r616_69]`,
`1920×1080`, texture preset `High`, `RT=false`, `DLSS=false`, `FG=false`:

- медиана average FPS: `51.929`;
- 25 из 28 прогонов: `51.6–52.2 fps`;
- три выброса: `8.858`, `16.300`, `8.882 fps` (старые/холодные прогоны);
- последние 5 прогонов: `51.695–52.060 fps`.

Это подтверждает, что D3D12 raster-нагрузка реально выполняется на 30 SM.
Это не формальный `render-probe-v1` и не DXR-нагрузка.

### D3D12 feature report

```
d3d11_feature_level          = 0xb100  (11_1)
d3d12_max_feature_level      = 0xc100  (12_1)
d3d12_raytracing_tier        = 10      (DXR 1.0)
d3d12_mesh_shader_tier       = 10      (tier 1)
d3d12_variable_rate_shading_tier = 2   (VRS tier 2)
d3d12_sampler_feedback_tier  = 90      (0.9)
d3d12_total_lane_count       = 3840    (30 SM × 128)
d3d12_resource_binding_tier  = 3
d3d12_tiled_resources_tier   = 3
d3d12_conservative_rasterization_tier = 3
d3d12_render_pass_tier       = 0
```

D3D12 Ultimate feature level `12_2` не выставлен, но DXR 1.0, mesh shader
tier 1 и VRS tier 2 доступны через отдельные capability-запросы. Это важное
различие: `12_1` в `dxdiag` не означает отсутствие DXR.

### Vulkan: что именно объявлено

`vulkaninfo` для GPU1:

- device: `NVIDIA CMP 70HX`;
- `apiVersion = 1.4.351`, driver `616.92`;
- `VK_KHR_acceleration_structure` rev 13;
- `VK_KHR_ray_tracing_pipeline` rev 1;
- `VK_KHR_ray_tracing_maintenance1` rev 1;
- `VK_KHR_cooperative_matrix` rev 2;
- `VK_EXT_mesh_shader` rev 1;
- `VK_KHR_ray_query` **не найден**;
- Vulkan video extensions (`VK_KHR_video_queue`, decode/encode H.264/H.265/AV1)
  **не найдены**.

RT properties: `maxRayRecursionDepth=31`, `maxGeometryCount=16777215`,
`maxInstanceCount=16777215`, `maxPrimitiveCount=536870911`,
`shaderGroupHandleSize=32`.

Vulkan raster workload не запускался; это только declaration/enumeration.

## 4. Что не работает

### NVENC: недоступен

Один и тот же `ffmpeg 6.1-full_build` с поддержкой NVENC/NVDEC/CUVID:

- `h264_nvenc`: `OpenEncodeSessionEx failed: unsupported device (2)`,
  `No capable devices found`;
- `hevc_nvenc`: то же;
- `av1_nvenc`: то же;
- выходной файл не создан (`Nothing was written into output file`).

Это не ошибка сборки ffmpeg: software H.264/HEVC/MJPEG encodes на этой же
сборке проходят. Отказ приходит из NVENC API на этапе открытия сессии.

### NVDEC: недоступен

Проверены `h264_cuvid`, `hevc_cuvid`, `av1_cuvid`, `mjpeg_cuvid` на
software-сгенерированных файлах:

- `Codec h264_cuvid is not supported`;
- `Codec hevc_cuvid is not supported`;
- `Codec av1_cuvid is not supported`;
- `Codec mjpeg_cuvid is not supported`.

То есть все протестированные hardware-decode пути недоступны. `nvcuvid.dll`
и `nvEncodeAPI64.dll` в системе присутствуют; проблема не в отсутствии DLL.

### nvJPEG: библиотека работает, аппаратный NVJPG не подтверждён

`nvJPEG` декодирует 1024×1024 JPEG в RGBI, checksum `306176119`:

- 1000 итераций: `1336.395 ms`, `1.336 ms/кадр`, `784.630 MP/s`;
- во время нагрузки: GPU utilization `81–87%`, memory utilization `2–33%`,
  power `35.33 W`, SM `1545 MHz`;
- `nvidia-smi` JPEG utilization всё время `0%`.

Вывод: библиотечный путь `nvJPEG` работает и использует GPU, но счётчик
отдельного JPEG-движка не растёт. Нельзя утверждать, что задействован
аппаратный NVJPG; возможно, декодирование идёт через SM. Это уточнение
важнее, чем прежняя формулировка «NVJPG работает».

## 5. Производительность и тепловой режим

Стабильные прогоны CUDA:

- D2D copy: `281.84–282.45 GB/s` учтённых байт; с учётом чтения+записи это
  около `563–565 GB/s` трафика;
- SM copy: `283.51–284.01 GB/s`;
- TF32 GEMM: `20.20–20.44 TFLOPS`;
- FP32 FMA: `5493–5495 GFLOPS`.

Sustained 15.23 s, 2250 итераций TF32 GEMM:

- `20.30 TFLOPS` sustained;
- SM `1545 MHz`, memory `9501 MHz`;
- GPU utilization `100%`, memory utilization медиана `53%` (52–55%);
- power медиана `130.1 W`, максимум `131.0 W` при лимите `220 W`;
- температура `36 °C` медиана, максимум `38 °C`;
- pstate `P0`, без throttling.

То есть карта стабильна на 30 SM и далека от power/thermal limit. Ограничение
30 SM — топологическое/fuse, а не охлаждение или питание.

## 6. Что это значит для разблокировки

1. **30 SM — рабочий baseline.** CUDA, tensor, D3D12 raster и Vulkan RT
   declaration доступны; карта не в Code 43.
2. **E1 dry-run безопасен и уже подтверждён.** Stage 1 не менял fuse и не
   вооружал E1.
3. **Armed E1 по-прежнему заблокирован.** Публичная семантика
   `0x00820078`/`0x00820350` не подтверждена; запасной карты нет;
   software-rollback для OTP/fuse не доказан. См.
   `docs/STAGE1-FUSE-SEMANTICS.md`.
4. **E1 максимум даёт 46 SM, не 48.** GPC0/GPC1 добавляют 8 TPC; для 48 SM
   нужен ещё GPC2 TPC0, а его контроль субтрактивный и не покрыт E1.
5. **Media — отдельная ось.** NVENC/NVDEC недоступны, nvJPEG library работает,
   но аппаратный JPEG-движок не подтверждён. Это нельзя «починить» только
   включением GPC0/GPC1; нужен отдельный анализ media-fuse/strap. Публично
   существует `NV_FUSE_OPT_NVDEC_DISABLE=0x00820378` на GA100/TU102, но E0
   его не читал, поэтому причина именно на этой карте не доказана.

## 7. Что не проверено в Stage 1

- D3D11 raster workload: context создан, реальный кадр не рисовался.
- Vulkan raster workload: device/extension enumeration есть, кадр не рисовался.
- DXR workload на текущем драйвере 616.92: есть только старые RT-прогоны
  Cyberpunk на драйвере 61047 (2 прогона, медиана ~9.7 fps; один RT/DLSS-off
  ~5.25 fps). Для 3-прогонного текущего DXR-теста этого недостаточно.
- OptiX: SDK/`optix.h` не установлены, workload не запускался.
- Media-fuse census: `0x00820378` не читался в E0; чтение потребует новой
  read-only сборки, прошивки и перезагрузки.
- Полный `render-probe-v1`: не собирался; текущий отчёт —
  `stage1-audit-v1`, а не формальная приёмка.

## 8. Доказательства

| Файл | Что содержит |
|---|---|
| `out/stage1/nvidia-smi-q.txt` | полный `nvidia-smi -q` |
| `out/stage1/nvidia-smi-query.csv` | валидный CSV с ключевыми полями |
| `out/stage1/dxdiag.txt` | D3D feature levels, WDDM, render-only |
| `out/stage1/cudaprops-30sm.txt` | CUDA properties |
| `out/stage1/stage1_cuda_mem-runs.txt` | 4 прогона памяти/TF32/FP32 |
| `out/stage1/stage1_cuda_sustain-run.txt` | sustained TF32 15.23 s |
| `out/stage1/stage1_cuda_sustain-telemetry.csv` | power/temp/clocks |
| `out/stage1/stage1_d3d-run.txt` | D3D11/D3D12 capability report |
| `out/stage1/vulkaninfo.txt` | Vulkan extensions/properties |
| `out/stage1/cyberpunk-cmp70hx.json` | 34 прогона, группировка по драйверу/RT/DLSS |
| `out/stage1/ffmpeg-media-tests.txt` | NVENC failures |
| `out/stage1/ffmpeg-decode-tests.txt` | NVDEC/CUVID failures |
| `out/stage1/nvjpeg-1000-run.txt` | nvJPEG 1000 итераций |
| `out/stage1/nvjpeg-1000-telemetry.csv` | JPEG/GPU utilization |
| `out/stage1/rom-scan.json` | локальные ROM, CRC, строки версии |
| `out/rm-topology-cmp70hx.json` | native RM topology |
| `out/stage1/EVIDENCE-SHA256.txt` | SHA-256 и размеры ключевых файлов |

Текстовые логи в main-репозитории нормализованы в UTF-8; исходные UTF-16-копии
остались в рабочем дереве `..\exp-e0\out\stage1`. `EVIDENCE-SHA256.txt`
относится к нормализованным копиям, перечисленным в этом же каталоге.
Сырые `.exe`, `.jpg`, `.mp4`, `.mkv`, `.avi` и `.obj` не коммитятся: это
воспроизводимые локальные артефакты. Исходники тестов лежат в
`src/tools/stage1/`; они только читают состояние и не пишут в GPU.
