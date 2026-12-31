# Новые рычаги производительности CMP 70HX: аудит 2026-12-30

Статус: **исследование (read-only + анализ внешних источников)**. Код, сборки,
эталоны, ESP-установка и аппаратный цикл в этой работе не затрагивались.
Ни один из нижеперечисленных новых рычагов не проверен на железе; статусы «candidate»
означают только готовность к измеримому тесту, а не обещание прироста.

Базовая точка — канонический статус на 2026-12-24 ([`STATUS.md`](STATUS.md)):
30 SM / 15 TPC, `GFX_SPEED_SELECT=0x4`, `SS0=0x88888888`, `SS1=0x00000008`,
1545 МГц, лимит 220 Вт, ~129 Вт в Cyberpunk 2077 (медиана 52,056 fps),
0 % throttle, PCIe Gen1 x16 (перепайка владельца; Gen2 software закрыт), UEFI-прогон ~4,8 с.

## Сводка

| Рычаг | Статус | Что даёт / почему | Ожидаемый наблюдаемый эффект |
|---|---|---|---|
| 30 → 46/48 SM через software (OPT, SW-IFF, OVR, CTRL) | **закрыт окончательно** | внешний #404 + локальный `0x821058=1`; OVR не применим (`reconf_fused=0`) | нет |
| 30 → 46/48 SM через electrical VFI + FF | **заблокирован** | нет публичного GA104 goldilocks; одна карта, burn запрещён | потенциально 46–48 SM, но только при запасной карте |
| Tensor FP32-accumulate speed-select (`SS0`/`SS1`) | **уже задействован** | совпадает с `Zagitta/gpu-unlock` (`10de:248a` в stable) | ×11,25 `pp512`; игры/FP32 не меняются |
| `GFX_SPEED_SELECT` > `0x4` / соседние биты | **почти закрыт** | лестница `0x1..0x7` убывает после `0x4`; не проверены старшие биты и `0x823834` | ≥ +5 % fps при той же частоте |
| Quadro-оверрайд `0x00823808 = 0x03900888` (PR #372) | **PASS на железе, измерен OpenGL A/B** | реализовано в `src/unlock_v2.c` за `FX_QUADRO_OVR=0`, проверено сборкой `3E1E2FB3…`: `QDRV SET`, AON `0x300`, OpenGL ×18–53 на затронутых профилях (`docs/QUADRO-BENCH.md`); 2026-12-31 применён вживую на текущей загрузке (`0x823814=0x300`) и подтверждён OpenGL-прогоном; на D3D12/Cyberpunk прироста не даёт | `FEAT_READOUT_0` `0x33 → 0x300`; стабильно и без регрессии UEFI/драйвера |
| Частоты, V/F-кривая, память (OC/undervolt) | **candidate №1; VF-offset через NVML закрыт** | 1545 МГц при ~129 Вт в игре и 0 % throttle; NVML `GetGpcClkMinMaxVfOffset` на Windows 616.92 = `NOT_SUPPORTED`; Afterburner установлен со стоковым профилем, разгон не применялся | ≥ +5 % fps при разнице SM clock ≤2 % либо рост 1 % low |
| VBIOS P-state/voltage таблица (offline) | **candidate (read-only)** | не разбиралась; ответ на вопрос, где именно заданы 1545 МГц и 220 Вт | конкретный регистр/таблица ограничения |
| ReBAR/BAR1 (физический x16 уже выполнен) | **нецелесообразно (8 ГиБ не помещается)** | 2026-12-31: extended cap `0x15` отсутствует, BAR1 64 МиБ, окно root port 2 ГиБ, `can_rebar=no`; 8 ГиБ BAR1 не помещается. `RBPROBE` в `unlock_fullprobe.efi`: `rebar_cap=absent`, `VERDICT REJECT no_bar1_rebar_capability` | BAR1 8 ГиБ, эффект на 1 % low/streaming — только при 8 ГиБ окне |
| Альтернативный драйвер (`nvdriver`, 595.79 Legacy, 621.01) | **candidate (ранний)** | Linux `nvdriver` подтвердил 70HX в VFIO (CUDA), но GR/OC на 70HX не доказаны; Windows-ветка OC ещё не реализована | новая возможность GR/OC без патча драйвера |
| RT / NVENC / NVDEC / NVJPG / L2 > 2 МБ | **закрыт** | fuse-отключения; L2/defective не восстанавливаются software. 2026-12-31: hardware RT/TTU не подтверждён (`OPT_SM_TTU_EN 0x820168=0`, DXR 1.0 fallback, нет `VK_KHR_ray_query` даже после Quadro); NVJPG на GA104 отсутствует архитектурно (`nvjpeg` HW engines=0, `ARCH_MISMATCH`) | нет |

---

## 1. Увеличение SM-блоков: что изменилось с 2026-12-24

### 1.1. Найдено имя и подтверждение программной стены: `0x821058`

Внешний отчёт
[physicsdolphin/nv-uefi-unlocker issue #404](https://github.com/physicsdolphin/nv-uefi-unlocker/blob/main/docs/evidence/issue404-ga10x-resense-blocked-1229/README.md)
(архив 2026-12-29/30) даёт механизм, который до сих пор в нашем
[`SM48-RESEARCH.md`](SM48-RESEARCH.md) фигурировал как «DSOV=1 gate»:

- `SECURE_FUSE_RESENSE_DISABLE (0x00821058) = 1` отключает Row-0/1 re-sense;
  пока он равен 1, записи в fuse/OPT-Plane не коммитятся в floorsweep.
- На **GA104 `10de:2484` (RTX 3070, die `0xb74`)** в трёх раундах с
  локально расширенным под GA104 loader'ом: 6 writes, 27 writes (pivot) и
  59 writes (doors59, 13/13 OPTB+FEAT PLM открыты, ~22,4 мс флип) — во всех
  трёх `0x821058` остался `1`, `DSOV=1`, прямой клир OPT-shadow
  (`0x820760/64`, `0x820838/3c`) был дропнут, активных TPC 23 → 23.
  Это независимое подтверждение наших Phase 2b/4 на другой GA104-карте.
- Вывод maintainera по GA10x: OPT-cut не восстанавливается никаким
  программным путём; ветка OVR/RECONF отменяет только plain `RECONF`,
  а не `OPT`.

**Локальная корреляция (факт по нашей карте, «слепой» ранее):**
`out/ssdiag-swiffarm-r3.txt:224` содержит
`sec-alias SECURE_FUSE_RESENSE_DIS 0x00821058=0x00000001`, а строка 349 —
`[--] row0/1 security alias clear (SECURE_FUSE_RESENSE_DIS=0x00000001 mask=0x1)`.
Тот же дамп показывает полную подпись гейтов для будущего electrical-эксперимента:
`SFK_ACC_DIS=1`, `WDATA_WR_SECURE=1`, `SBFE bit0=1`, `SECURE_PMU_DEBUG_DIS=1`,
`SECURE_GSP_DEBUG_DIS=1`, `DEBUG_SW_OVR_EN=0`, `XV2CLK_RETIME_DIS=0`.
То есть стена, найденная внешне на GA104 `2484`, **уже записана в нашем
собственном логе** и объясняет отрицательный исход всех наших SW-IFF-прогонов
без дополнительных догадок.

### 1.2. Статус обсуждения #332 (GA104 `2487`)

[Discussion #332](https://github.com/physicsdolphin/nv-uefi-unlocker/discussions/332)
(2026-12-10…29), которую [`SM48-RESEARCH.md`](SM48-RESEARCH.md) описывал как
«ещё не завершена», **закрыта без результата**: 28 декабря maintainer
сообщил, что подтверждённого TPC-реактивирования на GA104 / 30-серии нет,
автор запроса продал карту и не публиковал итог Stage 1. Новых доказательств
в пользу software-пути нет; ожидать отчёта от #332 не следует.

### 1.3. RECONF/OVR и L2 на нашей карте

В [`SM48-RESEARCH.md`](SM48-RESEARCH.md) зафиксировано `reconf_fused=0` для
всех шести GPC и `CTRL_TPC=0`, `OVR=0`. Значит, предложенная в #332
ветка «OVR отменяет plain RECONF» к CMP 70HX **неприменима**: все
9 отключённых TPC держатся именно OPT-битами
(`opt_tpc = F,F,1,0,0,0`). Аналогично закрыты L2-реконструкция и
defective-юниты («neither software nor electrical» по внешним данным;
наш контрпример с L2-resurrection отрицателен).

### 1.4. Единственный оставшийся путь к 46–48 SM и почему он заблокирован

Только electrical VFI (короткое проседание NVVDD в момент fuse sense) →
`DSOV=0` и `0x821058=0` → **сначала volatile SW-IFF** (проверить, что
GPC2.TPC0 / GPC0 / GPC1 поднимаются и проходят devinit) → и только затем
FF-burn. На GA100 этот путь доказан; на GA102 `Aubrey3281/90hx-vfi` за
5000+ выстрелов goldilocks не достигнут; **публичного GA104 goldilocks на
2026-12-30 нет**. При сохранённом ограничении «одна карта, permanent burn
запрещён» ветка остаётся закрытой. Офлайн-план FF-записей из
[`SM48-RESEARCH.md`](SM48-RESEARCH.md) §Phase 5 остаётся действительным
как заготовка, но исполнение требует: запасной карты, подтверждённых
GA104-адресов defective, найденного окна и перегенерации плана из дампа
именно сжигаемой карты.

---

## 2. Улучшение графики и темпа вычислений в пределах 30 SM

### 2.1. Tensor speed-select уже полностью задействован — не переоткрывать

[`Zagitta/gpu-unlock`](https://github.com/Zagitta/gpu-unlock) (v2.0.0,
октябрь 2026) снимает половину скорости FP16/BF16/TF32 с FP32-аккумулятором
записью ровно `SS0=0x88888888`, `SS1=0x8`, и перечисляет `10de:248a`
(CMP 70HX) в поддерживаемых ID. Это **побитово те же значения**, что уже
пишет наш релиз (`out/esp-log-bootnext-r4.txt:531`, `G2SUM`, `END`).
Следовательно:

- рычаг удвоения tensor-пропускной способности уже задействован (наш ×11,25
  `pp512` согласован с этим);
- в играх и FP32 CUDA этот бит ничего не даёт («Gaming and FP32 CUDA:
  No change» по gpu-unlock), поэтому его нельзя считать причиной
  52 fps и нельзя ожидать от него роста игрового FPS;
- полезная проверка — один явный A/B GEMM (FP16/BF16/TF32, FP32-accumulate)
  до/после селекторов, чтобы зафиксировать подтверждение именно на 70HX,
  а не по аналогии с GeForce.

### 2.2. `GFX_SPEED_SELECT`: потолок `0x4` с оговоркой

Лестница `0x1 → 9 fps / 92 Вт`, `0x4 → 50 fps / 135 Вт`, `0x5 → 26 fps`,
`0x6 → 16 fps`, `0x7 → 9 fps` при неизменных 1545 МГц
([`history/RENDER-LIMITS.md`](history/RENDER-LIMITS.md) §H1). Выше `0x4`
монотонно хуже, поэтому «ступени вверх» нет. Непроверенными остаются только
старшие биты самого `0x00823830` и соседнее поле `0x00823834` (предположение
из A2 [`history/POWER-SEARCH-LIST.md`](history/POWER-SEARCH-LIST.md)).
Приоритет низкий: требуется запись за флагом `0` по умолчанию, полный
readback и игровой A/B с критерием > +5 % медианы при той же частоте.

### 2.3. Частоты, V/F и память — самый практичный неиспользованный рычаг

Факты из `out/nvidia-smi-q.txt` и [`STAGE1-30SM-AUDIT.md`](STAGE1-30SM-AUDIT.md):
`Max Clocks Graphics = 1545 МГц`, `Current/Max Power Limit = 220 Вт`,
`SW Power Cap = Not Active`, `Clocks Event Reasons Counters = 0`, в игре
медиана ~129 Вт, в llama-bench пик 185,2 Вт (84 % лимита). То есть карта
имеет запас и по мощности, и по частоте, но **реальный потолок VBIOS и
допустимый диапазон NVAPI-оффсетов на CMP 70HX ни разу не измерялись**
(пункт B3 [`history/POWER-SEARCH-LIST.md`](history/POWER-SEARCH-LIST.md)).

Два шага, оба обратимы и не требуют прошивки VBIOS:

1. **Read-only разведка (нулевой риск):** `nvmlDeviceGetSupportedGraphicsClocks`,
   `nvmlDeviceGetPowerManagementLimitConstraints`,
   `nvmlDeviceGetGpcClkMinMaxVfOffset`, `nvmlDeviceGetGpuLockedClocks`,
   плюс разбор P-state/V/F-таблиц из VBIOS (офлайн, при наличии блоба
   `GA104.rom` вне git). Цель — узнать, заданы ли 1545 МГц и 220 Вт в P0/VBIOS
   или в политике драйвера, и разрешены ли clock/VF offsets. Лежащий в корне
   `nvidia-pstated.exe` умеет только `NvAPI_GPU_SetForcePstate`, то есть
   не является OC-редактором.
2. **A/B-ступени без повышения напряжения и без VBIOS-flash:** сначала память,
   затем ядро малыми шагами; на каждой ступени — VRAM-тест (`memtest_vulkan` /
   `cuda_memtest`), 3 прогона Cyberpunk 2077 + синхронная телеметрия
   (`out/tools/measure-game.ps1`) и `pp512`-контроль. PASS: медиана ≥ +5 %
   при разнице SM clock ≤2 % либо 1 % low ≥ +10 % без артефактов/Xid/Code 43
   и без throttle (критерии из [`PERFORMANCE-RESEARCH-2026-10-30.md`](PERFORMANCE-RESEARCH-2026-10-30.md)).
   Оговорка: если VBIOS жёстко клампит P0 на 1545 МГц, простой offset
   не сработает; тогда единственный программный путь — VF-кривая
   (`RM 0x2080D02D` / NVAPI), что на CMP-драйвере ещё предстоит проверить.

   **Живой статус 2026-12-31:** `nvmlDeviceGetGpcClkMinMaxVfOffset` →
   `NOT_SUPPORTED (rc=3)`; `SupportedGraphicsClocks` максимум 1545 МГц;
   memory 9501 МГц; лимиты мощности 100/220/220 Вт. MSI Afterburner
   установлен, профиль `VEN_10DE&DEV_248A...` — стоковый (`PowerLimit=100`,
   `CoreClkBoost=0`, `MemClkBoost=0`). Разгон не применялся. FP64 измерен:
   0,185 TFLOPS против 10,839 TFLOPS FP32 (1:58.5; кремний 1:64).

   **Обновление позже 2026-12-31:** registry VBIOS override всё же применён
   (`factory_gpc_offset_mhz=+350` → 1890 МГц, см. [`STATUS.md`](STATUS.md));
   фактическое напряжение на 1890 МГц измерено NVAPI-вызовом `0x465F9BCF`:
   **862.5–875.0 мВ** под нагрузкой Cyberpunk — ниже потолка NVVDD REL
   925 мВ, то есть потолок REL на +350 не связывает, а power limit 220 Вт
   остаётся далёким от практики (max 140.01 Вт в замере).

### 2.4. Новый драйверный ландшафт (ноябрь–декабрь 2026)

| Проект | Что подтверждено для 70HX | Ограничение как performance-рычага |
|---|---|---|
| [`nvdriver/nvdriver`](https://github.com/nvdriver/nvdriver) (Linux, Rust) | `10de:248a` в `CMP_UNLOCK_PRODUCTS`; KVM/VFIO: GSP-RM 580.178.04, 8 ГБ, `ga10x_cuda_smoke.py` PASS, `nvidia-smi`, disable-fuse fix (#772, #2669, #3093) | **Graphics для Ampere Mining = 25 % (offline)**, GR на 70HX не показан; live clock/VF offsets есть в коде («VBIOS-clamped»), но на 70HX не измерены. ReBAR/P2P/relaxed ordering — опционально |
| [`nvdriver/nvdriver-windows`](https://github.com/nvdriver/nvdriver-windows) | Ampere Mining / 70HX в целевой матрице (25 %, **awaiting HW**); карта ограничений RM-контролей (`0x2080E06B`, `D02D`, `F208`, `E61B`) разобрана статически | по аудиту 2026-12-23 **«no unlock is delivered yet»**, OC/voltage/power не реализованы; CUDA-контекст и Vulkan device creation на RTX 5090 ещё не работают |
| `dartraiden/NVIDIA-patcher` 621.01 | поддержка объявлена в docs (2026-10-23), на этом стенде не запускалась | отдельного доказанного GA104 performance-патча нет |
| Legacy RM 595.79 (без GSP) | на GA104 `2487` (Win10) работает с `ssdiag` (`nv-uefi-unlocker` D#253, 2026-12-29) | на 70HX не проверялся; это отдельный путь A/B для GR, а не готовый прирост |

Вывод: экосистема открытого драйвера — реальное **новое направление** (в
первую очередь снимает проблему ежемесячного патчинга и даёт доступ к
V/F-контролям), но на 2026-12-30 не содержит готового доказательного
прироста FPS для CMP 70HX. На текущем Windows-стенде рабочим остаётся
R0 (616.92 + dartraiden).

### 2.5. ReBAR и шина PCIe

- Read-only `REBAR_PROBE=1` ([`LOGGING.md`](LOGGING.md)) подготовлен, но
  PASS-блока `RBPROBE` для нашей карты нет; `REBAR_EXPERIMENT` намеренно
  заблокирован до его получения.
- **Физический x4 → x16 выполнен владельцем** (2026-12-30; добавление
  недостающих AC-конденсаторов). Факт по NVML: `pcie.link.gen.current=1`,
  `pcie.link.gen.max=2`, `pcie.link.width.current=16`,
  `pcie.link.width.max=16` — то есть **Gen1 x16**, без изменения скорости.
  Идея пришла из [xrip/cmp50hx-unlock discussion #64](https://github.com/xrip/cmp50hx-unlock/discussions/64),
  но на нашей машине перепайка сделана без документированного PCB/BOM и
  отдельного AER/bandwidth-прогона; [`PERFORMANCE-RESEARCH-2026-10-30.md`](PERFORMANCE-RESEARCH-2026-10-30.md)
  по-прежнему описывает безопасную процедуру для повторения.
- Software Gen2 по-прежнему закрыт серией E-A…E-P; nvdriver умеет
  объявлять Gen2 на **Turing** (P106-090), это не переносится на GA104.
- Ожидание: на 1080p High PCIe почти не ограничивает средний FPS, но
  может улучшить 1 % low/streaming; проверять только после OC A/B.

### 2.6. RT, медиа, L2

`opt_nvdec=1 stat_nvdec=3`, `opt_nvenc=1 stat_nvenc=1`, `opt_nvjpg=0`,
`nvJPG utilization=0 %` ([`STAGE1-30SM-AUDIT.md`](STAGE1-30SM-AUDIT.md));
публичного fuse-register для RT/Tensor в GA100 `dev_fuse.h` нет.
`nvdriver` «unrestricted NVENC sessions» снимает только счётчик сессий,
а не fuse-отключённый энкодер. Дополнительных SM/L2/RT-блоков программно
не получить — это не мешает использовать уже активные 30 SM полностью
(что и подтверждено native RM: `numGfxTpc=15`, `physGfxGpcMask=0x3C`).

**Живые уточнения 2026-12-31:** `OPT_SM_TTU_EN` на GA10x — `0x00820168`
(по nvgpu-заголовкам), на карте `0`; запись `0x820168 ← 1` отброшена.
После живого Quadro override `d3d12_raytracing_tier=10` (DXR 1.0 fallback)
и `VK_KHR_ray_query` отсутствует — аппаратные RT-ядра не подтверждены.
`MEDIA_PROBE` в `unlock_fullprobe.efi` дал `UNCHANGED` для NVENC/NVDEC
(OPT-тени не пишутся при `DSOV=1`/`0x821058=1`). NVJPG на GA104 отсутствует
архитектурно: `nvjpegGetHardwareDecoderInfo` → `engines=0`,
`NVJPEG_BACKEND_HARDWARE` → `ARCH_MISMATCH` (NVIDIA поддерживает HW JPEG
только на A100/A30, Hopper, Ada, Blackwell, Jetson Thor). Подробности:
[`FULL-UNLOCK-RESEARCH-2026-12-31.md`](FULL-UNLOCK-RESEARCH-2026-12-31.md).

---

## 3. Порядок проверок (если владелец решит продолжать)

| Шаг | Действие | PASS / FAIL |
|---|---|---|
| 0 | Read-only NVML clock/power/VF-запросы + разбор VBIOS P-state (офлайн) + `REBAR_PROBE=1` (ESP-лог PASS с финальным `END`, блок `RBPROBE`) | PASS: известен потолок частот/диапазон offset'ов и статус BAR1; FAIL: зафиксирован жёсткий VBIOS-кламп → OC-ветка сужается до VF/памяти |
| 1 | OC memory → core, малые ступени, без voltage/VBIOS; 3 прогона игры + телеметрия + VRAM-тест + `pp512` | ≥ +5 % медианы при Δclock ≤2 % или 1 % low ≥ +10 %, 0 Xid/артефактов; при регрессии — откат ступени |
| 2 | A/B драйвера: 621.01 (dartraiden) и/или 595.79 Legacy, при необходимости Linux `nvdriver` в VFIO | новая возможность GR/OC без Code 43 и без регрессии `pp512`; без этого R0 остаётся эталоном |
| 3 | ReBAR write-эксперимент после review (физический x16 уже выполнен владельцем) | BAR1 8 ГиБ, AER=0, VRAM soak; игровой эффект измерять отдельно |
| 4 | GA104 VFI → SW-IFF → FF | **запрещено при одной карте**; открыть только при запасной карте, подтверждённых defective-адресах и найденном goldilocks |

Каждый прогон: сохранить MD5/размер бинарника, коммит, имя лога,
`verify-log.ps1` код 0 и финальный `END`. Статусы «собрано» /
«записано и сверено» / «загружено на железе» / «журнал прошёл verify-log»
не смешивать.

---

## 4. Аудит pull requests `physicsdolphin/nv-uefi-unlocker` (2026-12-30)

Просмотрены все 93 PR (6 open, 87 closed). Применимость оценена под наш
профиль: одна CMP 70HX, Windows + ESP, без прошивки BIOS и без permanent
burn.

| PR | Статус | Что даёт | Применимость к 70HX |
|---|---|---|---|
| [#372](https://github.com/physicsdolphin/nv-uefi-unlocker/pull/372) `feat(tx,ssdiag): opt-in Ampere/Ada Quadro 0x823808 override` | **merged 2026-12-29** | запись `0x00823808 = 0x03900888` за уже открытым `FEAT_OVR_PLM (0x823804)` без новых PLM и без правки V67; `FEAT_READOUT_0 (0x823814)` `0x233 → 0x300`, переживает FLR и драйвер. На GA102 / 621.47 LEGACY same-boot OpenGL 4.6 FBO: `GL_LINE_SMOOTH` 48,0 → 1341,6 fps (×27,95), `GL_LIGHT_MODEL_TWO_SIDE` 169,5 → 4353,1 fps (×25,68), CAD shaded+wireframe 29,8 → 908,8 fps (×30,50); контрольные прогоны без изменения | **главная находка для графики.** У нас `0x823804 = 0xFFFFFFFF` уже открыт, но стоковый `0x823808 = 0x01100280` (в PASS-логе; в census-r1 `0x01100380`) и `FEAT_READOUT_0 = 0x00000033`, а не `0x233` GA102 → битовая раскладка на GA104 **не верифицирована**. Кандидат только за флагом `0` с readback `0x823808`/`masked 0x823814`, откатом на исходное значение при расхождении и проверкой AON после FLR. На D3D12/Cyberpunk прирост не ожидается (это линии/полигоны/двустороннее освещение OpenGL) |
| [#444](https://github.com/physicsdolphin/nv-uefi-unlocker/pull/444) `opt-in P8-safe ECC, POST-FLR MSI-X unhide, XVE cold reset & GA102 AON census` | open, 2026-12-30 | на GA102: бисект `0x823810` pair 4 / `R0[b25]` → блокировка `P0 ~148 Вт` в простое, безопасный `ecc = sram (0x00fffeff)` → `P8 10,19 Вт`; `msix = true` (6 векторов); полная карта XVE-дверей (`0x88ff8`, `0x88fec`, `0x88fe8`, `0x88ed0`, `XVE_CFG_DCC 0x88dcc[3:0]` → `REBAR_CAP 0x88bbc` 16→256 GiB, `XVE_CYA_724 0x88724[5:0]` → `REBAR_CTL 0x88bc0[12:8]`), AON-PLM-цензус включая `PTRIM_SYS`, `PTRIM_GPC (0x136ff0)` / AVFS ADC `0x136ea4/8`, `NV_P2P (0x13affc)` | **источник конкретных адресов для нашего `REBAR_EXPERIMENT`** (те же `0x88724/0x88bbc/0x88bc0/0x88dcc` уже читает `RBPROBE`), а также кандидат на read-only цензус AON/AVFS для темы OC/V-F из §2.3. На GA104 не проверено; автор прямо просит тесты на GA104. Стоковый `0x823810 = 0x002AAAAA` у нас отличается от GA102 `0x00AAAAAA` (бит 25 выставлен), но простой у нас ~12–14 Вт — эффект ECC-рычага на 70HX нужно измерять отдельно, это не FPS-рычаг |
| [#412](https://github.com/physicsdolphin/nv-uefi-unlocker/pull/412) `fix(diag-unlock): _goldilocks_verdict для Ampere` | **merged 2026-12-30** | чинит `NameError` в `tools/diag-unlock.py`; проверен на **GA104M `10de:24dd`** | независимое подтверждение нашей подписи VFI-стены (`0x821058=1`, `DSOV=1`, `CRC 0x555`, `burn readiness 3/17`) и рабочий read-only диагностический инструмент для GA104 |
| [#405](https://github.com/physicsdolphin/nv-uefi-unlocker/pull/405) `fix(diag-unlock): readlink + 32-bit ctypes MMIO` | open, 2026-12-29 | `Bar0.wr()` на Python 3.14/glibc 2.44 молча дропала slice-записи; `ctypes.c_uint32` чинит; `_bound_driver_name()` больше не ложно считает unbound GPU привязанной | полезно перед любым диагностическим прогоном `diag-unlock.py` на Linux; на нашем Windows-стенде не требуется |
| [#375](https://github.com/physicsdolphin/nv-uefi-unlocker/pull/375) `fleet TPC cut / defect tally (35 cards)` | merged 2026-12-29 | сводка cut/defect по 35 картам; **один GPU дал Xid 62/154 во время штатного «read-only» скана** | аргумент за осторожность с «просто почитать» BAR0; новых рычагов не даёт |
| #100 (DXE/FFS в прошивку), #408 (GOP/shim ≥16), #447/#450 (docs/Turing #415), #365/#378/#380 (Ada OVR-race), #95 (AD102 BAR1-64G), #411 (multi-root ReBAR/SBR) | open / merged | узкоспецифичные | **неприменимы**: #100 требует прошивки BIOS (наш путь — ESP boot entry), #408 при Secure Boot off и без выходов дисплея, Ada OVR закрывает только plain RECONF (у нас `reconf_fused=0`), #95 только `10de:2684` |

**Раскладка `FEAT_READOUT_0 (0x823814)` по `ga102_dev_fuse.h` из PR #372**
(биты 1:0 `SMOOTHLINE`, 3:2 `POLYMODE`, 5:4 `TWOSIDED_LIGHT`, 8 `TFQ`,
9 `SM_TTU`; `0 = QUADRO`, `1..3 = C1..C3`):

| Чип / состояние | `0x823814` | Декод |
|---|---|---|
| наша 70HX, сток (`out/esp-log-bootnext-r4.txt:515`) | `0x00000033` | `smooth=C3 poly=QUADRO twosided=C3 tfq=off ttu=off` |
| GA102 3090, сток (референс #372 / A4) | `0x00000233` | `smooth=C3 poly=QUADRO twosided=C3 tfq=off ttu=ON` |
| GA102 после `0x823808=0x03900888` | `0x00000300` | `smooth=QUADRO poly=QUADRO twosided=QUADRO tfq=ON ttu=ON` |

То есть «неопознанный бит 9» из прежнего A4 получает имя `SM_TTU` (по
заголовку, на GA104 аппаратно не подтверждено), а оверрайд #372 переключает
**пять** графических признаков сразу: три feature-tier поля из C3 в QUADRO
плюс TFQ и SM_TTU.

**Итог по PR:** единственный новый рычаг, способный заметно улучшить именно
графику без SM-взлома, — **PR #372 (Quadro-оверрайд `0x823808`)**, но его
эффект доказан на GA102 и в OpenGL-профилях; для 70HX требуется отдельный
откатываемый A/B. В этом дереве он реализован за `FX_QUADRO_OVR=0`
(`src/unlock_v2.c`, маркер `QDRV` в `docs/LOGGING.md`): release-сборка
байт-в-байт равна HEAD, экспериментальная `-DFX_QUADRO_OVR=1` собрана GCC 12
(`MD5 3E1E2FB3D72777428CE8B9E1C23309AA`, 707584 байт) и **не загружалась на
железе**. PR #444 даёт готовую карту XVE/AON-дверей для заблокированного у нас
ReBAR-эксперимента и для разведки V/F-ограничений.

---

## 5. Источники (факт / вывод / предположение)

| Источник, дата | Факт | Вывод для 70HX |
|---|---|---|
| `nv-uefi-unlocker` issue #404 (2026-12-29/30) | GA104 `2484` ×3 (6/27/59 writes, 13/13 PLM), `0x821058=1`, OPT-shadow дропнут, 23→23 TPC | **факт-подтверждение**: software OPT-cut бесперспективен; имя стены — `SECURE_FUSE_RESENSE_DISABLE` |
| `nv-uefi-unlocker` discussion #332 (2026-12-10…29) | нет опубликованного результата Stage 1; maintainer: подтверждённого GA104 TPC-реактивирования нет | закрывает ожидание внешнего результата |
| `out/ssdiag-swiffarm-r3.txt:224,349` (наша карта) | `0x821058=1`, `SFK_ACC_DIS=1`, `WDATA_WR_SECURE=1`, `SBFE bit0=1` | локальная корреляция с #404; подпись гейтов для любого будущего VFI |
| `Zagitta/gpu-unlock` v2.0.0 (2026-10) | `SS0=0x88888888`, `SS1=0x8`, `10de:248a` в списке; игры/FP32 без изменения | tensor-рычаг уже использован release-бинарником |
| `nvdriver` #772/#2669/#3093 (2026-12-07…26) | 70HX VFIO: GSP-RM 580.178.04, CUDA smoke PASS; GR 25 % offline | новый драйверный путь для compute/OC-экспериментов, не готовый FPS-патч |
| `nvdriver-windows` capsweep (2026-12-23) | «no unlock is delivered yet», OC не реализован, Ampere Mining awaiting HW | не заменять R0 на текущем Windows-стенде |
| перепайка владельца + NVML (2026-12-30) | `pcie.link.gen.current=1, gen.max=2, width.current=16, width.max=16` | **факт**: карта работает на Gen1 x16; Gen2 software по-прежнему закрыт |
| `cmp.wiki` Tools / Voltage-glitch / Fuse reference (2026-11…12) | GA100 VFI доказан; GA102 без goldilocks; GA104 экспериментального рецепта нет | сохранено как гипотеза, не как рецепт |
| `out/nvidia-smi-q.txt`, `STAGE1-30SM-AUDIT.md` | 1545 МГц, 220 Вт, 0 % throttle, ~129 Вт в игре, 185,2 Вт пик в compute | **предположение**: есть запас для OC, потолок нужно измерить |
| `nv-uefi-unlocker` PR #372 (merged 2026-12-29) | `0x823808=0x03900888` за открытым `0x823804`; GA102 `0x233→0x300`; OpenGL ×25–30 в smoothline/twosided | **кандидат** для графики 70HX: тот же PLM открыт, но битовая раскладка `0x33` на GA104 не верифицирована |
| `nv-uefi-unlocker` PR #444 (open 2026-12-30) | XVE-двери `0x88ff8/88fec/88fe8/88ed0`, `0x88dcc[3:0]`→`0x88bbc`, `0x88724[5:0]`→`0x88bc0`; `0x823810` pair 4 → P0-lock; GA102 | **источник адресов** для ReBAR/V-F разведки на 70HX; на GA104 не проверено |

Аппаратный цикл в рамках этой работы **не выполнялся**; документация и
read-only/tools-проверки локальны.
