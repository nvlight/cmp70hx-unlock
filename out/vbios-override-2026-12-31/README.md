# VBIOS override: read-only разведка и подготовка (2026-12-31)

План выполнения: [`../../docs/PLAN-VBIOS-OVERRIDE-2026-12-31.md`](../../docs/PLAN-VBIOS-OVERRIDE-2026-12-31.md).

В этом каталоге — только сводки/JSON-выводы разведки и измерений. Сами ROM и
payload-бинарники лежат **вне git** в `C:\Temp\70hx-vbios` (AGENTS.md
запрещает коммитить firmware/payload blobs и ROM-дампы).

Текущий прогресс:
- read-only разведка: `vbios-loader status` был `override: none`, `verify` —
  `stored override: none`, в GPU/реестр ничего не писалось;
- baseline 2026-12-31 13:03–13:08: Cyberpunk 3× — медиана 51.195 fps,
  minFps 41.849, SM 1545 МГц, power_max 129.42 Вт, temp_max 56 °C;
  FP32 10.841 / FP64 0.185 TFLOPS (`baseline-summary.txt`);
- 2026-12-31 13:09: этап 1 — стоковый relocated payload `payload-stock.bin`
  записан в драйверный ключ 0002 командой `vbios-loader.exe load` (код 0),
  `status` показывает `override: vbios 473088 bytes, sha256 7cfea3ba…`.
- 2026-12-31 13:12:21 — перезагрузка; 13:14 проверено: `verify` =
  **override-active** («The driver is using the stored override (verified byte
  by byte)»), `running VBIOS 473088 bytes, sha256 7cfea3ba…`. Свежий release
  1.0.1 журнал `../esp-log-release101-vbios-stock.txt` прошёл `verify-log.ps1`
  (код 0, 4828 мс). `bench_fp`: 10.839 / 0.185 TFLOPS; Cyberpunk
  `benchmark_2026-12-31_13-15-06` = 51.765 fps (baseline median 51.195).
  **Этап 1 PASS.**
- 2026-12-31 13:18: этап 2 — `payload-fgpc100.bin` (`factory_gpc_offset_mhz=100`,
  sha256 `05baa16f…`) записан в драйверный ключ 0002 (`vbios-loader load`,
  код 0), `status` показывает `override: vbios 473088 bytes, sha256
  05baa16f…`. После перезагрузки 13:18:45 — **PASS**: `verify` = override-active,
  Max Clocks **1635 МГц** (+90), Cyberpunk медиана **54.077 fps** (+5,63 % к
  baseline 51.195), minFps 41.849→44.382 (+6,05 %), 1 % low 38.685→41.615
  (+7,58 %), power_max 132.9 Вт, temp_max 56 °C, throttle только idle.
  Подробности: `fgpc100-summary.txt`.
- 2026-12-31 13:32: этап 3A — `payload-fgpc200.bin` (`factory_gpc_offset_mhz=200`,
  sha256 `a95788e1…`) записан в драйверный ключ 0002. **Ожидает перезагрузки.**
- 2026-12-31 (вечер): замер фактического напряжения на +350 NVAPI-вызовом
  `0x465F9BCF` (`read_voltage.py` / `sample_telemetry_voltage.py`; `nvidia-smi`
  вольтаж не отдаёт, GPU-Z `-log` не пишет): idle 668.75 мВ; на 1890 МГц под
  нагрузкой — **862.5–875.0 мВ** (валидация на `bench_fp` + 3 прогона
  Cyberpunk с семплером; power max 140.01 Вт, 57 °C, throttle только idle).
  Потолок REL 925 мВ не связывает. Подробности:
  `voltage-fgpc350-summary.txt`, `voltage-fgpc350b-summary.txt`.

## Инструменты

- `vbios-loader.exe` v0.5.1 (2026-12-18), SHA-256
  `716e374974963ab858ad2db32d2468ea85609da81df113aa26269aaef3e27a38`
- `nvbios.exe` 0.1.54 (2026-12-20), SHA-256
  `a8ade8d9173e87ddb171493cf35db1997e4d81ed09c83ad69918296bd146d948`

## Файлы

| Файл | Что это |
|---|---|
| `dump_vbios.py` | Read-only дамп работающего VBIOS через `NvAPI_GPU_GetVbiosImage` (`0xFC13EE11`, `IMAGE_VER=0x00020010`, `IMAGE_SIZE=0xFA000`), два чтения сравниваются |
| `dump.log` | Результат дампа: 557056 байт, SHA-256 `642ce084…`, MD5 `44f9677c…` |
| `tools-and-rom.txt` | Хэши инструментов и дампа |
| `artifact-hashes.txt` | Хэши подготовленных (не загруженных) ROM/payload |
| `nvbios-stock-inspect.json` | Полный вывод `nvbios.exe inspect vbios-stock.rom`: продукт `NVIDIA CMP 70HX`, Ampere, `in_scope=true`, 131 поле, 117 редактируемых |
| `fields-key-values.txt` | Выжимка текущих значений ключевых полей (power, voltage, OCP, offsets, fan) |
| `loader-status.txt` | `vbios-loader.exe status`: GPU 0, `10de:248a`, driver 616.92 (32.0.16.1692), driver key `...\0002`, override none |
| `loader-verify-nooverride.txt` | `vbios-loader.exe verify --gpu 0`: running VBIOS 557056 байт SHA-256 `642ce084…`, stored override none |
| `normalize-stock.json`, `normalize-stock-manifest.json` | `nvbios normalize vbios-stock.rom payload-stock.bin --representation ampere-relocated-v1`: 473088 байт, SHA-256 `7cfea3ba…` |
| `load-stock-dryrun.txt` | `vbios-loader.exe load payload-stock.bin --gpu 0 --dry-run`: планирует `vbios` = payload-stock, `VixLoaderPreviousEnableGpuFirmware = absent`, ничего не записано |
| `edit-fgpc100-dryrun-summary.json` | Dry-run правки `factory_gpc_offset_mhz=100`: 557056 байт, SHA-256 `69a9da94…`, 5 изменённых байт |
| `edit-curve100-dryrun-summary.json` | Dry-run правки `gpc_curve_offset_mhz=100`: 557056 байт, SHA-256 `8f73cda9…`, 11 изменённых байт |
| `load-fgpc100-dryrun.txt` | `vbios-loader.exe load payload-fgpc100.bin --gpu 0 --dry-run`: 473088 байт, SHA-256 `05baa16f…`, ничего не записано |
| `normalize-fgpc100.json`, `normalize-fgpc100-manifest.json` | `normalize` подготовленного `vbios-fgpc100.rom` → `payload-fgpc100.bin` |
| `run_cyberpunk3.ps1` | Скрипт: 3× `Cyberpunk2077.exe -benchmark` с 500-мс телеметрией `nvidia-smi` |
| `baseline-cyberpunk.log` | Вывод запуска 3 прогонов: exit 0, новые каталоги benchmark |
| `baseline-runs/<dir>/summary.json` | Сырые summary.json трёх baseline-прогонов |
| `baseline-telemetry.csv` | 609 сэмплов: SM 1545 МГц, power_max 129.42 Вт, temp_max 56 °C, throttle=0x1 (idle) |
| `baseline-bench-fp.txt` | baseline `bench_fp.exe`: FP32 10.841 / FP64 0.185 TFLOPS |
| `baseline-summary.txt` | Сводка baseline с условиями и медианами |
| `load-stock-real.txt` | `vbios-loader.exe load payload-stock.bin --gpu 0`: запись в реестр, код 0, требуется Restart Windows |
| `status-after-stock-load.txt` | `status` после записи: `override: vbios 473088 bytes, sha256 7cfea3ba…` (ожидает перезагрузки) |
| `verify-after-stock-reboot.txt`, `status-after-stock-reboot.txt`, `ssdiag-after-stock-reboot.txt` | Проверка после перезагрузки 13:12:21: `override-active` для `payload-stock.bin`; `0x823808=0x03900888`, `0x823814=0x300`, SS0/SS1/GFX живы |
| `stockoverride-runs/benchmark_2026-12-31_13-15-06/summary.json`, `stockoverride-telemetry.csv`, `stockoverride-bench-fp.txt`, `stockoverride-cyberpunk.log`, `stockoverride-summary.txt` | Измерения при активном стоковом override: Cyberpunk 51.765 fps, SM 1545 МГц, power_max 129.98 Вт, temp_max 55 °C, throttle 0x1; FP32/FP64 10.839/0.185 TFLOPS — как baseline |
| `verify-release101-vbios-stock.utf8.txt` | Вывод `out/verify-log.ps1` на свежем логе релиза 1.0.1 после перезагрузки (код 0) |
| `load-fgpc100-realdry.txt`, `load-fgpc100-real.txt`, `status-after-fgpc100-load.txt` | Загрузка payload-fgpc100 в реестр (код 0), status после записи |
| `verify-after-fgpc100-reboot.txt`, `status-after-fgpc100-reboot.txt`, `ssdiag-after-fgpc100-reboot.txt`, `nvidia-smi-after-fgpc100-reboot.txt` | Проверка после перезагрузки 13:18:45: `override-active` для `05baa16f…`, Max Clocks 1635 МГц, Quadro/SS/GFX живы |
| `fgpc100-bench-fp.txt`, `fgpc100-runs/`, `fgpc100-telemetry.csv`, `fgpc100-cyberpunk.log`, `fgpc100-summary.txt` | Этап 2 PASS: FP32 11.472 TFLOPS, FP64 0.196, Cyberpunk медиана 54.077 fps (+5,63 %), SM 1635 МГц, power_max 132.9 Вт, temp_max 56 °C, throttle 0x1 idle |
| `load-fgpc200-dryrun.txt`, `load-fgpc200-real.txt`, `status-after-fgpc200-load.txt` | Этап 3A: подготовка и запись payload-fgpc200 в реестр |
| `verify-after-fgpc200-reboot.txt`, `status-after-fgpc200-reboot.txt`, `ssdiag-after-fgpc200-reboot.txt`, `nvidia-smi-after-fgpc200-reboot.txt` | После перезагрузки 13:34:17: `override-active` для `a95788e1…`, Max Clocks **1740 МГц**, Quadro/SS/GFX живы |
| `fgpc200-bench-fp.txt`, `fgpc200-runs/`, `fgpc200-telemetry.csv`, `fgpc200-cyberpunk-*.log`, `fgpc200-summary.txt` | Этап 3A: FP32 12.203 TFLOPS, 5 прогонов Cyberpunk медиана 56.670 fps (+10,69 %), но **2 из 5 завершились `0xC0000409`** → по критерию стабильности FAIL, не принято |
| `rollback-to-fgpc100.txt`, `status-after-rollback-to-fgpc100.txt` | Откат в реестре на `payload-fgpc100.bin` (05baa16f…); отменён владельцем — окно crash после завершённого бенчмарка не считается сбоем |
| `run_cyberpunk.ps1` | Бенчмарк-раннер с автоматическим закрытием окна crash (`Close-CrashWindows`: `REDEngineErrorReporter`, `ErrorReportManager`, `CrashReporter`, `WerFault`; строки `CRASHWIN ...`) |
| `load-fgpc300-dryrun.txt`, `load-fgpc300-real.txt`, `status-after-fgpc300-load.txt` | Этап 3B: запись `payload-fgpc300.bin` (`factory_gpc_offset_mhz=300`, sha256 `a75b78c7…`) в реестр |
| `verify-after-fgpc300-reboot.txt`, `status-after-fgpc300-reboot.txt`, `ssdiag-after-fgpc300-reboot.txt`, `nvidia-smi-after-fgpc300-reboot.txt`, `verify-release101-fgpc300.utf8.txt` | После перезагрузки 14:13:09: `override-active`, Max Clocks **1845 МГц**, свежий EFI-лог PASS (4833 мс) |
| `fgpc300-bench-fp.txt`, `fgpc300-runs/`, `fgpc300-telemetry.csv`, `fgpc300d-telemetry.csv`, `fgpc300b-run.log`, `fgpc300d-run.log`, `fgpc300-summary.txt` | Этап 3B PASS: FP32 12.943 TFLOPS, 4 прогона Cyberpunk медиана 58.965 fps (+15,18 %), 1845 МГц, power_max 139.52 Вт, temp_max 57 °C |
| `run_cyberpunk_fast.ps1` | Раннер без `Start-Process -Wait`: опрашивает и убивает `CrashReporter`/`REDEngineErrorReporter` каждые 250 мс, логирует `CRASHWIN ...`, не зависает на окне crash |
| `load-fgpc400-dryrun.txt`, `load-fgpc400-real.txt`, `status-after-fgpc400-load.txt` | Этап 3C: запись `payload-fgpc400.bin` (`factory_gpc_offset_mhz=400`, sha256 `094784d0…`) в реестр |
| `verify-after-fgpc400-reboot.txt`, `status-after-fgpc400-reboot.txt`, `ssdiag-after-fgpc400-reboot.txt`, `nvidia-smi-after-fgpc400-reboot.txt` | После перезагрузки 14:29:56: `override-active`, Max Clocks **1935 МГц**, Quadro/SS/GFX живы |
| `fgpc400-bench-fp.txt`, `fgpc400-telemetry.csv`, `fgpc400-run.log`, `fgpc400-summary.txt` | Этап 3C **FAIL**: FP32 13.563 TFLOPS, но все 3 попытки Cyberpunk упали во время бенчмарка (exit `0x80000003`, каталоги пустые); `REDEngineErrorReporter` убит 3/3; +400 нестабилен |
| `load-fgpc350-dryrun.txt`, `load-fgpc350-real.txt`, `status-after-fgpc350-load.txt` | Промежуточный этап: запись `payload-fgpc350.bin` (`factory_gpc_offset_mhz=350`, sha256 `7fd6af70…`) в реестр |
| `verify-after-fgpc350-reboot.txt`, `status-after-fgpc350-reboot.txt`, `ssdiag-after-fgpc350-reboot.txt`, `nvidia-smi-after-fgpc350-reboot.txt`, `verify-release101-fgpc350.utf8.txt` | После перезагрузки 15:02:11: `override-active`, Max Clocks **1890 МГц**, свежий EFI-лог PASS (4826 мс) |
| `fgpc350-bench-fp.txt`, `fgpc350-runs/`, `fgpc350-telemetry.csv`, `fgpc350-run.log`, `fgpc350-summary.txt` | **+350 PASS**: FP32 13.256 TFLOPS, 3 прогона Cyberpunk медиана **59.830 fps** (+16,87 % к baseline), 1890 МГц, 140.88 Вт, 57 °C; `REDEngineErrorReporter` убит 3/3 автоматически |
| `read_voltage.py` / `sample_telemetry_voltage.py` | NVAPI `0x465F9BCF`: чтение текущего напряжения ядра (мкВ, смещение `0x28` в 76-байтной структуре) и семплер NVAPI+`nvidia-smi` в CSV |
| `validate-voltage.ps1` + `voltage-validate-benchfp.csv` | Валидация канала напряжения: 5× `bench_fp` под семплером (idle 668.75 мВ; 1890 МГц — 868.75 мВ, 96/96) |
| `voltage-fgpc350-summary.txt`, `voltage-fgpc350-sampler.csv`, `voltage-fgpc350-telemetry.csv`, `voltage-fgpc350-run/` | Первый замер напряжения в Cyberpunk (1 прогон, exit 0): 862.5–875.0 мВ на 1890 МГц |
| `voltage-cyberpunk-twice.ps1`, `voltage-fgpc350b-summary.txt`, `voltage-fgpc350b-sampler.csv`, `voltage-fgpc350b-telemetry.csv`, `voltage-fgpc350b-runs/` | Ещё 2 прогона с тем же семплером (58.511 / 58.780 fps): напряжение то же, power max 140.01 Вт, 57 °C |
| `voltage-cyberpunk-once.ps1` | Обёртка первого замера (семплер + `run_cyberpunk_fast.ps1 -Count 1`) |
| `SHA256SUMS.txt` | Контрольные суммы файлов этого каталога |

## Ключевые значения стокового VBIOS (`94.04.5D.00.07`)

- `power_max_w = 220`, `power_default_w = 220`, `power_min_w = 100` (Вт)
- `nvvdd_rel_fixed_mv = 925`, `nvvdd_vmin_mv = 611`, `nvvdd_alt_fixed_mv = 1100`
- `nvvdd_output_ocp_max_ma = 270000`, `nvvdd_output_ocp_rated_ma = 243000`
- `factory_gpc_offset_mhz = 0` (диапазон −500…+500) — первый кандидат
- `gpc_curve_offset_mhz = 0` (диапазон −500…+500) — второй кандидат
- `factory_memory_offset_mhz = 0` (диапазон −5000…+5000)
- `gpc_offset_max_mhz / min = +1000 / −1000`
- `memory_offset_max_mhz / min = +6000 / −2000`
- вентиляторы: 2 канала, 45 °C/24 %, 60 °C/54 %, 70 °C/100 %
- `max_operating_temp_c = 93`

`nvbios` честно помечает, что runtime-применение этих полей не проверено:
`runtime.applied = unknown`, `persistence = unknown`,
`runtime_validation.new_edit_hardware_tested = false`.
