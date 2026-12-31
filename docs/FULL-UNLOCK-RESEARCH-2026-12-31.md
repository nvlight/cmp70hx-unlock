# Полное исследование разблокировки CMP 70HX — 2026-12-31

Дата: **2026-12-31**. Цель: искать **все** программные и аппаратные пути к
«полной» разблокировке CMP 70HX (`10de:248a`, GA104, 8 ГБ): compute, tensor,
render, Quadro-фичи, SM/GPC/TPC, L2, media (NVENC/NVDEC/NVJPG/OFA), RT/TTU,
display, PCIe Gen2/Gen3, ReBAR/BAR1, память, частоты/питание, драйвер и
альтернативные экосистемы.

Стенд: ASUS Z170 PRO GAMING (BIOS 3805), Windows 10 21H2 build 19044.2846,
драйвер NVIDIA **616.92** после NVIDIA-patcher (R0, `nvlddmkm.sys`
SHA-256 `1F0D932DCE22CE14AB1ED22B7A1F28B616A654783688BEC57D52D8CA83DE7DC2`),
CUDA Toolkit 13.3, VBIOS `94.04.5d.00.07`, `PMC_BOOT_0=0xb74000a1`.

Все сырые выводы и точные команды: [`out/research-2026-12-31/README.md`](../out/research-2026-12-31/README.md).
В этом сеансе выполнялись только read-only чтения и два volatile-выстрела в
fuse-shadow (`0x00823808 <- 0x03900888`, оставлен; `0x00820168 <- 0x1`,
отброшен); программирования OTP/fuse (`FUSEWDATA`/`CMD_WRITE`) не было.

---

## 1. Главный вывод

1. **Всё, что можно снять программно, уже снято в текущей загрузке**:
   compute-селекторы `SS0=0x88888888` / `SS1=0x00000008`, `READOUT_1=0`,
   две render-маски `0x823800`/`0x823B04` открыты, `GFX_SPEED_SELECT=0x4`,
   Quadro feature-tier override `0x823808=0x03900888` → `FEAT_READOUT_0=0x300`
   применён вживую (это добавлено 2026-12-31; раньше на ESP стояла сборка без
   Quadro), драйвер — патченный R0 616.92.
2. **Оставшиеся ограничения — аппаратные (OTP/fuse), а не «забытые» маски**:
   30 из 48 SM, 2 из 4 МБ L2, NVENC/NVDEC выключены, hardware RT/TTU не
   включён, PCIe Gen1 x16, display отсутствует. Во всех этих доменах
   программная запись упирается в `SECURE_FUSE_RESENSE_DISABLE (0x00821058)=1`
   и `DISABLE_SW_OVERRIDE_STAT (0x00820084)=1` (DSOV) — тот же механизм,
   который независимо подтверждён на GA104/GA102 в issue #404 и #169.
3. **Единственный известный путь к >30 SM / 4 МБ L2 / Gen2/Gen3 / TTU —
   электрический обход fuse sense (VFI) и последующий FF-burn** (или RIR-burn,
   которого на GA104 нет). Публичного рецепта для GA104 нет, а на единственной
   карте это запрещено протоколом проекта (`CMP70HX_SPARE`-ветка).
4. **Новый факт, требующий поправки к прежним выводам:** Cyberpunk 2077 RT
   Medium на этой карте исполняется через DXR 1.0 (программный fallback), а не
   через аппаратные RT-ядра. `OPT_SM_TTU_EN` (`0x00820168` по заголовкам
   nvgpu для GA10x) читается `0`, запись отброшена; `d3d12_raytracing_tier=10`
   (DXR 1.0, не 1.1), `VK_KHR_ray_query` отсутствует даже после Quadro
   override. См. §3.3.
5. **Аппаратный прогон `unlock_fullprobe.efi` выполнен 2026-12-31 после
   перезагрузки (10:09), журнал прошёл `verify-log.ps1` с кодом 0
   (`out/esp-log-fullprobe-r0.txt`, 7936 мс):**
   - `QDRV SET old=0x01100080 -> 0x03900888 READOUT_0 0x00000033 -> 0x00000300`;
     после загрузки Windows `ssdiag` читает `0x823808=0x03900888`,
     `0x823814=0x00000300`, `SS0/SS1/GFX=4` живы;
   - `MEDIAPROBE V67WR NVENC addr=0x00820414 rb=0x00000001 status=0x00000001
     res=UNCHANGED`, `MEDIAPROBE V67WR NVDEC addr=0x00820378 rb=0x00000001
     status=0x00000003 res=UNCHANGED` — media-банк OPT-теней не пишется и
     привилегированным V67-выстрелом при `DSOV=1`;
   - `RBPROBE VERDICT REJECT no_bar1_rebar_capability` (pre-OS);
   - `GRTOPO PRE` и `POST` побитово совпадают; SM остаётся 30/48.
6. После прогона на ESP установлен финальный релиз 1.0.1
   (`3E1E2FB3D72777428CE8B9E1C23309AA`, 707584 байт, Quadro override,
   PASS-лог `esp-log-esp-quadro-r0.txt`), установщик исправлен и завершился с
   кодом 0.

---

## 2. Матрица всех проверенных направлений

| Направление | Живое состояние 2026-12-31 | Программный путь | Итог |
|---|---|---|---|
| Compute issue-rate | `SS0=0x88888888`, `SS1=0x00000008`, `0x823818=0` | `SS0/SS1` (уже сделано) | ✅ **РАЗБЛОКИРОВАНО** |
| Tensor TF32/FP16/BF16 | те же SS; TF32 20,3 TFLOPS | тот же селектор | ✅ **РАЗБЛОКИРОВАНО** |
| Render / 3D | `0x823800=FFFFFFFF`, `0x823B04=FFFFFFFF`, `0x823830=4` | 2 маски + `GFX_SPEED_SELECT` | ✅ **РАЗБЛОКИРОВАНО** |
| Quadro feature tier | `0x823808=0x03900888`, `0x823814=0x300` (live; подтверждено и в boot fullprobe) | одна запись под открытым `0x823804` | ✅ **РАЗБЛОКИРОВАНО** |
| Драйверный render-патч | `nvlddmkm.sys` R0 = NVIDIA-patcher 616.92 | внешний патчер | ✅ УСТАНОВЛЕН |
| SM / GPC / TPC | 15/24 TPC = **30/48 SM**; OPT `F,F,1,0,0,0` | OPT-биты, DSOV=1 | ⛔ **НЕДОСТУПНО software** |
| L2 | **2 МБ** из 4 МБ; LTC 0..7 по 2/4 слайса | per-LTC slice fuse, boot-static | ⛔ **НЕДОСТУПНО software** |
| NVENC / NVDEC | OPT=1/1, status=1/3, `MEDIAPROBE` V67 → `UNCHANGED` | OPT-тени, DSOV=1 | ⛔ **НЕДОСТУПНО software** |
| NVJPG | `OPT_NVJPG_DISABLE=0`, status=1 | аппаратного JPEG-движка у GA104 нет | ⛔ **НЕТ В КРЕМНИИ** |
| Hardware RT / TTU | `0x820168=0`, запись отброшена; DXR 1.0 fallback | OPT-тень, DSOV=1 | ⛔ **НЕ РАЗБЛОКИРОВАНО** |
| OFA / NVLink | `OPT=1`, status=1 | OPT | ⛔ **НЕДОСТУПНО/НЕТ** |
| Display | `DISPLAY_DISABLE=1`, status=1; Display Active: Disabled | OPT + физически нет выходов | ⛔ **НЕВОЗМОЖНО** |
| PCIe Gen2 | **Gen1 x16**; device max Gen1, host max Gen3 | `OPT_PCIE_BOOT_GEN23=1`, OTP-sense | ⛔ **НЕДОСТУПНО software** |
| PCIe Gen3 | — | `GEN3_SPEED_DISABLE=1`, `OPT_BOOT_GEN3=1`, `MAGIC_D bit25=1` | ⛔ **НЕДОСТУПНО software** |
| ReBAR / BAR1 | ReBAR ext cap `0x15` нет; BAR1 64 МБ; окно моста 2 ГБ; `RBPROBE` → `REJECT no_bar1_rebar_capability` | — | ⛔ **8 ГБ не помещается** |
| Память | 8 ГБ, 256 бит, ~608 ГБ/с теор. | физически 8 ГБ | ⛔ **ФИЗИЧЕСКИ** |
| Частота / питание | 1545 МГц под нагрузкой, 9501 МГц память, 0 throttle, лимит 220 Вт | VBIOS; OC — не unlock | ⚠️ запас есть, не fuse-вопрос |
| VF-offset (OC/undervolt) | NVML `NOT_SUPPORTED` на Windows 616.92 | — | ❌ не поддерживается API |
| FP64 | **0,185 TFLOPS** (1:64 кремниевый тракт) | не селектор | ℹ️ измерено, потолок |

---

## 3. Подробности по направлениям

### 3.1. Compute и Tensor — сделано

Живые значения (`out/research-2026-12-31/ssdiag-raw-after-load.txt`):

```text
0x823804 = 0xffffffff   FEAT_OVR_PLM (открыт)
0x82381c = 0x88888888   SS0
0x823820 = 0x00000008   SS1
0x823818 = 0x00000000   READOUT_1 (full speed)
```

Работает и после CUDA-нагрузки. `Zagitta/gpu-unlock` пишет ровно те же значения
для `10de:248a`; это уже зафиксировано в проекте (`docs/PERFORMANCE-LEVERS-2026-12.md`
§2.1). `0x00504204` (SM issue-rate modifier) = 5 —
максимум/сток разблокированного consumer-состояния.

### 3.2. Render и Quadro — добавлено в этой загрузке

Живые значения:

```text
0x823800 = 0xffffffff   render mask #1
0x823B04 = 0xffffffff   render mask #2
0x823830 = 0x00000004   GFX_SPEED_SELECT (лестница 0x1..0x7 измерена; 0x4 — пик)
0x823808 = 0x03900888   FEAT_OVR_QUADRO (записано 2026-12-31)
0x823814 = 0x00000300   FEAT_READOUT_0 (smooth=QUADRO poly=QUADRO twosided=QUADRO tfq=ON ttu=ON)
```

(Бит `SM_TTU` в `FEAT_READOUT_0` — это поле Quadro-оверрайда; аппаратный
RT/TTU он не включает, см. §3.3.)

`0x823808` было `0x01100380`/`READOUT_0=0x00000033`. Запись выполнена
`ssdiag.exe --raw-io --target-offset 0x00823808 --value 0x03900888` (readback
OK), затем подтверждена после CUDA-нагрузки. В живом OpenGL-бенчмарке
(`bench_safe.py`, после прогрева до P0): `baseline_flat_tris=9944,0`,
`smooth_lines=4210,1`, `polymode_wire=5605,2`, `twosided_lit=8016,0`,
`cad_twosided_smooth_wire=2349,2` fps — совпадает с состоянием B из
`docs/QUADRO-BENCH.md` (9850,2 / 4230,1 / 5654,0 / 7758,1 / 2350,8) и
многократно выше стока A (1272,3 / 80,2 / 5529,1 / 424,7 / 54,4).

**Граница:** это volatile-состояние текущей загрузки. На ESP установлен
следующий boot-образ `unlock_fullprobe.efi` с `-DFX_QUADRO_OVR=1` (см. §4),
поэтому Quadro будет применяться и в следующих загрузках, пока на ESP не
вернут релиз. Ровно тот же override есть в релизе 1.0.1 (`3E1E2FB3…`,
PASS-лог `esp-log-esp-quadro-r0.txt`).

Оговорка по воспроизводимости: пересборка текущего HEAD с
`-DFX_QUADRO_OVR=1` даёт `FA8FA345EDD2C9EF1D8749D840A917CF` (706560 байт), а
опубликованный 1.0.1 — `3E1E2FB3D72777428CE8B9E1C23309AA` (707584 байт):
бинарник 1.0.1 побайтово из этого checkout не воспроизводится, хотя
дизассемблированный QDRV-блок выполняет те же записи/проверки. Release-цель
без Quadro воспроизводится байт-в-байт (`38E954E1…`, 705536 байт).

### 3.3. RT / TTU — новое: hardware RT НЕ подтверждён

Прежняя формулировка «RT cores on active 30 SM work» (коммит `a62eb6c`,
`docs/GAME-BENCH-LOG.md`) **не доказана** и противоречит измеренным гейтам.
Факты:

- `OPT_SM_TTU_EN` по заголовкам nvgpu для GA100/GA10B —
  `fuse_opt_sm_ttu_en_r() = 0x00820168`; на карте читается **`0x00820168 = 0`**
  (соседние слова `0x820160/164/16c = 1`). Turing-адрес `0x00021168`
  сдвинут на GA10x в блок `0x00820xxx`; в дереве параллельно читается и
  `0x00821168 = 0` — это другое слово.
- D3D12 после живого Quadro override: `d3d12_raytracing_tier=10`
  (**DXR 1.0**, RGS/TraceRay; не 1.1/RayQuery). То же было до override.
- Vulkan после живого Quadro override: `VK_KHR_ray_tracing_pipeline` и
  `VK_NV_ray_tracing` есть, **`VK_KHR_ray_query` отсутствует**.
- Запись `0x00820168 <- 1` через `ssdiag --raw-io` отброшена:
  `readback MISMATCH 0x0 (dropped or masked - PLM filter?)`.
- Независимый разбор CMP 40HX (`shelejonok/cmp40hx-rt-unlock`,
  `Cyridd/cmpunlocker` docs `RT_CORES.md`): D3D12 DXR 1.0 `TraceRay`/RGS
  имеет программный fallback и работает даже без RT-ядер (Pascal), а
  аппаратный признак — именно inline RayQuery / `VK_KHR_ray_query` /
  DXR 1.1. На CMP 40HX аппаратный TTU включается записью
  `OPT_SM_TTU_EN=1` только после обхода `DISABLE_SW_OVERRIDE` через
  re-sense Row 0/1 (на GA104 этот re-sense заблокирован `0x821058=1`).
- Следовательно, игровой RT-прогон Cyberpunk 2077 RT Medium (8,75 fps ×3)
  доказывает лишь работоспособность DXR 1.0/программного пути без падений,
  а не работу аппаратных RT-ядер. Для аппаратного RT нужен тот же обход
  DSOV/fuse, что и для SM, либо принятая запись в OPT-тень `0x820168`.
- **Результат проверки 2026-12-31:** `MEDIA_PROBE` выполнил V67-выстрелы в
  OPT-тени media-полей — оба `UNCHANGED` (`DSOV=1`, `0x821058=1`,
  `FUSEWDATA_PLM=0xFFFFFF8F`); после загрузки `ssdiag` по-прежнему читает
  `0x820168=0` и `0x821168=0`. Host-запись `0x820168 ← 1` тоже отброшена.
  Запись OPT-теней на этой карте закрыта и для TTU.
- **Контраст с CMP 90HX (GA102):** `NanChi765/CMP-90HX-GEN3-Research`
  (2026-12-28) сообщает, что на 90HX `0x823808=0x03900888` (`SM_TTU=1`) →
  `0x823814=0x300` даёт `D3D12_RAYTRACING_TIER_1_2`. На нашей 70HX тот же
  QDRV, применённый **до** загрузки Windows (прогон `unlock_fullprobe.efi`),
  оставляет `d3d12_raytracing_tier=10` и без `VK_KHR_ray_query` (зонды этой
  загрузки: `out/research-2026-12-31/stage1_d3d-after-fullprobe-boot.txt`,
  `vulkan-rt-capabilities-after-fullprobe-boot.txt`). Значит, различие именно
  в fuse-состоянии GA104 (`0x820168=0`), а не в тайминге записи.
- Полный обзор новых проектов и непроверенных механизмов (2026-12-31):
  [`NEW-PROJECTS-GLOBAL-SEARCH-2026-12-31.md`](NEW-PROJECTS-GLOBAL-SEARCH-2026-12-31.md).

### 3.4. SM / GPC / TPC — 30 из 48, software закрыт

Живые данные (`ssdiag-full.txt`):

```text
STATUS_OPT_GPC 0x820c1c = 0x43   OPT_GPC_DISABLE 0x820350 = 0x3
OPT_TPC_GPC0..5 0x820760.. = 0f 0f 01 00 00 00
STATUS_TPC_GPC0..5 0x820c38.. = 3f 3f 31 30 30 30
CTRL_TPC 0x820838.. = 0 0 0 0 0 0    RECONF 0x820788.. = 0    OVR 0x820a40.. = 0
```

Это 15/24 TPC = 30/48 SM. Что уже проверили и почему повторять нельзя без
нового механизма:

- host/V67 shadow-запись `0x820768: 1→0` — `UNCHANGED` (Phase 2a/2b;
  `docs/SM48-RESEARCH.md`);
- SW-IFF replay (WRITE и MODIFY, 62/63 слота) — `ARMED`, но SM=30/STATUS
  `0x31`; mini-replay подтвердил, что replay исполняется (ломается fwsec),
  значит не коммитятся именно OPT-записи при `DSOV=1` (Phase 4);
- внешние GA104-данные: #404 (GA104 `2484`, 6/27/59 записей, 13/13 PLM
  открыты, `0x821058=1`, OPT-shadow напрямую дропается), #169 (GA104
  `2484`, `CMD_SENSE_CTRL` no-op, `DEBUGCTRL` не защёлкивается), #444
  (GA104M), #482 (2026-12-31, GA104 `2487`, запрос на TPC-edit при
  `0x821058=1`);
- SW-IFF canary на GA102/G104 закрыт отрицательно; статический аудит FWSEC/
  DevInit не нашёл ссылок на `FUSECTRL`/`DSOV`/`0x821058`/`OPT_TPC_DISABLE`
  (physicsdolphin/nv-uefi-unlocker, issue #169, comment 8177155243,
  2026-12-29);
- `RECONF`-маршрут неприменим: `reconf_fused=0` для всех GPC; OVR отменяет
  только plain RECONF.

Механизм: `0x821058=1` аппаратно запрещает re-sense строк 0/1, поэтому запись
OPT-теней не коммитится в floorsweep. Потолок карты — 48 SM (все 9 выключенных
TPC — OPT-биты, defective/CP-признаков нет), но для этого нужен VFI/FF-burn
(см. §5).

### 3.5. L2 — 2 из 4 МБ, boot-static

`ssdiag-full.txt`:

```text
L2_CANDIDATE 0x00821200 = 0x000000c3   L2_SW_MASK 0x00822080 = 0
L2_EFF_MASK  0x00822900 = 0x000000c3
LTC[0..7]: 2/4 slices (0x0d44/0x3244), LTC[8..11]: FLOORSWEPT
LTCNT_LO/HI/SRC = 8
CUDA l2CacheSize = 2097152 bytes
```

Это отдельная per-LTC маска слайсов, а не следствие выключения GPC/FBP;
`L2_SW_MASK=0` — software-маской не задаётся. Публичный контрпример
L2-resurrection (aajax) отрицательный. Нужен fuse/VFI-путь.

### 3.6. Media — NVENC/NVDEC fused off; NVJPG архитектурно отсутствует

Живые данные:

```text
OPT_NVDEC_DISABLE 0x820378 = 1   NVDEC_DEFECTIVE 0x8205e0 = 1   STAT_NVDEC 0x820c24 = 3
OPT_NVENC_DISABLE 0x820414 = 1   NVENC_DEFECTIVE 0x8205dc = 0   STAT_NVENC 0x820d68 = 1
OPT_NVJPG_DISABLE 0x820370 = 0   NVJPG_DEFECTIVE 0x8205bc = 0   STAT_NVJPG 0x820c0c = 1
OPT_OFA_DISABLE   0x8202d8 = 1   STAT_OFA 0x820e34 = 1
OPT_NVLINK_DISABLE 0x820684 = 1  STAT_NVLINK 0x820db8 = 1
```

- NVENC/NVDEC: OPT+DEFECTIVE, RM не создаёт NVDEC0-классы (dartraiden#568).
  Ветка проекта добавила `MEDIA_PROBE` — V67-попытку очистить OPT-тени
  `0x820378`/`0x820414`. **Прогон 2026-12-31 (`unlock_fullprobe.efi`,
  `out/esp-log-fullprobe-r0.txt`):**
  `MEDIAPROBE GATES en_sw=0x1 dsov=0x1 fuwdata_plm=0xFFFFFF8F
  resense=0x1 ttu_cand_21168=0x0 nvjpg_dis=0x0`;
  `MEDIAPROBE V67WR NVENC addr=0x00820414 rb=0x00000001 status=0x00000001
  res=UNCHANGED`;
  `MEDIAPROBE V67WR NVDEC addr=0x00820378 rb=0x00000001 status=0x00000003
  res=UNCHANGED`.
  После загрузки `ssdiag` подтверждает те же значения (`0x820378=1`,
  `0x820414=1`). Media-банк закрыт измерением.
- NVJPG: это не fuse-разблокировка. По документации nvJPEG аппаратный
  JPEG-декодер есть только на Ampere A100/A30, Hopper, Ada, Blackwell и
  Jetson Thor; на GA10x он отсутствует. Живой зонд
  `nvjpegGetHardwareDecoderInfo` вернул `engines=0 cores=0`,
  `nvjpegGetHardwareEncoderInfo` — `engines=0`,
  `nvjpegCreateEx(NVJPEG_BACKEND_HARDWARE)` — `rc=7
  (NVJPEG_STATUS_ARCH_MISMATCH)`. Software-backend'ы (DEFAULT/HYBRID/
  GPU_HYBRID/GPU_HYBRID_DEVICE) декодируют 98×146 JPEG с `checksum=1318874`.
- OFA/NVLink на GA104 выключены/отсутствуют; не являются объектом разблокировки.

### 3.7. Display — нечего разблокировать

`DISPLAY_DISABLE 0x82037c = 1`, `STAT_DISPLAY 0x820c04 = 1`,
`DISP_HEAD_DISABLE 0x820418 = 0`, `STAT_DISP_HEAD 0x820c08 = 0xf`.
`nvidia-smi`: `Display Active: Disabled`, `Display Attached: No`,
у карты **нет физических видеовыходов** (CMP 70HX спроектирована без них).
Даже снятие fuse не даст порт.

### 3.8. PCIe Gen2/Gen3 и ReBAR

Живое состояние:
```text
cfg LNKCAP 0x00453D01 = Gen1 x16 max (device)
cfg LNKSTA 0x00001101 = Gen1 x16 current
cfg LNKCTL2 = 1 (TLS Gen1), LNKCAP2 = 0x2
BAR0 LINK_CAP 0x88084 = 0x00453D01, LNKSTA mirror 0x11010140
nvml: pcie.link.gen.current=1, max=2, width 16/16; Device Max=1, Host Max=3
H2D 3.33 ГБ/с, D2H 3.34 ГБ/с (Gen1 x16 практический)
```

- **Gen2**: `OPT_PCIE_BOOT_GEN23_DISABLE 0x0082057c = 1`,
  `OPT_PCIE_BOOT_GEN3_DISABLE 0x00820580 = 1`,
  `GEN3_SPEED_DISABLE 0x00820250 = 1`, `PCIE_MAGIC_D 0x00820520 = 0x16e80000`
  (bit25=1). Серия E-A…E-P и post-OS прогоны xgate15/registry A/B показали:
  policy и TLS=2 на обоих концах встают, отражения `LNKCAP/LNKCAP2`
  переворачиваются, но LTSSM не тренирует Gen2 — OTP-sense на уровне
  DevInit/LTSSM (тот же класс стены, что `0x821058` для SM). См.
  `docs/GEN3-SM-RESEARCH-2026-12-30.md`.
- **Gen3** требует дополнительно снять `GEN3_SPEED_DISABLE` и `MAGIC_D` bit25;
  без fuse-обхода не рассматривается.
- **ReBAR**: в конфиге устройства **нет** extended capability `0x15`
  (`config-space ReBAR: no 0x15 capability`); BAR1 = 64 МБ
  (`nvidia-smi`, `[FAIL] ReBAR ... aperture=64 MiB live_idx=6`);
  upstream root port prefetch window = `0x2ff8000000..0x2fffffffff`
  (2 ГиБ). Даже если бы карта объявила 8 ГиБ BAR1, он не помещается в окно
  материнской платы. В Windows `can_rebar=no`. Read-only `RBPROBE` в
  `unlock_fullprobe.efi` выполнен 2026-12-31 и дал то же pre-OS состояние:
  `RBPROBE BEGIN format=1 read-only bdf=02:00.0`,
  `RBPROBE STATE command=0x00100006 bar1=0x2FF8000000 raw=F800000C/0000002F
  type64=1 bar3=0x2FFC000000 raw=FC00000C/0000002F type64=1`,
  `xve88724=0x26 xve88bbc=0x400 xve88bc0=0x601 xve88dcc=0x80000000`,
  `rebar_cap=absent`,
  `RBPROBE VERDICT REJECT no_bar1_rebar_capability`. BDF `02:00.0` здесь —
  нумерация UEFI (в Windows та же карта `01:00.0`). Write-эксперимент
  остаётся заблокированным.

### 3.9. Память

8 ГБ, 256 бит, GDDR6X 9501 МГц, теор. 608,3 ГБ/с. Наш D2D copy
`244,9 ГБ/с` учтённых байт (~490 ГБ/с трафика) за 10×256 МиБ; Stage 1 давал
282,5 ГБ/с учтённых (~565 ГБ/с трафика) на своём ядре — нормальное
соответствие 256-битной шине. FBPA/FBP disable/defective = 0, память цела;
скрытых стеков HBM/памяти нет (это GDDR6X, 8 ГиБ физически). 16 ГБ — только
аппаратная замена микросхем.

### 3.10. Частоты, питание, FP64

- `nvidia-smi`: Max Clocks Graphics/SM **1545 МГц**, Memory **9501 МГц**;
  Power Limit 100–220 Вт (current 220); Clocks Event Reasons — все Not Active;
  под нагрузкой (наши CUDA-бенчи) — `1545 МГц`, `9501 МГц`, ~75 Вт,
  `P0`, 35 °C, без троттлинга. В игре — ~129–135 Вт (медиана), в llama —
  пик 185 Вт, т.е. запас до 220 Вт есть.
- `nvmlDeviceGetGpcClkMinMaxVfOffset` на Windows 616.92 — `rc=3
  NOT_SUPPORTED`; `GetPowerManagementLimitConstraints` — 100/220/220 Вт.
  Прежний диапазон `[-1000..+1000]` из WSL оказался синтетикой shim'а
  (GEN3-SM-RESEARCH, приложение 2). MSI Afterburner установлен, профиль
  карты стоковый (`PowerLimit=100`, `CoreClkBoost=0`, `MemClkBoost=0`).
  Разгон через Afterburner/NVAPI в этом сеансе не применялся: это не fuse-
  unlock и требует отдельного A/B с VRAM-тестом.
- **FP64 измерено:** `bench_fp.exe` (CUDA 13.3, sm_86), после прогрева
  до P0:
  `FP32_FMA_TFLOPS=10.839`, `FP64_FMA_TFLOPS=0.185`,
  `FP64_FP32_RATIO=0.0171 (1:58.5)`. Теоретика при 1545 МГц:
  FP32 = 30 SM × 128 × 2 × 1,545 ГГц = **11,87 TFLOPS**; FP64 = 30 SM × 2 ×
  2 × 1,545 ГГц = **0,185 TFLOPS** (1:64). Измеренный FP64 совпадает с
  1:64-трактом; это не селектор, а ширина кремния. Селектор DP уже на
  максимуме (`READOUT_1 → 0`).

### 3.11. Драйвер и внешняя экосистема (на 2026-12-31)

- На машине установлен `nvlddmkm.sys` 113 939 360 байт,
  SHA-256 `1F0D932D…` — это профиль R0 из `docs/GR-DRIVER-PATCH.md`
  (616.92 + NVIDIA-patcher). Патч R1–R3 (GR) проверялся и не дал прироста
  (52,057 против 52,056 fps).
- `nvdriver/nvdriver` (#2669, #773, #3093): VFIO/compute на 70HX подтверждён,
  но GR для Ampere Mining — 25 % (offline), игрового/полного анлока нет.
- `nvdriver-windows`: по аудиту 2026-12-23 «no unlock is delivered yet».
- `ForgeMiner` `--cmp-unlock-v2` (2.1.3+) заявляет one-boot unlock для CMP
  50HX/70HX/90HX: это тот же класс volatile compute-анлока (fuse-shadow, не
  VBIOS/OTP); новых SM/L2/media/Gen2 он не даёт.
- `Icyoung/cmpunlocker tools/gr_unlock`: для 70HX — только драйверный GR-патч,
  NVPermissive helper только 90HX; NVENC/RT/Gen2 не восстанавливает.
- `physicsdolphin/nv-uefi-unlocker`: PR #372 (Quadro) — единственный новый
  аппаратный рычаг; #404/#169/#444/#482 подтверждают стену `0x821058`/DSOV на
  GA10x. PR #444 — карта XVE/AON-дверей (ReBAR/AVFS), на GA104 не проверялась.
- CMP 170HX-специфичные RIR/FF-burn-рецепты неприменимы: это GA100 10/8 ГБ
  (у 8 ГБ карт RIR-слоты заняты, а `OPT`/DSOV защищены).
- Свежий обзор 36 коммитов `physicsdolphin/nv-uefi-unlocker` за 24 часа
  (2026-12-30 07:30Z — 2026-12-31 07:30Z) и их применимости к CMP 70HX:
  [`UPSTREAM-REVIEW-2026-12-31.md`](UPSTREAM-REVIEW-2026-12-31.md). Новых
  механизмов для GA104 там нет; реальные изменения касаются Turing
  whole-GPC/`tpc_lock`, ReBAR/SBR, ACPI-патчей и предупреждений OVR — все они
  не применимы к нашей OPT-cut карте. Единственный операционный пункт — RTD3.

---

## 4. Что сделано в этом сеансе (файлы и действия)

### Код/инструменты

1. **`src/tools/bar0-read.py`**:
   - исправлен ошибочный адрес `GFX_SPEED_SELECT`: было `0x00823B30`
     (читалось `0xBADF5040`), стало `0x00823830`;
   - добавлены read-only поля media/TTU/fuse/L2
     (`0x820350`, `0x820378`, `0x820414`, `0x820370`, `0x820c24`,
     `0x820d68`, `0x820c0c`, `0x820168`, `0x821168`, `0x821058`, `0x820040`,
     `0x820084`, `0x820070`, `0x821200`, `0x822080`, `0x822900`).
2. **`out/read-log.ps1`**: в `$keyPrefixes` добавлен `MEDIAPROBE` (журнал
   сборки `MEDIA_PROBE=1`).
3. **`out/verify-log.ps1`**: добавлена опциональная проверка `MEDIAPROBE`
   (если блока нет — `Note`; если есть — требуются `BEGIN`, `GATES`, две
   строки `V67WR` или `REFUSED`), а ожидаемое число `WPR2 ESTABLISHED`
   теперь учитывает `+1` на каждый `MEDIAPROBE V67WR` (у каждого свой
   `early_unlock_path`; на прогоне fullprobe 3 + 2 = 5). Проверено на
   существующих release/Quadro логах (код 0), синтетическом логе и реальном
   `esp-log-fullprobe-r0.txt` (код 0).
4. **`out/install-esp.ps1`**: исправлен баг promote-режима — команда
   `bcdedit /setbootentryorder` не существует (exit 1 «An unknown command was
   specified») и в promote, и в `-Remove`. Добавлена функция
   `Get-FwDisplayOrder`, которая читает `{fwbootmgr}` `displayorder`, а установка
   использует `bcdedit /set {fwbootmgr} displayorder ...`, сохраняя все
   существующие записи и поднимая «CMP 70HX Unlock» на первое место.
   Проверено на живой BCD: все три записи (`{723d4242…}`, `{bootmgr}`,
   `{723d4241…}`) сохранены, установка релиза 1.0.1 завершилась кодом 0.
5. **`src/build.sh`**: добавлена опциональная цель `FULL_PROBE=1` →
   `unlock_fullprobe.efi` (`-DMEDIA_PROBE=1 -DFX_QUADRO_OVR=1
   -DREBAR_PROBE=1 -DFX_DIAG_GR_TOPOLOGY=1`), по умолчанию не собирается,
   релиз не меняет. Release-сборка из HEAD проверена: `38E954E1…`, 705536 байт.
   `unlock_fullprobe.efi`: MD5 **`74039352B4EFF4CC906639E14F0BB256`**,
   **718848 байт**, GCC 12.5.0, маркеры профиля/GFX/G2RMS/G2RCC/ESPLOG/
   70HXLOG.DAT/QDRV/MEDIAPROBE/RBPROBE на месте, профиля 90HX нет.
6. **`out/research-2026-12-31/`**: сырые логи всех живых измерений и README
   с точными командами (см. §2 и §3); `out/esp-log-fullprobe-r0.txt` —
   аппаратный журнал комбинированного образа.

### Железо

- Прочитано полное состояние карты (`ssdiag 0.9.14`, `nvml-census.py`,
  `bar0-read.py`, `pci-config-dump.py`, `nvidia-smi -q`).
- Выполнен и подтверждён живой Quadro override (`0x823808=0x03900888`,
  `0x823814=0x300`), подтверждён OpenGL-бенчмарком.
- Измерены FP64/FP32 и D2D copy; выполнен nvJPEG hardware-зонд; проверен
  TTU fuse (`0x820168=0`, запись отброшена); выполнена проба D3D12/Vulkan
  RT-возможностей.
- Собран `unlock_fullprobe.efi` и установлен на ESP через
  `out\install-esp.ps1 -BootNextOnly -AllowNewBuild` (манифест
  `esp-install-manifest-20261231-084358.txt`, бэкап BCD
  `esp-bcd-backup-20261231-084358.bcd` в Windows-копии `out\`).
  Он сохранял ожидавший эксперимент `MEDIA_PROBE`, добавлял
  `FX_QUADRO_OVR=1` и read-only `REBAR_PROBE`.
- **Перезагрузка и прогон 2026-12-31 10:09:** `unlock_fullprobe.efi`
  загрузился, журнал снят
  (`out\pull-log.ps1 -EspFile -Tag fullprobe-r0`) в
  `out/esp-log-fullprobe-r0.txt` (160 967 байт, SHA-256
  `296BB834A9A166CCABC9C1E71E5213388E8A0FC0CA90DCE346F6D09B88397B48`) и
  прошёл `out\verify-log.ps1` с кодом 0 (`ПРИЁМКА ПРОГОНА ПРОЙДЕНА`),
  `TIME final` = 7936 мс. Ключевые строки:
  `QDRV SET old=0x01100080 -> 0x03900888 READOUT_0 0x00000033 -> 0x00000300`,
  `MEDIAPROBE V67WR NVENC ... res=UNCHANGED`,
  `MEDIAPROBE V67WR NVDEC ... res=UNCHANGED`,
  `RBPROBE VERDICT REJECT no_bar1_rebar_capability`,
  `GRTOPO PRE` = `GRTOPO POST`, `END   ---- end of log ----`.
  После загрузки Windows `ssdiag` подтверждает `0x823808=0x03900888`,
  `0x823814=0x00000300`, `SS0=0x88888888`, `SS1=0x00000008`,
  `GFX_SPEED_SELECT=0x4`, media-фьюзы без изменений
  (`out/research-2026-12-31/ssdiag-after-fullprobe.txt`).
- **Финальная установка релиза:** после сбора лога на ESP через
  `out\install-esp.ps1 -AllowNewBuild -EfiPath ...\cmp70hx-unlock-1.0.1.efi`
  установлен релиз 1.0.1 `3E1E2FB3D72777428CE8B9E1C23309AA` (707584 байт,
  Quadro override). Установка завершилась кодом 0 после исправления
  `Get-FwDisplayOrder`/`displayorder`; `70HXLOG.DAT` обнулён.
  После этого машина перезагружалась несколько раз: свежие логи
  `esp-log-release101-vbios-stock.txt` (4828 мс),
  `esp-log-release101-fgpc100.txt` (4834 мс),
  `esp-log-release101-fgpc200.txt` (4823 мс),
  `esp-log-release101-fgpc300.txt` (4833 мс),
  `esp-log-release101-fgpc350.txt` (4826 мс) — все `verify-log.ps1` код 0.
  Дополнительно проверен registry VBIOS override: +350 МГц PASS (1890 МГц,
  Cyberpunk 59,830 fps медиана), +400 МГц FAIL; см.
  [`PLAN-VBIOS-OVERRIDE-2026-12-31.md`](PLAN-VBIOS-OVERRIDE-2026-12-31.md).

---

## 5. Что осталось (и что для этого нужно)

1. **Сделано 2026-12-31:**
   - `unlock_fullprobe.efi` загружен на железе, журнал
     `out/esp-log-fullprobe-r0.txt` прошёл `verify-log.ps1` (код 0).
     `MEDIAPROBE` для NVENC/NVDEC — `UNCHANGED`; `RBPROBE` —
     `REJECT no_bar1_rebar_capability`; `QDRV` — `SET`, `READOUT_0=0x300`;
     `GRTOPO PRE==POST`, SM=30/48.
   - На ESP установлен финальный релиз 1.0.1 (`3E1E2FB3…`, Quadro) с
     исправленным promote-путём установщика.
2. **Осталось для финального подтверждения текущей установки:**
   перезагрузить машину и снять свежий журнал релиза 1.0.1:
   ```powershell
   powershell -ExecutionPolicy Bypass -File out\pull-log.ps1 -EspFile -Tag release101-r0
   powershell -ExecutionPolicy Bypass -File out\verify-log.ps1 out\esp-log-release101-r0.txt
   ```
   Ожидается обычный 4.8-секундный release-прогон с `QDRV SET` и 3×
   `WPR2 ESTABLISHED`; для того же MD5 `3E1E2FB3…` это уже подтверждено
   `out/esp-log-esp-quadro-r0.txt`.
3. **Настоящие аппаратные ограничения** (если когда-либо появится вторая карта):
   VFI (кратковременное проседание NVVDD в момент fuse sense) → `DSOV=0` и
   `0x821058=0` → volatile SW-IFF/OPT-записи → FF-burn. Для GA104 публичного
   goldilocks-окна нет; на GA102 5000+ выстрелов не дали ни одного попадания.
   Без второй карты это запрещено.
4. **Что осталось непроверенным и не является unlock'ом**: BIOS-настройка
   PCIe slot = Gen2 (G2; требует ручного BIOS и холодного старта, эффект
   сомнителен при OTP-sense), разгон через MSI Afterburner (не fuse-unlock;
   VF-offset через NVML недоступен). `REBAR_PROBE` и `MEDIA_PROBE` уже
   выполнены и закрыты отрицательно.

---

## 6. Источники внешних утверждений (проверено 2026-12-31)

- `physicsdolphin/nv-uefi-unlocker`:
  [issue #404](https://github.com/physicsdolphin/nv-uefi-unlocker/issues/404)
  (`SECURE_FUSE_RESENSE_DISABLE=1`, GA104 `2484`/GA102, 6/27/59 записей),
  [issue #169](https://github.com/physicsdolphin/nv-uefi-unlocker/issues/169)
  (GA104 `2484`: `CMD_SENSE_CTRL` no-op, `DEBUGCTRL` не защёлкивается; clean
  SW-IFF canary на GA102/GA104),
  [issue #482](https://github.com/physicsdolphin/nv-uefi-unlocker/issues/482)
  (GA104 `2487`, 2026-12-31, запрос TPC-edit при `0x821058=1`),
  [PR #372](https://github.com/physicsdolphin/nv-uefi-unlocker/pull/372)
  (Quadro `0x823808`, GA102), [PR #444](https://github.com/physicsdolphin/nv-uefi-unlocker/pull/444)
  (XVE/ReBAR/AON-двери, GA102).
- `OE4T/linux-nvgpu` GA100/GA10B `hw_fuse_*.h`:
  `fuse_opt_sm_ttu_en_r() = 0x00820168U`,
  `fuse_opt_feature_fuses_override_disable_r() = 0x008203f0U`.
- `shelejonok/cmp40hx-rt-unlock`, `docs/RT_CORES.md`:
  `OPT_SM_TTU_EN`, различие DXR 1.0 software fallback и аппаратного RayQuery.
- `Cyridd/cmpunlocker`, `docs/rt-cores.md` и
  `docs/research/PCIE_GEN3_CMP40HX_RESEARCH.md`: `OPT_SM_TTU_EN`, fuse-карта
  TU106.
- NVIDIA nvJPEG documentation, *1.5. Hardware Acceleration*:
  аппаратный JPEG decode только на Ampere A100/A30, Hopper, Ada, Blackwell,
  Jetson Thor; GA10x не входит.
- `Consensus-Protocol/cmp170hx`, `docs/hardware/fuses-and-otp.md`: полный
  инвентарь `0x00823800..0x0082382C` (`FEAT_OVR_ECC_PLM`, `FEAT_OVR_PLM`,
  `FEAT_OVR_QUADRO`, `FEAT_OVR_ECC`, `FEAT_OVR_ECC_1`, `FEAT_READOUT_0/1/2`,
  `FEAT_OVR_SM_SPD`, `FEAT_OVR_SM_SPD_1`, `FEAT_OVR_ROW_REMAP`, `FEAT_OVR_ECC_2`).
- CMP Wiki: *Full SM unlock* (GA100 only), *RIR fuse burn* (10 GB GA100,
  8 GB без свободных RIR-слотов), *Other CMP cards and other NVIDIA GPUs*
  (Icyoung `gr_unlock`, dartraiden NVIDIA-patcher), *Unlock without bricking*.
- `0xHashRaptor/ForgeMiner`, wiki *CMP unlock* (`--cmp-unlock-v2`, one-boot
  fuse-shadow unlock 50HX/70HX/90HX, без VBIOS/OTP).
- `nvdriver/nvdriver` #2669, #773, #3093 (CMP 70HX VFIO/compute, GSP-RM
  580.178.04; графический анлок не заявляется).
- `Zagitta/gpu-unlock` (v2.0.0): `SS0=0x88888888`, `SS1=0x8` для
  `10de:248a` (уже совпадает с релизом).
- TechPowerUp GPU Database, *NVIDIA CMP 70HX*: GA104-100-A1, 30 SM,
  GDDR6X 8 ГБ / 256 бит, нет видеовыходов.

---

## 7. Разграничение статусов

| Статус | Что относится к этому отчёту |
|---|---|
| **Собрано** | `unlock_fullprobe.efi` `74039352…` (718848), release 1.0.1 `3E1E2FB3…` (707584), release `38E954E1…` (705536) |
| **Записано и сверено** | `unlock_fullprobe.efi` был установлен и загружен; финально на ESP записан релиз 1.0.1 `3E1E2FB3…` (MD5 сверен), `displayorder` сохранён, установщик вернул код 0 |
| **Загружено на железе** | `unlock_fullprobe.efi` — да, 2026-12-31 10:09, 7936 мс; релиз 1.0.1 `3E1E2FB3…` после переустановки — да, многократно, включая загрузки с VBIOS override +100/+200/+300/+350 |
| **Журнал прошёл verify-log** | да: `out/esp-log-fullprobe-r0.txt`, `esp-log-release101-vbios-stock.txt`, `esp-log-release101-fgpc100.txt`, `esp-log-release101-fgpc200.txt`, `esp-log-release101-fgpc300.txt`, `esp-log-release101-fgpc350.txt` — все код 0; ранее — `esp-log-bootnext-r4.txt` и `esp-log-esp-quadro-r0.txt`, код 0 |
| **Проверено вживую (in-OS)** | SS0/SS1/GFX=4/PLM читаются; Quadro override `0x823808=0x03900888`/`0x823814=0x300` применён (live и в boot fullprobe; после загрузки Windows readback `0x300`); fp32/fp64, nvJPEG, TTU, D3D12/Vulkan RT, PCIe/ReBAR, media-фьюзы прочитаны; `MEDIAPROBE` = `UNCHANGED` |
