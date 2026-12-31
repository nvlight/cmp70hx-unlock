# Сырые доказательства исследования 2026-12-31

Живые измерения на целевой машине (CMP 70HX `10de:248a`, GA104, 8 ГБ,
ASUS Z170 PRO GAMING, Windows 10 21H2 build 19044.2846, NVIDIA 616.92 R0
после NVIDIA-patcher). Все команды выполнялись из WSL2 через Windows
interop; инструменты лежали в `C:\Temp\70hx-work` (не по UNC-пути), Python:
`C:\Users\Administrator\AppData\Local\Programs\Python\Python310\python.exe`.

Инструменты и их отпечатки:

- `ssdiag.exe` = `C:\Users\Administrator\cmp50test\ssdiag-x86_64-windows-0.9.14.exe`,
  SHA-256 `28173CCEEDC35A68B2794D0096AAD07B82B058E2DC90E999D8DE49C0429A7C0C`,
  968192 байт.
- `nvlddmkm.sys` = `C:\Windows\System32\DriverStore\FileRepository\nvaci.inf_amd64_a67dee097fad6b1e\nvlddmkm.sys`,
  113939360 байт, SHA-256 `1F0D932DCE22CE14AB1ED22B7A1F28B616A654783688BEC57D52D8CA83DE7DC2`
  (R0 = текущий NVIDIA-patcher 616.92, см. `docs/GR-DRIVER-PATCH.md`).
- CUDA Toolkit 13.3 (`nvcc` V13.3.73), MSVC 14.44/14.51, gnu-efi, GCC 12.5.0
  для EFI-сборки.

Все команды `ssdiag.exe --raw-io` без `--target-offset` только читают.
Единственные записи в этом сеансе — два явно помеченных volatile-выстрела:
`0x00823808 <- 0x03900888` (Quadro override, применён и оставлен) и
`0x00820168 <- 0x1` (проба TTU fuse shadow, отброшена). OTP/fuse
programming (`FUSEWDATA`/`CMD_WRITE`) не выполнялось.

## Команды и файлы

| Файл | Команда (в `C:\Temp\70hx-work`) | Что доказывает |
|---|---|---|
| `ssdiag-full.txt` | `ssdiag.exe > ssdiag-full.txt` | Полный read-only дамп: FEAT, fuse, media, L2, PCIe, ReBAR, topology; `VERDICT [ampere]: UNLOCKED` |
| `ssdiag-raw-read.txt` | `ssdiag.exe --raw-io --select 248a --read-offset 0x00823808 --read-offset 0x00823814 --read-offset 0x00823830` | До записи Quadro: `0x823808=0x01100380`, `0x823814=0x00000033`, `0x823830=0x4` |
| `ssdiag-quadro-write.txt` | `ssdiag.exe --raw-io --select 248a --target-offset 0x00823808 --value 0x03900888` | Запись Quadro override: `poke 0x823808 <- 0x3900888 -> readback OK` |
| `ssdiag-quadro-readback.txt` | `ssdiag.exe --raw-io --select 248a --read-offset 0x00823808 --read-offset 0x00823814` | После записи: `0x823808=0x03900888`, `0x823814=0x00000300` |
| `ssdiag-raw-feat.txt` | `ssdiag.exe --raw-io --select 248a --read-offset 0x00821168 --read-offset 0x00820370 --read-offset 0x00820378 --read-offset 0x00820414 --read-offset 0x00820350 --read-offset 0x00821058 --read-offset 0x00823808 --read-offset 0x0082380c --read-offset 0x00823810 --read-offset 0x00823814 --read-offset 0x00823818 --read-offset 0x0082381c --read-offset 0x00823820 --read-offset 0x00823824 --read-offset 0x00823828 --read-offset 0x0082382c --read-offset 0x00823830 --read-offset 0x00823834 --read-offset 0x00823838 --read-offset 0x00821168` | `0x821168=0`, `0x823808=0x03900888`, `0x823814=0x300`, `0x823830=4`, media/fuse значения |
| `ssdiag-ttu.txt` | `ssdiag.exe --raw-io --select 248a --read-offset 0x00820160 ... 0x0082037c` | `0x00820168=0` (`OPT_SM_TTU_EN` по GA100/GA10B nvgpu), соседи `0x820160/164/16c=1`; `0x82037c=1` (display disable) |
| `ssdiag-ttu-write.txt` | `ssdiag.exe --raw-io --select 248a --target-offset 0x00820168 --value 0x00000001` | Запись в TTU fuse shadow отброшена: `readback MISMATCH 0x0 (dropped or masked - PLM filter?)` |
| `ssdiag-ttu-after.txt` | `ssdiag.exe --raw-io --select 248a --read-offset 0x00820168 --read-offset 0x00821168 --read-offset 0x00820040 --read-offset 0x00820084 --read-offset 0x00821058 --read-offset 0x00821064` | `0x820168=0`, `0x821168=0`, `EN_SW=1`, `DSOV=1`, `0x821058=1`; карта жива после попытки |
| `ssdiag-raw-after-load.txt` | `ssdiag.exe --raw-io --select 248a --read-offset 0x00823808 --read-offset 0x00823814 --read-offset 0x0082381c --read-offset 0x00823820 --read-offset 0x00823830` | Quadro/SS/GFX живут после CUDA-нагрузки |
| `nvml-census.txt` | `python nvml-census.py` | VF-offset `NOT_SUPPORTED`, лимиты 100/220 Вт, PCIe Gen1 x16, P8 |
| `bar0-read.txt` | `python bar0-read.py -Driver C:\Users\Administrator\cmp50test\ThrottleStop.sys -Bdf 01:00.0` | BAR0-цензус с исправленным адресом `0x823830`; Quadro live `0x300` |
| `pci-config-dump.txt` | `python pci-config-dump.py -Driver C:\Users\Administrator\cmp50test\WinRing0x64.sys -Bdf 01:00.0 -FindUpstream` | `LNKCAP=0x00453D01` (Gen1 x16 max), `LNKSTA=0x1101` (Gen1 x16), `LNKCTL2=1`, `LNKCAP2=2` |
| `nvidia-smi-full.txt` | `nvidia-smi.exe -q > nvidia-smi-full.txt` | Display Active Disabled, BAR1 64 MiB, power 220 W, max clocks 1545/9501, Device Max Gen1 |
| `nvidia-smi-query.csv` | `nvidia-smi.exe --query-gpu=... --format=csv` | Одна строка состояния: 30 SM idle 420 МГц, Gen1 x16 |
| `driver-hash.txt` | PowerShell `Get-FileHash nvlddmkm.sys` | Совпадение с R0 NVIDIA-patcher |
| `bench_fp.cu` + `build_bench.bat` + `run_fp_telemetry.ps1` + `bench-fp-output.txt` | `cmd /c build_bench.bat` (vcvars64 + `nvcc -O2 -arch=sm_86`); `powershell -ExecutionPolicy Bypass -File run_fp_telemetry.ps1 > bench-fp-output.txt` | FP32 10.839 TFLOPS, FP64 0.185 TFLOPS, отношение 1:58.5; телеметрия 1545 МГц / 9501 МГц / ~75 Вт / P0 |
| `nvjpeg_probe.cpp` + `build_nvjpeg.bat` + `nvjpeg-probe-output.txt` | `cmd /c build_nvjpeg.bat` (vcvars64 + `nvcc -O2 -arch=sm_86 ... -lnvjpeg`); `nvjpeg_probe.exe C:\Users\Administrator\AppData\Local\Temp\Inventory.jpg` | `hw_decoder_info engines=0 cores=0`, `hw_encoder_info engines=0`, `HARDWARE create_rc=7 (ARCH_MISMATCH)`; software backends декодируют |
| `stage1_d3d-quadro-live.txt` + `build_d3d.bat` | `cmd /c build_d3d.bat` (vcvars64 + `cl /EHsc /O2 /std:c++17 stage1_d3d.cpp /link d3d11.lib d3d12.lib dxgi.lib`); `stage1_d3d.exe` (при живом Quadro override, применённом после загрузки драйвера) | `d3d12_raytracing_tier=10` (DXR 1.0), `d3d12_total_lane_count=3840` — hardware RT/TTU не появился |
| `stage1_d3d-after-fullprobe-boot.txt`, `vulkan-rt-capabilities-after-fullprobe-boot.txt`, `ssdiag-rt-now.txt` | Те же зонды в загрузке `unlock_fullprobe.efi` 2026-12-31 10:09+, где `QDRV` применён ДО загрузки Windows (`0x823808=0x03900888`, `0x823814=0x300`) | `d3d12_raytracing_tier=10` (DXR 1.0), `VK_KHR_ray_query` отсутствует, `0x820168=0` — отличие от CMP 90HX (GA102, DXR 1.2) |
| `vulkan-rt-capabilities.txt` | `vulkaninfo.exe > vulkaninfo-now.txt`; фильтр строк `ray_query\|ray_tracing\|cooperative_matrix\|mesh_shader` | `VK_KHR_ray_query` отсутствует; есть `VK_KHR_ray_tracing_pipeline` и `VK_NV_ray_tracing` |
| `opengl-quadro-live-cold.json` | `BENCH_LAYERS=1 python bench_safe.py` (холодная карта) | Живой Quadro-режим на NVIDIA CMP 70HX; цифры ниже прогретых из-за P-state |
| `opengl-quadro-live-warm.json` | `bench_fp.exe > nul & set BENCH_LAYERS=1 & python bench_safe.py` (после прогрева до P0) | Совпадает с B из `docs/QUADRO-BENCH.md`: 9944 / 4210 / 5605 / 8016 / 2349 fps |
| `h2d-d2h-bench.txt` | `python C:\Users\Administrator\cmp50test\bench.py` | H2D 3.33 ГБ/с, D2H 3.34 ГБ/с — соответствует Gen1 x16 |
| `fullprobe-build.log` | `cd src && tr -d '\r' < build.sh > _build-lf.sh && PATH=/tmp/cmp70hx-gcc12:$PATH BLOBS=/tmp/blobs70hx FULL_PROBE=1 bash _build-lf.sh` (временная LF-копия после сборки удалена) | Release `38e954e1…` (705536) не изменён; `unlock_fullprobe.efi` `74039352…` (718848) |
| `esp-install-manifest-fullprobe.txt` | `install-esp.ps1 -BootNextOnly -AllowNewBuild -EfiPath ...\unlock_fullprobe.efi` | Установлено на ESP, BootNext взведён, BCD-бэкап и манифест сохранены |
| `../esp-log-fullprobe-r0.txt` (в `out/`) | После перезагрузки 2026-12-31 10:09: `powershell -ExecutionPolicy Bypass -File out\pull-log.ps1 -EspFile -Tag fullprobe-r0` | PASS-прогон `FULL_PROBE` 7936 мс: `QDRV SET old=0x01100080 -> 0x03900888 READOUT_0 0x33 -> 0x300`, `MEDIAPROBE V67WR NVENC/NVDEC ... res=UNCHANGED`, `RBPROBE VERDICT REJECT no_bar1_rebar_capability`, `GRTOPO PRE==POST`, финальный `END` |
| `verify-fullprobe-r0.utf8.txt` / `.raw.txt` | `powershell -ExecutionPolicy Bypass -File out\verify-log.ps1 out\esp-log-fullprobe-r0.txt` | Код 0: `ПРИЁМКА ПРОГОНА ПРОЙДЕНА`; `WPR2 ESTABLISHED 5 раз (3 + 2 MEDIAPROBE-выстрела)` |
| `ssdiag-after-fullprobe.txt` | `ssdiag.exe --raw-io --select 248a --read-offset 0x00823808 ... 0x00820084` после загрузки | В Windows: `0x823808=0x03900888`, `0x823814=0x00000300`, SS0/SS1/GFX=4 живы, media-фьюзы `0x820378=1`/`0x820414=1` без изменений, `0x821058=1`, `0x820084=1` |
| `install-release-1.0.1.txt` + `esp-install-manifest-release-1.0.1.txt` | `install-esp.ps1 -AllowNewBuild -EfiPath ...\cmp70hx-unlock-1.0.1.efi` | Финальная установка релиза 1.0.1 (`3E1E2FB3…`, 707584) на ESP, promote; исправлен баг `bcdedit /setbootentryorder` — displayorder сохранил все записи, код 0 |

## Ключевые строки (как читать)

- `0x823804=0xffffffff` и `0x823818=0` — FEAT-страница открыта, полная скорость;
  `0x82381c=0x88888888`, `0x823820=0x8` — compute-селекторы на максимуме.
- `0x823830=0x4`, `0x823800=0xffffffff`, `0x823b04=0xffffffff` — render-маски
  открыты, `GFX_SPEED_SELECT=0x4`.
- `0x823808=0x03900888`, `0x823814=0x00000300` — Quadro feature tier применён
  в этой загрузке (volatile, после FLR выживает благодаря AON).
- `0x820350=0x3`, `0x820760..=0f 0f 01 00 00 00`, `0x820c38..=3f 3f 31 30 30 30`
  — 15/24 TPC = 30/48 SM, 9 TPC выключены OPT-битами.
- `0x820378=1`/`0x820c24=3` — NVDEC fused off (OPT+DEFECTIVE);
  `0x820414=1`/`0x820d68=1` — NVENC fused off (OPT);
  `0x820370=0`/`0x820c0c=1` — NVJPG: HW-движка на GA104 нет архитектурно.
- `0x820168=0` (`OPT_SM_TTU_EN`), запись отброшена; `0x820c1c` и прочие fuse-
  гейты: `EN_SW_OVERRIDE=1`, `DSOV (0x820084)=1`, `SECURE_FUSE_RESENSE_DISABLE
  (0x821058)=1`, `OPT_FEATURE_FUSES_OVERRIDE_DISABLE (0x8203f0)=0`.
- `0x820250=1`, `0x82057c=1`, `0x820580=1`, `0x820520=0x16e80000` — PCIe
  Gen3/Gen2 OTP-запреты; `LNKSTA` Gen1 x16.
- L2: `LTC[0..7]` slice mask 2/4, `LTC[8..11]` floorswept;
  `0x822900=0x000000c3` — 2 МБ.

## Замечание о текущем состоянии ESP

Комбинированный образ `unlock_fullprobe.efi`
(`74039352B4EFF4CC906639E14F0BB256`, 718848 байт: `MEDIA_PROBE` +
`FX_QUADRO_OVR=1` + read-only `REBAR_PROBE` + read-only `GR_TOPOLOGY`) был
загружен на железе 2026-12-31 после перезагрузки в 10:09 и прошёл
`verify-log.ps1` с кодом 0 (`out/esp-log-fullprobe-r0.txt`, 7936 мс).
После этого на ESP установлен финальный релиз 1.0.1
(`3E1E2FB3D72777428CE8B9E1C23309AA`, 707584 байт, `-AllowNewBuild`,
promote-режим): `\EFI\70HX\70HXUNLK.EFI = 3E1E2FB3…`, `70HXLOG.DAT`
обнулён при установке (4 МиБ). Свежий лог следующей загрузки ещё не снят;
предыдущий PASS-лог того же бинарника — `out/esp-log-esp-quadro-r0.txt`.
Release-сборка из HEAD без Quadro (`38E954E1…`) воспроизводится байт-в-байт.
