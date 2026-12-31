# План: VBIOS override на CMP 70HX (пункт 2 глобального поиска)

Дата: **2026-12-31**. Основание:
[`NEW-PROJECTS-GLOBAL-SEARCH-2026-12-31.md`](NEW-PROJECTS-GLOBAL-SEARCH-2026-12-31.md)
§2, [`PERFORMANCE-LEVERS-2026-12.md`](PERFORMANCE-LEVERS-2026-12.md) §2.3.
Статус: **выполнение начато 2026-12-31**:
- read-only разведка и dry-run выполнены (§2);
- baseline измерен в текущей загрузке (functional state как у релиза 1.0.1):
  Cyberpunk 3 прогона — медиана **51.195 fps**, minFps медиана 41.849,
  `sm_max=1545 МГц`, `power_max=129.42 Вт`, `temp_max=56 °C`;
  `bench_fp`: FP32 10.841 / FP64 0.185 TFLOPS; подробности —
  [`../out/vbios-override-2026-12-31/baseline-summary.txt`](../out/vbios-override-2026-12-31/baseline-summary.txt);
- этап 1: стоковый relocated payload (`payload-stock.bin`, sha256 `7cfea3ba…`)
  записан в реестр (`vbios-loader load`, код 0); после перезагрузки 13:12:21
  проверено: `verify` = **override-active**
  («The driver is using the stored override (verified byte by byte)»),
  `running VBIOS 473088 bytes sha256 7cfea3ba…`; свежий журнал релиза 1.0.1
  `out/esp-log-release101-vbios-stock.txt` прошёл `verify-log.ps1` (код 0,
  `TIME final` 4828 мс, `QDRV SET`, 2/2 маски, `GFX_SPEED_SELECT=4`);
  `bench_fp` 10.839/0.185 TFLOPS; Cyberpunk `51.765 fps` против baseline
  медианы `51.195` — поведение не изменилось. **Этап 1 PASS.**
- этап 2: подготовленный `payload-fgpc100.bin` (`factory_gpc_offset_mhz=100`,
  473088 байт, sha256 `05baa16f…`) записан в реестр 2026-12-31 13:18
  (резервная копия ключа — `reg-0002-before-fgpc100.reg`), после перезагрузки
  13:18:45 — **PASS**:
  - `vbios-loader verify --gpu 0`: `override-active`, running VBIOS =
    `05baa16f…`;
  - `nvidia-smi` Max Clocks: **1635 МГц** (было 1545, +90 МГц);
  - `bench_fp`: FP32 **11.472** TFLOPS (было 10.841, +5,82 %),
    FP64 0.196, D2D 247.5 ГБ/с;
  - Cyberpunk 3 прогона: 54.077 / 53.822 / 54.105 → медиана **54.077 fps**
    (+5,63 % к свежему baseline 51.195; +3,88 % к историческому R0 52.056),
    minFps медиана 44.382 (+6,05 %), 1 % low 41.615 (+7,58 %);
  - телеметрия: `sm_max=1635`, `power_max=132.9 Вт`, `temp_max=56 °C`,
    throttle только `0x1` (idle).
  Подробности: [`../out/vbios-override-2026-12-31/fgpc100-summary.txt`](../out/vbios-override-2026-12-31/fgpc100-summary.txt).
- этап 3A: `payload-fgpc200.bin` (`factory_gpc_offset_mhz=200`, 473088 байт,
  sha256 `a95788e1…`) записан в реестр 2026-12-31 13:32
  (`reg-0002-before-fgpc200.reg`).
- этап 3A аппаратный результат (перезагрузка 13:34:17): **по производительности
  лучше, но по стабильности FAIL и откатан**:
  - `verify`: override-active для `a95788e1…`; `ssdiag` — Quadro/SS/GFX живы;
  - `nvidia-smi` Max Clocks: **1740 МГц** (+195 к стоку, +105 к +100);
  - `bench_fp`: FP32 **12.203 TFLOPS** (+12,56 % к стоку), FP64 0.209,
    D2D 249.4 ГБ/с;
  - Cyberpunk 5 валидных прогонов: 56.548 / 56.721 / 56.677 / 56.670 / 56.580
    → медиана **56.670 fps** (+10,69 % к baseline 51.195), minFps медиана
    46.345 (+10,74 %), 1 % low 43.67 (+12,89 %); power_max 137.5 Вт,
    temp_max 57 °C, throttle только `0x1` (idle);
  - **НО: 2 из 5 процессов завершились кодом `-1073740791` = `0xC0000409`
    (STATUS_STACK_BUFFER_OVERRUN) после записи summary.json** (в прогонах
    13:37:08 и 13:47:54), в то время как при стоке/stock override/+100 все
    прогоны (3+1+3) завершались кодом 0. По критерию FAIL плана («ошибки →
    откат») +200 не принят как стабильный;
  - выполнен откат в реестре на `payload-fgpc100.bin` (sha256 `05baa16f…`),
    `status` подтверждает; **требуется перезагрузка** для возврата к
    проверенному +100. Подробности:
    [`../out/vbios-override-2026-12-31/fgpc200-summary.txt`](../out/vbios-override-2026-12-31/fgpc200-summary.txt).
- **Уточнение владельца (2026-12-31 14:05 MSK):** окно crash/REDEngineErrorReporter и
  код `0xC0000409` **после завершения бенчмарка** (summary.json и frames.csv
  записаны полностью) **не считать сбоем** — такие окна изредка были и в прежних
  экспериментах. Агент обязан после каждого теста проверять наличие такого окна и
  закрывать его сам; в
  [`../out/vbios-override-2026-12-31/run_cyberpunk.ps1`](../out/vbios-override-2026-12-31/run_cyberpunk.ps1)
  добавлена функция `Close-CrashWindows` (ловит `REDEngineErrorReporter`,
  `ErrorReportManager`, `CrashReporter`, `WerFault` и окна с заголовком
  Cyberpunk/Error Report, пишет `CRASHWIN ...` в лог, закрывает
  `CloseMainWindow` + `Stop-Process -Force`). Результаты +200 признаны
  успешными (56.670 fps медиана); откат на +100 отменён.
- **Этап 3B (+300) подготовлен:** `vbios-fgpc300.rom` (`factory_gpc_offset_mhz=300`,
  SHA-256 `a47f2f93…`) → `payload-fgpc300.bin` (473088 байт, SHA-256
  `a75b78c7…`) записан в реестр 2026-12-31 14:07 (`load-fgpc300-real.txt`,
  `status-after-fgpc300-load.txt`; бэкап `reg-0002-before-fgpc300.reg`).
- **Этап 3B (+300) аппаратный результат (перезагрузка 14:13:09): PASS.**
  - `verify`: `override-active`, running VBIOS `a75b78c7…`;
  - `nvidia-smi` Max Clocks: **1845 МГц** (сток 1545, +100 → 1635,
    +200 → 1740);
  - `bench_fp`: FP32 **12.943 TFLOPS** (+19,4 % к стоку 10.841),
    FP64 0.221, D2D 251.2 ГБ/с;
  - Cyberpunk 4 валидных прогона: 59.023 / 59.049 / 58.808 / 58.907 →
    медиана **58.965 fps** (+15,18 % к baseline 51.195; +9,04 % к +100;
    +13,27 % к историческому R0 52.056), медиана minFps 48.078 (+14,89 %),
    медиана 1 % low 45.098 (+16,58 %);
  - телеметрия: `sm_max=1845`, `power_max=139.52 Вт`, `temp_max=57 °C`,
    throttle только `0x1` (idle);
  - свежий ESP-лог загрузки: `out/esp-log-release101-fgpc300.txt`,
    `verify-log.ps1` код 0 (4833 мс);
  - **автоматическое закрытие crash-окна:** в прогоне
    `benchmark_2026-12-31_14-25-19` появился `CrashReporter.exe`; новый
    `run_cyberpunk_fast.ps1` обнаружил и убил его в цикле опроса
    (`crash_seen=True`, после этого процессов crash не осталось). В первом
    прогоне скрипта строки `CRASHWIN` были потеряны из-за захвата вывода
    функции; это исправлено (`Clear-Crash` пишет в stdout, счётчик в
    `$script:lastCrashKilled`).
  - Подробности:
    [`../out/vbios-override-2026-12-31/fgpc300-summary.txt`](../out/vbios-override-2026-12-31/fgpc300-summary.txt).
- **Этап 3C (+400) подготовлен:** `vbios-fgpc400.rom` (`factory_gpc_offset_mhz=400`,
  SHA-256 `e60719b7…`) → `payload-fgpc400.bin` (473088 байт, SHA-256
  `094784d0…`) записан в реестр 2026-12-31 14:31 (`load-fgpc400-real.txt`,
  `status-after-fgpc400-load.txt`; бэкап `reg-0002-before-fgpc400.reg`).
- **Этап 3C (+400) аппаратный результат (перезагрузка 14:29:56): FAIL, откатан.**
  - `verify`: `override-active`, running VBIOS `094784d0…`;
    `nvidia-smi` Max Clocks: **1935 МГц**; `bench_fp`: FP32 **13.563 TFLOPS**,
    FP64 0.232, D2D 252.3 ГБ/с; `ssdiag` — Quadro/SS/GFX живы;
  - 3 попытки Cyberpunk через `run_cyberpunk_fast.ps1`: **все 3 упали во время
    бенчмарка** — exit `-2147483645` (`0x80000003`), `REDEngineErrorReporter`
    обнаружен и убит во всех 3 (PID 6836 / 14584 / 14264), каталоги
    `benchmark_2026-12-31_14-32-08`, `..._14-33-26`, `..._14-33-55` **пустые**
    (нет `summary.json`/`frames.csv`);
  - телеметрия (244 сэмпла): `sm_max=1935`, `power_max=142.35 Вт`,
    `temp_max=56 °C`, throttle только `0x1` (idle);
  - автоматическое закрытие crash-окна сработало 3/3 (`remaining=0`, процессов
    crash после прогона нет);
  - **вывод: +400 нестабилен**, это настоящий сбой во время теста, а не
    пост-бенчмарк окно. Максимальный стабильный режим — **+300** (1845 МГц,
    медиана 58.965 fps, +15,18 % к baseline);
  - в реестр записан обратно `payload-fgpc300.bin` (`a75b78c7…`), бэкап
    `reg-0002-before-rollback-from-fgpc400.reg`; **требуется перезагрузка**
    для восстановления +300 (текущая загрузка несёт +400). Подробности:
    [`../out/vbios-override-2026-12-31/fgpc400-summary.txt`](../out/vbios-override-2026-12-31/fgpc400-summary.txt).
- **Промежуточная ступень +350 по запросу владельца (2026-12-31): PASS.**
  `vbios-fgpc350.rom` (`factory_gpc_offset_mhz=350`, 557056 байт, SHA-256
  `7ef4b755c1519de57bb75cae4447d3183e73879c689a42cd8c01675903501ba4`) →
  `payload-fgpc350.bin` (473088 байт, SHA-256
  `7fd6af705f335a7f82fa5b57b8198b37b3afac371d4b03e38d562dc6c03c9be9`);
  `nvbios verify` `ok=true`, `integrity.valid=true`;
  `vbios-loader load` код 0, `status` показывает override `7fd6af70…`;
  бэкап ключа `reg-0002-before-fgpc350.reg`.
  - После перезагрузки 15:02:11: `verify` = **override-active**
    (`7fd6af70…`), `nvidia-smi` Max Clocks = **1890 МГц**,
    `bench_fp`: FP32 **13.256 TFLOPS**, FP64 0.227, D2D 251.6 ГБ/с;
  - Cyberpunk 3 прогона (`run_cyberpunk_fast.ps1`): 59.798 / 59.830 / 59.869
    → медиана **59.830 fps** (+16,87 % к baseline 51.195; +1,47 % к +300;
    +14,92 % к историческому R0 52.056); медиана minFps 48.885, медиана
    1 % low 46.512;
  - телеметрия (541 сэмпл): `sm_max=1890`, `power_max=140.88 Вт`,
    `temp_max=57 °C`, throttle только `0x1` (idle);
  - все 3 прогона завершились с exit 0 и полными `summary.json`/`frames.csv`;
    `REDEngineErrorReporter` обнаружен и убит во всех 3 (PID 12284 / 13640 /
    13440, `remaining=0` после каждого), процессов crash после теста нет;
  - свежий ESP-лог: `out/esp-log-release101-fgpc350.txt`, `verify-log.ps1`
    код 0 (4826 мс);
  - **вывод: +350 PASS, максимум стабильного теперь +350 (1890 МГц,
    59.830 fps медиана, +16,87 % к baseline). +400 FAIL.** Подробности:
    [`../out/vbios-override-2026-12-31/fgpc350-summary.txt`](../out/vbios-override-2026-12-31/fgpc350-summary.txt).
- **Замер фактического напряжения на +350 (2026-12-31, по запросу владельца,
  после PASS выше):** `nvidia-smi` 616.92 вольтаж не отдаёт (`voltage.gpu` —
  невалидное поле, `-q -d VOLTAGE` пуст), в `nvml.dll` нет
  `nvmlDeviceGetVoltage`, GPU-Z 2.71 с `-log` файл лога не создал. Рабочий
  канал — недокументированный NVAPI-вызов `0x465F9BCF` (как `get_voltage`
  в LACT): структура 76 байт, текущее напряжение ядра в мкВ по смещению
  `0x28`; ридер [`read_voltage.py`](../out/vbios-override-2026-12-31/read_voltage.py),
  семплер (NVAPI + `nvidia-smi`, 250 мс) —
  [`sample_telemetry_voltage.py`](../out/vbios-override-2026-12-31/sample_telemetry_voltage.py).
  Валидация на `bench_fp`: idle 420 МГц — 668.75 мВ, устойчивые 1890 МГц —
  868.75 мВ в 96/96 сэмплах. Затем 3 прогона Cyberpunk с семплером
  (1 + 2, [`voltage-cyberpunk-once.ps1`](../out/vbios-override-2026-12-31/voltage-cyberpunk-once.ps1),
  [`voltage-cyberpunk-twice.ps1`](../out/vbios-override-2026-12-31/voltage-cyberpunk-twice.ps1)):
  на 1890 МГц — **862.5–875.0 мВ** (медианы серий 868.75 и 862.5),
  power max 140.01 Вт, 57 °C, throttle только idle `0x1`; fps этих
  повторных прогонов 55.488 / 58.511 / 58.780 (медиана 58.511 — ниже
  этапной 59.830 при идентичных часах/мощности, как perf-заявление не
  используется). Вывод (предположение): фактический вольтаж верхнего бина
  на 50–62.5 мВ ниже потолка NVVDD REL 925 мВ, поэтому потолок REL на +350
  не связывает, а поднятие только REL вольтаж бина не изменит; для
  гипотетической стабилизации +400 нужен сдвиг VF-кривой. Подробности:
  [`../out/vbios-override-2026-12-31/voltage-fgpc350-summary.txt`](../out/vbios-override-2026-12-31/voltage-fgpc350-summary.txt),
  [`../out/vbios-override-2026-12-31/voltage-fgpc350b-summary.txt`](../out/vbios-override-2026-12-31/voltage-fgpc350b-summary.txt).

## 1. Цель и границы

**Цель:** проверить, можно ли через штатный registry-механизм NVIDIA
(`vbios` в драйверном ключе) поднять фактические частоты CMP 70HX и получить
устойчивый прирост производительности без прошивки SPI-флеша карты.

**Что это может дать (гипотеза, не факт):**
- изменение таблиц VBIOS, которые драйвер загружает на старте: `factory_gpc_offset_mhz`
  (диапазон ±500 МГц, сейчас 0), `gpc_curve_offset_mhz` (±500 МГц, сейчас 0),
  при необходимости — `factory_memory_offset_mhz` (±5000 МГц), таблицы мощности/вентиляторов;
- теоретически — работу GPU Boost выше текущего максимума 1545 МГц в пределах
  лимита 220 Вт, либо лучшее охлаждение/акустику;
- ярлык «пункт 2» из глобального поиска: **это не fuse-unlock**.

**Что это НЕ может дать (доказанные аппаратные границы, см.
`FULL-UNLOCK-RESEARCH-2026-12-31.md`):**
- 48 SM вместо 30 (OPT-фьюзы + `SECURE_FUSE_RESENSE_DISABLE 0x821058=1`);
- 4 МБ L2 вместо 2 МБ;
- NVENC/NVDEC;
- hardware RT/TTU (`OPT_SM_TTU_EN 0x820168=0`);
- PCIe Gen2/Gen3 (`OPT_PCIE_BOOT_GEN23_DISABLE=1` и др.);
- display (физически нет видеовыходов);
- NVJPG (нет в GA104 архитектурно).

**Не входит в этот план:** прошивка SPI/nvflash; повышение напряжения
(`nvvdd_rel_fixed_mv`, `nvvdd_vmin_mv`); повышение OCP (`nvvdd_output_ocp_*`)
в первых стадиях.

## 2. Выполненная read-only разведка (2026-12-31)

Все действующие инструменты и дампы лежат вне git в `C:\Temp\70hx-vbios`.
ROM и payload-бинарники в репозиторий не добавляются (AGENTS.md).
Копия сводки и JSON-выводов nvbios — в
[`../out/vbios-override-2026-12-31/`](../out/vbios-override-2026-12-31/).

### 2.1. Инструменты (скачаны, SHA-256 сверены с release `SHA256SUMS`)

| Инструмент | Версия / дата | Размер | SHA-256 |
|---|---|---:|---|
| `vbios-loader.exe` (`Panchovix/nvidia-windows-vbios-vix-loader`) | v0.5.1, 2026-12-18 | 611328 | `716e374974963ab858ad2db32d2468ea85609da81df113aa26269aaef3e27a38` |
| `nvbios.exe` (`Panchovix/nvidia-vbios-vix-editor`) | 0.1.54, 2026-12-20 | 9811968 | `a8ade8d9173e87ddb171493cf35db1997e4d81ed09c83ad69918296bd146d948` |

### 2.2. Дамп работающего VBIOS (только чтение, NVAPI)

- Метод: `dump_vbios.py` → `NvAPI_GPU_GetVbiosImage` (ID `0xFC13EE11`,
  `IMAGE_VER=0x00020010`, `IMAGE_SIZE=0xFA000`), два последовательных чтения
  совпали.
- Файл: `C:\Temp\70hx-vbios\vbios-stock.rom` (**вне git**).
- Размер: **557056 байт**.
- SHA-256: `642ce08408e5a00a266dac7f39eb91881cb22b73010621440646240309381c81`
- MD5: `44f9677c2b1c5589d5b39718e71000cf`
- Версия VBIOS: `94.04.5D.00.07`, PCI `10de:248a`.
- `nvbios inspect/verify`: `ok=true`, `format=pci-bit-npds-v3x`,
  `product=NVIDIA CMP 70HX`, `family=ampere`, `in_scope=true`, integrity
  valid (`image_checksums` 0/0/0/0), `duplicate_chain_count=1`,
  криптографическая подпись не проверяется (ожидаемо для отредактированного
  образа; не прошивать `nvflash`).

### 2.3. Текущие значения ключевых полей (`nvbios 0.1.54 inspect`)

| Поле | Сейчас | Допустимый диапазон (nvbios) | Комментарий |
|---|---:|---|---|
| `power_max_w` | 220 Вт | 220 … 2147483.647 | Поднять можно, но в игре карта ест ~129–135 Вт — сначала не трогаем |
| `power_default_w` | 220 Вт | 100 … 220 | При поднятии ceiling потребуется поднять и default |
| `power_min_w` | 100 Вт | 1 … 220 | Не трогаем |
| `nvvdd_rel_fixed_mv` | 925 мВ | 925 … 1100 | Не трогаем (напряжение) |
| `nvvdd_vmin_mv` | 611 мВ | 400 … 800 | Не трогаем |
| `nvvdd_output_ocp_max_ma` | 270000 мА | 243000 … 5000999 | Не трогаем |
| `nvvdd_output_ocp_rated_ma` | 243000 мА | 1 … 270000 | Не трогаем |
| `factory_gpc_offset_mhz` | 0 МГц | −500 … +500 | **Первый кандидат**: заводской OC-сдвиг GPC |
| `gpc_curve_offset_mhz` | 0 МГц | −500 … +500 | Второй кандидат (inferred, не трассирован в GSP-RM) |
| `factory_memory_offset_mhz` | 0 МГц | −5000 … +5000 | Позже, если понадобится память |
| `gpc_offset_max_mhz` / `min` | +1000 / −1000 | 0 … 32767 / −32768 … 0 | Уже максимум, не трогаем |
| `memory_offset_max_mhz` / `min` | +6000 / −2000 | 0 … 65534 / −65536 … 0 | Не трогаем |
| `dram_max_table_mhz` / `min` | 3000 / −1000 | — | Не трогаем |
| `fan_channels` | 2 | 1 … 2 | 2 вентилятора |
| Кривые вентиляторов 1/2 | 45 °C/24 %, 60 °C/54 %, 70 °C/100 % | — | Достаточно |
| `max_operating_temp_c` | 93 °C | 40 … 93 | Не трогаем |

Важно: `nvbios` честно помечает `runtime.applied=unknown`, `persistence=unknown`,
`writable=verified` — «offline encoded bytes only; firmware acceptance unknown».
`runtime_validation.new_edit_hardware_tested=false` для обеих пробных правок.
Ampere-путь загрузчика аппаратно проверялся upstream на RTX A2000 и RTX 3050
6GB Laptop (изменение power floor/ceiling), но **не на CMP 70HX и не на
изменении частот**; это первое, что мы проверяем.

### 2.4. Текущее состояние загрузчика (read-only)

`vbios-loader.exe status`:
```text
GPU 0: NVIDIA GeForce RTX 3070 Ti
  PCI 01:00.0, ID 10de:248a subsystem 248a10de, ampere
  driver 616.92 (32.0.16.1692)
  driver key: {4d36e968-e325-11ce-bfc1-08002be10318}\0002
  override: none
  EnableGpuFirmware: not set
```
`vbios-loader.exe verify --gpu 0`:
```text
running VBIOS (NvAPI): 557056 bytes, sha256 642ce08408e5a00a266dac7f39eb91881cb22b73010621440646240309381c81
stored override: none
```
Значит, драйвер 616.92 (>= 616.56) поддерживается загрузчиком, ключ карты —
`...\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0002`, override сейчас нет,
`EnableRuntimePowerManagement` и `EnableGpuFirmware` в ключе отсутствуют.

### 2.5. Пробные dry-run (ничего не записано)

Выполнены только `nvbios edit ... --dry-run` и `nvbios normalize` в
`C:\Temp\70hx-vbios`:

| Правка | SHA-256 результата | Изменено байт | Примечание |
|---|---|---:|---|
| `factory_gpc_offset_mhz=100` | `69a9da94c347146667ca343be6ec571f607784c01ad31c187cfb94975adc94fe` | 5 (4 байта значения + checksum `0x87FFF`) | Предпочтительный первый тест |
| `gpc_curve_offset_mhz=100` | `8f73cda999572add27c588d4e049399bb320c4ef2722834226cc5b2b04d70af2` | 11 (переписывает VFE-уравнение + checksum) | Только если первый не даст эффекта; помечен как inferred |

`normalize` стокового дампа в представление Ampere для загрузчика:
- `nvbios.exe normalize vbios-stock.rom payload-stock.bin --representation ampere-relocated-v1`
  → `ok=true`, 473088 байт, SHA-256
  `7cfea3ba506a2a2487e9f80f1b9c4e736bd386a08d52e62706b1b3877dbd6be5`.
- `vbios-loader.exe load payload-stock.bin --gpu 0 --dry-run` → `OK`, планирует
  `VixLoaderPreviousEnableGpuFirmware = absent`,
  `vbios = REG_BINARY 473088 bytes, sha256 7cfea3…`, «Dry run: nothing was
  written».

## 3. Общие правила безопасности

1. **Экран сейчас на Intel UHD 630**, CMP 70HX не управляет дисплеем. Если
   после загрузки драйвер NVIDIA не поднимется, Windows и консоль останутся
   доступны; восстановление — удалить `vbios` в реестре и перезагрузиться.
2. **Никаких записей в SPI-флеш.** Только registry override. `nvflash` не
   использовать.
3. **Перед каждой загрузкой override** делать `reg export` драйверного ключа
   `0002` в `C:\Temp\70hx-vbios\` (не в git).
4. **ROM и payload-бинарники не коммитить** (AGENTS.md: firmware/payload blobs
   и ROM-дампы запрещены). В репозиторий попадают только логи, команды,
   SHA-256/размеры и сводки.
5. **Fast Startup уже отключён** (по `powercfg /a`: «Быстрый запуск: Это
   действие отключено в текущей системной политике»). Применять через полный
   «Перезапуск» (Restart), не «Завершение работы».
6. **Не сочетать с экспериментальными EFI.** На ESP сейчас финальный релиз
   1.0.1 `3E1E2FB3…` (Quadro); для чистых замеров использовать его, а не
   `fullprobe`.
7. **Первый прогон — без изменения поведения** (стоковый образ), чтобы
   отделить «драйвер не принял override» от «правка не дала эффекта».
8. **Стоп-условия:** Code 43 / чёрный экран / зависание / Xid/TDR / артефакты /
   температура > 90 °C / троттлинг по питанию / рост power до 220 Вт в игре —
   немедленно откат (§5).
9. Все перезагрузки выполняет владелец; агент запускает проверки и снимает
   логи после загрузки.

## 4. Этапы выполнения

### Этап 0 — базовая загрузка релиза 1.0.1 (1 перезагрузка)

Текущая загрузка (с 10:09:54) — `unlock_fullprobe.efi`; на ESP уже установлен
релиз 1.0.1, но после переустановки машина ещё не перезагружалась.

1. **Пользователь:** перезагрузить машину.
2. **Агент:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File out\pull-log.ps1 -EspFile -Tag release101-vbios-baseline
   powershell -ExecutionPolicy Bypass -File out\verify-log.ps1 out\esp-log-release101-vbios-baseline.txt
   ```
   Ожидание: release 1.0.1, `QDRV SET`, `GFX_SPEED_SELECT=0x00000004 SET`,
   3× `WPR2 ESTABLISHED`, `TIME final` ~4.8 с, `verify-log` код 0.
3. Зафиксировать baseline:
   - `nvidia-smi -q -d CLOCK,POWER` → Max Clocks 1545 МГц, Power Limit 220 Вт;
   - 3 прогона Cyberpunk 2077 (1920×1080, High, RT off, DLSS off, vsync off),
     медиана average FPS и 1% low;
   - `pp512` (llama-bench, если доступно) или наш `bench_fp.exe` + `bench.py`;
   - `ssdiag 0.9.14` → `VERDICT [ampere]: UNLOCKED`, 30 SM.

   Критерий прохождения: `verify-log` код 0, 30 SM, `0x823808=0x03900888`,
   `0x823814=0x300`, `GFX_SPEED_SELECT=4`, `0x82381c/20` = `0x88888888/8`.

### Этап 1 — проверка самого механизма override стоковым образом (1 перезагрузка)

Ничего функционально не меняем: грузим relocated-копию стокового VBIOS.

```powershell
cd C:\Temp\70hx-vbios
reg export "HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0002" reg-0002-before-stock.reg /y
nvbios.exe normalize vbios-stock.rom payload-stock.bin --representation ampere-relocated-v1
vbios-loader.exe load payload-stock.bin --gpu 0 --dry-run
vbios-loader.exe load payload-stock.bin --gpu 0
```

- Ожидаемая строка `load`: запись `vbios` 473088 байт, SHA-256 `7cfea3…`,
  `VixLoaderPreviousEnableGpuFirmware = absent`; код 0.
- **Пользователь:** перезагрузить Windows.
- **Агент после загрузки:**
  ```powershell
  cd C:\Temp\70hx-vbios
  vbios-loader.exe verify --gpu 0
  vbios-loader.exe status
  ```
  Ожидание: `override-active` (driver is running the stored override), GPU
  0 — `10de:248a`, driver 616.92, Device Manager без Code 43.
- Проверить `nvidia-smi`, `bench_fp.exe`, `ssdiag` (30 SM, Quadro 0x300),
  один прогон Cyberpunk ≈ baseline.

**Критерии PASS этапа 1:** `verify` = `override-active`, нет Code 43/Xid/TDR,
30 SM, Quadro `0x300`, производительность в пределах шума от baseline.
Если `override-not-active` или драйвер не стартует — **этап 2 не начинать**,
удалить override и разбираться (возможно, CMP 70HX не принимает relocated
payload или конкретная версия драйвера 616.92 его не грузит).

**Рекомендуется также репетиция отката** (ещё 1 перезагрузка, можно совместить
с переходом к этапу 2 через `load` нового payload):
```powershell
cd C:\Temp\70hx-vbios
vbios-loader.exe unload --gpu 0
```
затем перезагрузка и:
```powershell
vbios-loader.exe verify --gpu 0
```
Ожидание: `no-override`, running VBIOS 557056 байт, sha256 `642ce084…`.

### Этап 2 — первая реальная правка: `factory_gpc_offset_mhz = +100`

Только одно поле; остальные (включая power/voltage/OCP) не меняются.

```powershell
cd C:\Temp\70hx-vbios
nvbios.exe edit vbios-stock.rom vbios-fgpc100.rom `
    --set factory_gpc_offset_mhz=100 `
    --expect-sha256 642ce08408e5a00a266dac7f39eb91881cb22b73010621440646240309381c81
nvbios.exe verify vbios-fgpc100.rom > verify-fgpc100.json
nvbios.exe normalize vbios-fgpc100.rom payload-fgpc100.bin --representation ampere-relocated-v1
vbios-loader.exe load payload-fgpc100.bin --gpu 0 --dry-run
reg export "HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0002" reg-0002-before-fgpc100.reg /y
vbios-loader.exe load payload-fgpc100.bin --gpu 0
```

Ожидание по разведке (ROM и payload уже подготовлены локально, но **не
загружены**):
- изменённый ROM `vbios-fgpc100.rom`: 557056 байт, SHA-256
  `69a9da94c347146667ca343be6ec571f607784c01ad31c187cfb94975adc94fe`,
  изменено 5 байт (4 байта значения + checksum `0x87FFF`);
- `nvbios verify vbios-fgpc100.rom` — `ok=true`, `integrity.valid=true`,
  архитектура Ampere, PCI `10de:248a`, product `NVIDIA CMP 70HX`;
- `payload-fgpc100.bin`: 473088 байт, SHA-256
  `05baa16f980883568aae1c2e3e51e06df0ecccccfaed5fe1e02e9d79423d91d0`;
- `vbios-loader.exe load payload-fgpc100.bin --gpu 0 --dry-run` — код 0,
  планирует `set vbios = REG_BINARY 473088 bytes, sha256 05baa16f…` и
  `VixLoaderPreviousEnableGpuFirmware = REG_SZ absent`, «Dry run: nothing was
  written».

- **Пользователь:** перезагрузить Windows.
- **Агент после загрузки:**
  ```powershell
  cd C:\Temp\70hx-vbios
  vbios-loader.exe verify --gpu 0
  vbios-loader.exe status
  nvidia-smi -q -d CLOCK,POWER
  ```
  Проверить:
  - `verify` = `override-active`;
  - `nvidia-smi` видит CMP 70HX, 30 SM, без Code 43;
  - под нагрузкой `clocks.current.sm` (и `clocks.max.sm`) выросли относительно
    1545 МГц, либо остались 1545 МГц (тогда фиксируем отрицательный результат
    именно для `factory_gpc_offset_mhz`);
  - питание под нагрузкой ≤ 220 Вт, температура < 90 °C, троттлинга нет.

  Затем прогнать:
  - `bench_fp.exe` (FP32/FP64, ожидаем рост пропорционально частоте);
  - `pp512` (llama-bench) — не хуже baseline;
  - 3× Cyberpunk 2077 (1920×1080, High, RT off, DLSS off, vsync off) +
    синхронная телеметрия `out/tools/measure-game.ps1` или аналог;
  - VRAM-тест (`memtest_vulkan`/`cuda_memtest`), 15-минутный CUDA soak;
  - `ssdiag` — `0x823808=0x03900888`, `0x823814=0x300`, 30 SM.

**Критерии PASS этапа 2:**
- `override-active`, нет Code 43/Xid/TDR, 30 SM;
- достижимая частота под нагрузкой > 1545 МГц (цель 1545 + 100 = 1645 МГц или
  эквивалент по throughput);
- медиана Cyberpunk ≥ +5 % к baseline (для R0 52.056 fps это ≥ 54.66 fps)
  **или** 1 % low ≥ +10 %;
- `pp512` без регрессии; питание ≤ 220 Вт; температура < 90 °C; throttle reasons
  пусты; VRAM-тест без ошибок.

**Критерии FAIL:**
- `verify` = `override-not-active` — payload отвергнут драйвером/прошивкой;
  откат;
- частота осталась 1545 МГц и FPS не вырос → отрицательный результат по этому
  полю (см. этап 3);
- артефакты/ошибки/перегрев/троттлинг → немедленный откат, не продолжать.

### Этап 3 — эскалация только при положительном/неопределённом результате

Выполняется по одному шагу, каждый — отдельная загрузка и полный набор
измерений; после любого FAIL — откат.

| Шаг | Правка | Когда | Условия/границы |
|---|---|---|---|
| 3A | `factory_gpc_offset_mhz = 200` | Этап 2 дал рост частоты и стабильность | Шаги по 100 МГц, максимум ±500; останов на первом FAIL |
| 3B | `gpc_curve_offset_mhz = +100` (вместо 3A, если `factory_gpc_offset_mhz` не дал эффекта) | Этап 2 отрицательный, но механизм override работает | Отдельный тест, т.к. поле inferred; ожидаемый output SHA `8f73cda9…` из dry-run |
| 3C | `factory_memory_offset_mhz = +500` | Только после успешного/стабильного core-этапа | Отдельный VRAM-тест; смотреть на 1 % low; не выше ±1000 без нужды |
| 3D | `power_max_w = 240`, `power_default_w = 240` | Только если `SW Power Cap` активен и power ≈ 220 Вт под нагрузкой | Требует отдельного решения владельца; риск VRM/БП; в играх сейчас ~129–135 Вт, поэтому сначала не применяется |

**Не делать в рамках этого плана:**
- поднимать `nvvdd_rel_fixed_mv`, `nvvdd_vmin_mv`, хоть они и редактируемы;
- поднимать `nvvdd_output_ocp_*`;
- менять `fan_zero_rpm`/кривые без необходимости;
- прошивать образ через `nvflash`;
- пытаться через VBIOS получить SM/RT/media/Gen2 — не работает по fuse-стене.

## 5. Откат (rollback)

Штатный откат:
```powershell
cd C:\Temp\70hx-vbios
vbios-loader.exe unload --gpu 0
vbios-loader.exe status
```
Затем **перезагрузить Windows** (загрузчик не перезапускает GPU сам) и:
```powershell
vbios-loader.exe verify --gpu 0
```
Ожидание: `no-override`, `running VBIOS (NvAPI): 557056 bytes, sha256
642ce084…`.

Если Windows не грузит драйвер (Code 43/чёрный экран на dGPU, но экран на
iGPU остаётся):
1. Загрузиться в Safe Mode (Shift+Restart → Troubleshoot → Advanced options →
   Startup Settings → 4).
2. `vbios-loader.exe unload --gpu 0` в повышенной PowerShell **или** в regedit
   удалить значение `vbios` в ключе
   `HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0002`
   (если есть `VixLoaderPreviousEnableGpuFirmware`, начинающийся с `hex(`,
   следовать инструкции загрузчика: удалить оба значения и при необходимости
   удалить `EnableGpuFirmware`).
3. Перезагрузиться в обычный режим, проверить `vbios-loader.exe status` →
   `override: none`.

Резервные копии: `reg-0002-before-stock.reg`,
`reg-0002-before-fgpc100.reg` (в `C:\Temp\70hx-vbios`); BCD не меняется;
ESP-бинарник 1.0.1 `3E1E2FB3…` не меняется.

## 6. Что сохранять как доказательства

В `out/vbios-override-2026-12-31/` (без ROM/payload-бинарников):
- вывод `vbios-loader status` / `verify` до и после каждой загрузки;
- вывод `nvidia-smi -q -d CLOCK,POWER` и телеметрии во время игры/CUDA;
- `nvbios inspect/verify` (полный JSON — сейчас уже сохранён
  `nvbios-stock-inspect.json`, 686703 байта);
- SHA-256/SHA-256 ROM и payload (значения, не сами файлы), команды `nvbios
  edit/normalize`, код возврата;
- результаты 3× Cyberpunk, `pp512`, VRAM-тест, `verify-log.ps1` свежего
  release-лога;
- итоговую таблицу PASS/FAIL и решение (оставить override или откатить).

## 7. Оценка количества перезагрузок и решений владельца

- Минимум для первого вывода: 1 перезагрузка на baseline 1.0.1 + 1 на stock
  override + 1 на `factory_gpc_offset_mhz=100` = **3 перезагрузки** (плюс
  по желанию 1 на репетицию `unload`).
- Каждый следующий шаг +100 МГц — ещё 1 перезагрузка.
- Решения владельца перед стартом:
  1. Согласовать запись `vbios` override в реестр (не SPI) и одну/несколько
     перезагрузок;
  2. Согласовать пробный предел +100 МГц (без изменения напряжения, OCP и
     power limit);
  3. Нужен ли прирост именно в играх (Cyberpunk) или также в compute
     (`pp512`).
- Ожидаемый итог: либо измеримый рост частоты/FPS в пределах 220 Вт, либо
  отрицательный результат по выбранному полю (тогда откат и запись в docs).
