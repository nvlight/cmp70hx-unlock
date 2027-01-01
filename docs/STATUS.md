# Технический статус CMP 70HX Unlock

Актуально на 2026-12-31. Это каноническая техническая сводка; подробная
хронология сохранена в [`history/`](history/README.md). Полное исследование
оставшихся путей и живые измерения 2026-12-31:
[`FULL-UNLOCK-RESEARCH-2026-12-31.md`](FULL-UNLOCK-RESEARCH-2026-12-31.md).

## Что работает

| Область | Результат | Проверка |
|---|---|---|
| Compute | потолок issue-rate 1/32 снят, `pp512` ×11,25 | llama-bench, повторные прогоны |
| Render | `GFX_SPEED_SELECT=0x4`, Cyberpunk 2077 50 fps / 135 Вт | игровой бенчмарк и аппаратные логи |
| Quadro-фичи | `0x823808=0x03900888`, `FEAT_READOUT_0=0x300` (live 2026-12-31; в релизе 1.0.1/1.0.2) | ssdiag readback, OpenGL A/B (`QUADRO-BENCH.md`) |
| FP64 | 0,185 TFLOPS (кремниевый тракт 1:64) | `out/research-2026-12-31/bench-fp-output.txt` |
| Частота | 1545 МГц сток; **1890 МГц** с registry VBIOS override (`factory_gpc_offset_mhz=350`), без троттлинга | NVML/HWiNFO, `bench_fp` |
| VBIOS override | +350 МГц: Cyberpunk 2077 **59,830 fps** медиана (+16,87 %), 140,88 Вт / 57 °C; напряжение на 1890 МГц измерено **862,5–875,0 мВ** (ниже потолка REL 925 мВ); **не fuse-unlock**; +400 МГц — FAIL | `vbios-loader verify`, `out/vbios-override-2026-12-31/` |
| Память | 8 ГБ, 256 бит, около 608 ГБ/с | CUDA properties и бенчмарки |
| PCIe | Gen1 x16 (перепайка владельца 2026-12-30); Gen2 software закрыт | `nvidia-smi` / NVML `pcie.link.*` |
| Запуск | около 4,9 с вместо 218,1 с | `TIME ... final` и внешний замер |

Анлок выполняется UEFI-приложением до Windows. Через защищённую загрузку SEC2
открываются WPR2/PLM, затем выставляются SS0/SS1 и две необходимые render-маски.
После FLR управление возвращается прошивке, и Windows загружается без POST.

## Границы результата

- Карта сообщает 30 SM / 3840 CUDA cores; анлок это число не меняет.
- Read-only аппаратный снимок `grtopo-r0` объясняет эти 30 SM без остатка:
  GA104 сообщает 6 GPC по 4 TPC, но OTP disable-маска отключает GPC0/GPC1, а
  в GPC2 отключён один TPC. В GPC2..5 остаются `3+4+4+4=15` TPC, по 2 SM на
  TPC — ровно 30 SM. `gpc_defective=0`, но это не доказывает исправность
  отключённых блоков.
- В том же снимке `CTRL_OPT_GPC=0`, все шесть `CTRL_TPC=0`, все шесть
  `RECONF=0`, а PRE и POST совпадают. Значит, доступной дополнительной
  software/reconfiguration-маски для очистки не найдено и UEFI-анлок не
  меняет физическую GR-топологию.
- Native Linux RM на NVIDIA 580.178.04 подтвердил `gpcMask=0x3C`,
  `physGfxGpcMask=0x3C`, `numGfxTpc=15`, TPC masks `0,0,E,F,F,F` и глобальный
  порядок `15 TPC / 30 SM`. Следовательно, все физически активные TPC уже
  входят в graphics: скрытой дополнительной RM/GSP GFX-маски нет.
- `FEAT_READOUT_0` bit 8 не является доказанным признаком PGRAPH: он равен нулю
  и на полноценно работающей RTX 3090. По нему нельзя называть GR «частичным».
- Раздельно проверяются: доступность D3D/Vulkan/CUDA API, полнота и скорость
  доступного 30-SM GR, физическая топология и отдельные RT/media-возможности.
  Работа API не доказывает наличие отключённых SM/L2/RT/NVENC/NVDEC.
- Для игр нужен драйвер с разрешённым render-путём для CMP, например
  `dartraiden/NVIDIA-patcher`.
- Три CPU-side GR-изменения из Linux 610.43.02 семантически перенесены в
  fail-closed эксперимент для Windows 616.92; методика и границы описаны в
  [`GR-DRIVER-PATCH.md`](GR-DRIVER-PATCH.md). R1–R3 загрузились без Code 43, но
  не изменили возможности или игровой результат: R3 дал 52,057 fps против
  R0=52,056 fps. Эти изменения дублируют действующий Windows render-патч и не
  требуются пользователю.
- Анлок волатилен: после POST его нужно выполнить снова. Единственный путь —
  boot-запись «CMP 70HX Unlock» на ESP системного диска
  (`out\install-esp.ps1`): выбирается из Boot Menu BIOS (F8 на целевой плате,
  F12 на AMI) либо стоит первой в BootOrder и выполняется автоматически при
  каждом включении; лог — предвыделенный `70HXLOG.DAT` своим FAT-писателем.
  Это обычная firmware boot-запись на ESP, а не перепрошивка BIOS.
  ESP-запуск 2026-12-16: одиночный прогон 4774 мс, ESP-лог записан sink'ом
  и прошёл `verify-log.ps1` (код 0) — путь принят по железу; двойной прогон
  и отказ sink'а закрыты (см. `KNOWN-ISSUES.md` §52). Эталоном в скриптах
  остаётся сборка `3C076AF7…` до отдельного решения о смене REF; доказанная
  ESP-сборка `38E954E1…` ставится с `-AllowNewBuild`.
  Снятие и проверку журнала выполняет только агент; пользователь делает
  только перезагрузку.
- Поддерживается только CMP 70HX GA104 8 ГБ, PCI ID `10de:248a`.
- **Уточнение 2026-12-31 (живые измерения и аппаратный прогон):**
  - Quadro feature-tier override применён вживую (`0x823808=0x03900888`,
    `0x823814=0x300`), подтверждён OpenGL-прогоном; комбинированный
    `unlock_fullprobe.efi` (`74039352B4EFF4CC906639E14F0BB256`, 718848 байт)
    загружен на железе 2026-12-31 и прошёл `verify-log.ps1` (код 0, 7936 мс,
    `out/esp-log-fullprobe-r0.txt`): `QDRV SET`, `READOUT_0=0x300`,
    `MEDIAPROBE` NVENC/NVDEC = `UNCHANGED`,
    `RBPROBE VERDICT REJECT no_bar1_rebar_capability`, `GRTOPO PRE==POST`.
    На ESP установлен релиз 1.0.1/1.0.2 (тот же бинарник `3E1E2FB3…`,
    Quadro); свежие логи загрузок после переустановки сняты и прошли
    `verify-log.ps1` (код 0): `esp-log-release101-vbios-stock.txt` (4828 мс),
    `esp-log-release101-fgpc100.txt` (4834 мс),
    `esp-log-release101-fgpc200.txt` (4823 мс),
    `esp-log-release101-fgpc300.txt` (4833 мс),
    `esp-log-release101-fgpc350.txt` (4826 мс).
  - Аппаратные RT-ядра **не подтверждены и не включены**:
    `OPT_SM_TTU_EN (0x00820168)=0`, запись `0x820168←1` отброшена; после
    Quadro override остаются `d3d12_raytracing_tier=10` (DXR 1.0,
    программный fallback) и отсутствие `VK_KHR_ray_query`. Cyberpunk RT Medium
    8,75 fps доказывает лишь работоспособность DXR 1.0-пути, а не RT-ядер.
  - Media-банк OPT-теней (`0x820378`/`0x820414`) измерен `MEDIA_PROBE`:
    V67-запись отброшена (`UNCHANGED`), в Windows значения те же.
    Аппаратный NVJPG на GA104 отсутствует архитектурно (`nvjpeg` HW engines=0,
    `NVJPEG_BACKEND_HARDWARE` → `ARCH_MISMATCH`).
  - ReBAR: в конфиге устройства нет extended capability `0x15`; BAR1 64 МиБ;
    prefetch-окно root port 2 ГиБ; `RBPROBE` подтвердил
    `REJECT no_bar1_rebar_capability`.
  - `nvmlDeviceGetGpcClkMinMaxVfOffset` на Windows 616.92 — `NOT_SUPPORTED`;
    MSI Afterburner установлен со стоковым профилем, разгон не применялся.
  - Registry VBIOS override (`Panchovix/nvidia-windows-vbios-vix-loader` +
    `nvbios.exe`, без прошивки SPI) проверен на CMP 70HX: поле
    `factory_gpc_offset_mhz` поднимает Max Clocks 1545 → 1635 (+100) →
    1740 (+200) → 1845 (+300) → **1890 МГц (+350)**; медиана Cyberpunk 2077
    51.195 → 54.077 → 56.670 → 58.965 → **59.830 fps** (+16,87 % к baseline
    при 140,9 Вт / 57 °C, throttle только idle `0x1`). Это **не fuse-unlock**
    (SM/L2/media/RT/Gen2 не меняются), а performance-рычаг. **+400 МГц —
    FAIL:** Max Clocks 1935 МГц, но все 3 попытки Cyberpunk упали во время
    бенчмарка (`0x80000003`, каталоги пустые без `summary.json`), поэтому
    максимум стабильного — **+350 (1890 МГц)**. Фактическое напряжение на
    1890 МГц измерено 2026-12-31 NVAPI-вызовом `0x465F9BCF` (`nvidia-smi`
    вольтаж не отдаёт): **862.5–875.0 мВ** под нагрузкой Cyberpunk — на
    50–62.5 мВ ниже потолка NVVDD REL 925 мВ, то есть потолок REL на +350
    не связывает; повторные прогоны с семплером дали медиану 58.511 fps при
    тех же часах/мощности. План и все
    артефакты: [`PLAN-VBIOS-OVERRIDE-2026-12-31.md`](PLAN-VBIOS-OVERRIDE-2026-12-31.md),
    [`../out/vbios-override-2026-12-31/`](../out/vbios-override-2026-12-31/README.md).
    Установщик оформлен отдельным комплектом в проекте:
    [`VBIOS-OVERRIDE.md`](VBIOS-OVERRIDE.md) (`tools/vbios-override/`;
    tracked только текст запуска, payload/loader — локальное рабочее дерево).
    Окно `CrashReporter.exe` после завершённого бенчмарка считается штатным
    (не FAIL) и закрывается агентом автоматически.
  - Повторный глобальный поиск новых проектов 2026-12-31:
    [`NEW-PROJECTS-GLOBAL-SEARCH-2026-12-31.md`](NEW-PROJECTS-GLOBAL-SEARCH-2026-12-31.md).
    Новых аппаратных анлоков для 70HX нет; найдены непроверенные механизмы S3-
    persistence (`BrightRaider/universal-gpu-unlock`, `0x248A` не поддерживается)
    и registry VBIOS override без флеша (`Panchovix/...`; проверен на 70HX
    2026-12-31: +350 МГц PASS, 1890 МГц, 59,830 fps; +400 FAIL; не fuse-unlock).
    `NanChi765/CMP-90HX-GEN3-Research` сообщает DXR Tier 1.2
    через `SM_TTU` на GA102 — на нашей GA104 та же запись (pre-OS QDRV) даёт
    только DXR 1.0, `0x820168=0`.

Read-only запрос native Linux NVIDIA RM выполнен и закрыл runtime-ветку:
текущий render охватывает весь доступный OTP-предел. Получение 48 SM потребует
нового доказанного механизма обхода ранней fuse/OTP-тени, а не очистки обычной
software-маски. Методика и доказательства: [`RM-TOPOLOGY.md`](RM-TOPOLOGY.md).

Следующий read-only probe расширен `GR_GET_INFO_V2`, class list и engine
enumeration для RT/Tensor/media census. Код подготовлен, но на целевом native
Linux после изменения ещё не запускался. Старый topology JSON не превращается
задним числом в capability-доказательство. Контракт повторных raster/API
измерений зафиксирован в [`RENDER-PROBE.md`](RENDER-PROBE.md) как
`render-probe-v1`; свежего полного отчёта пока нет.

## Stage 1: read-only аудит (2026-12-13)

Stage 1 не менял fuse/OTP, не устанавливал EFI и не выполнял перезагрузку.
Проверены публичная семантика fuse-регистров и возможности текущего
30-SM состояния.

- Публичное дерево `open-gpu-kernel-modules` HEAD
  `f6913565e860631c94879f463d0f3e0a7e7da9e2` (620.85.02) подтверждает только
  read-only `NV_FUSE_STATUS_OPT_GPC=0x00820c1c` (GB10B) и публичное поле
  `NV_FUSE_OPT_NVDEC_DISABLE=0x00820378` (GA100/TU102). Для `0x00820040`,
  `0x00820078`, `0x00820084`, `0x00820350`, `0x0082081c` публичного
  подтверждения нет; `dev_fuse.h` для GA104/GA10x отсутствует. Поэтому armed
  E1 остаётся заблокированным: [`STAGE1-FUSE-SEMANTICS.md`](STAGE1-FUSE-SEMANTICS.md).
- 30 SM = 15 TPC: GPC0/GPC1 выключены, в GPC2 выключен TPC0, GPC3..5 полные.
  E1 потенциально даёт 46 SM; 48 SM требует ещё GPC2 TPC0, то есть
  субтрактивного механизма вне E1.
- D3D11: FL `11_1`, context создан. D3D12: FL `12_1`, DXR tier `1.0`,
  mesh shader tier `1`, VRS tier `2`. Vulkan: RT pipeline/AS/maintenance1,
  cooperative matrix, mesh shader; `VK_KHR_ray_query` и Vulkan video
  extensions отсутствуют. D3D12 raster: 28 прогонов Cyberpunk 2077 на
  616.92, 1920×1080 High, RT off, DLSS off, медиана `51.929 fps`.
- CUDA: 30 SM, TF32 `20.2–20.4 TFLOPS`, sustained `20.30 TFLOPS` / 15.23 s,
  FP32 FMA `~5.49 TFLOPS`, D2D copy `282.5 GB/s` учтённых байт (около
  `565 GB/s` трафика), SM copy `284.0 GB/s`. Sustained: `130 W`, `38 °C`,
  `1545/9501 MHz`, `P0`, без throttling.
- NVENC/NVDEC недоступны (`OpenEncodeSessionEx failed: unsupported device`,
  `Codec ... is not supported`). `nvJPEG` library декодирует 1024×1024 JPEG
  со скоростью `784.6 MP/s`, но `nvidia-smi` JPEG utilization остаётся `0%`;
  аппаратный NVJPG не подтверждён.
- D3D11 raster, Vulkan raster, текущий DXR-workload и OptiX в Stage 1 не
  запускались; полный `render-probe-v1` не заявляется. Детали:
  [`STAGE1-30SM-AUDIT.md`](STAGE1-30SM-AUDIT.md),
  [`../out/stage1/stage1-capabilities.json`](../out/stage1/stage1-capabilities.json).

## SM48 Phase 1: census v2 выполнена (2026-12-13)

Read-only снапшот `GR_TOPOLOGY=1` расширен до `GRTOPOFMT 2` (сырые банки
OPT_TPC/RECONFIG-fused, defective/_CP-кандидаты, гейты fuse-контроллера,
IFF_RECORD, CRC, media-disable, памятные триплеты). Новых записей нет;
release-бинарник байт-в-байт прежний эталон. Census r1 на железе PASS
(4898 мс, PRE=POST): STATUS_TPC полностью объясняется сырым OPT-банком
`0x820760` (`F,F,1,0,0,0`), RECONFIG/OVR/CTRL нулевые, defective-признаков
в кандидатах нет — потолок 48 SM, GPC2.TPC0 держится одним OPT-битом.
Phase 2 (host/V67 shadow-записи) и Phase 4 (SW-IFF arm ×3, WRITE и
MODIFY формы) выполнены на железе и закрыты отрицательно: слоты
пишутся и replay исполняется, но OPT-записи при стоковом DSOV=1 в
эффективный floorsweep не коммитятся (SM остаётся 30). Статус:
30 SM, armed-E1 заблокирован; программных volatile-путей без снятия
DSOV-гейта не осталось. Внешнее исследование
(ноябрь–декабрь 2026: GA100 SW-IFF/FF доказан, GA102 goldilocks не
открыт; к 2026-12-30 внешняя проба #332 на GA104 закрыта без результата,
а issue #404 подтвердил стену `SECURE_FUSE_RESENSE_DISABLE=0x821058`
на GA104 `2484`)
и план фаз 1–6: [`SM48-RESEARCH.md`](SM48-RESEARCH.md).
Аудит новых рычагов производительности (частоты/VBIOS, OC, драйверные
пути, ReBAR/x16, SM): [`PERFORMANCE-LEVERS-2026-12.md`](PERFORMANCE-LEVERS-2026-12.md).
Opt-in Quadro feature-tier override из PR #372 (`0x00823808=0x03900888`,
маркер `QDRV`) реализован в `src/unlock_v2.c` за `FX_QUADRO_OVR=0`: релизная
сборка не изменена ни байтом. Экспериментальная `3E1E2FB3…` (707584, GCC 12)
прошла аппаратную приёмку на ESP (`esp-log-esp-quadro-r0.txt`, `QDRV SET`,
`READOUT_0 0x33 → 0x300`, `verify-log` код 0, 4824 мс) и подтверждена в ОС
после FLR (`ssdiag-quadro-r0.txt`, `0x823814=0x300`, 30 SM без изменений).
OpenGL A/B на CMP 70HX: ×18–53 на затронутых профилях, контрольный
`polymode_wire` 1,02×; влияние на D3D12/compute не измерялось —
[`QUADRO-BENCH.md`](QUADRO-BENCH.md).

## PCIe Gen2

Серия E-A…E-P закрыла доступный путь отрицательно. Привилегированный V67 writer
работает, нужные маски и policy-регистры открываются, TLS=2 подтверждается на
обоих концах, Retrain Link запускается, но физический линк остаётся Gen1
(тогда x4; ширина позже увеличена владельцем до x16, см. `KNOWN-ISSUES.md` §5).
Повтор по последовательности внешнего референса дал тот же результат.

Это не означает, что Gen2 физически невозможен; это означает, что доступные
этому проекту UEFI/BAR0/PCI-config способы исчерпаны. Повторять свипы масок,
Host2Jtag, LC2 mirror или серии retrain без нового механизма не следует.

## Релизные состояния

| Состояние | MD5 загрузчика | Размер | Роль |
|---|---|---:|---|
| 1.0.0 / v3.52 | `C68878AFAFD0D2D246D2E25C5ACBD888` | 680960 | опубликованный релиз |
| `rollback-2026-10-10` | `3C076AF7CF7C2BDA65FDA01F7678982C` | 680960 | текущий проверенный аппаратный эталон |
| 1.0.2 / HEAD | `3E1E2FB3D72777428CE8B9E1C23309AA` | 707584 | релиз `v1.0.2` (2026-12-31): EFI-бинарник не изменён относительно 1.0.1; обновлены docs/tools; свежие PASS-логи `esp-log-release101-vbios-stock.txt` (4828 мс) и `esp-log-release101-fgpc350.txt` (4826 мс), `verify-log` код 0 |
| 1.0.1 | `3E1E2FB3D72777428CE8B9E1C23309AA` | 707584 | релиз `v1.0.1`, GCC 12.5.0, `FX_QUADRO_OVR=1`: PASS ESP-лог `esp-log-esp-quadro-r0.txt` (4824 мс, `verify-log` код 0), AON `ssdiag-quadro-r0.txt` (`0x300`), OpenGL A/B ×18–53, Cyberpunk без изменения |
| 1.0.0 + ESP (до 1.0.1) | `38E954E1FE9665FF16A1CC9CCB8889A6` | 705536 | ESP-сборка (GCC 12, source `c474761`, PASS записан `05ce6dc`): PASS ESP-лог `esp-log-bootnext-r4.txt` (4774 мс, `verify-log` код 0), `esp-log-esp-70hx-after-switch.txt` (4778 мс) |

Эталон в скриптах (`3C076AF7…`, 680960) остаётся неизменным до отдельного
решения владельца; релизная сборка `3E1E2FB3…` стала доказанной для ESP-пути,
но ставится с `-AllowNewBuild`.

## Источники истины

1. Исполняемые проверки: `src/build.sh`, `out/install-esp.ps1`,
   `out/pull-log.ps1`, `out/read-log.ps1`, `out/verify-log.ps1`.
2. Реестр [`../out/BUILDS.md`](../out/BUILDS.md).
3. Эта сводка и [`../KNOWN-ISSUES.md`](../KNOWN-ISSUES.md).
4. Исторические журналы — только для происхождения вывода.
