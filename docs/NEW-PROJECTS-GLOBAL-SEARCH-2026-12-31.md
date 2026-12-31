# Глобальный поиск новых проектов разблокировки CMP 70HX — 2026-12-31 (повторный)

Дата: **2026-12-31**. Цель: найти новые/непроверенные проекты и механизмы
разблокировки CMP 70HX (`10de:248a`, GA104, 8 ГБ) везде, где есть публичные
данные: GitHub (репозитории, issues, PR, коммиты), cmp.wiki, NVIDIA docs,
TechPowerUp и т. п.

Инструменты: GitHub REST API (поиск репозиториев/issue/PR/коммитов),
shallow-клоны публичных репозиториев, `raw.githubusercontent.com`; живая
проверка на целевой карте — `stage1_d3d`, `vulkaninfo`, `ssdiag 0.9.14`.
Никаких новых записей в GPU в этом обзоре не делалось (только чтения).
Сырые выводы — в [`../out/research-2026-12-31/`](../out/research-2026-12-31/README.md).

## Короткий ответ

**Нового проекта, который даёт CMP 70HX дополнительные аппаратные возможности
(48 SM, 4 МБ L2, NVENC/NVDEC, hardware RT/TTU, PCIe Gen2/Gen3, display),
не найдено.** Найдено:

1. **Новый механизм — сохранение разблокировки через ACPI S3 sleep** в
   `BrightRaider/universal-gpu-unlock` (DXE-драйвер через `Driver####` +
   trampoline на Real FACS). Для CMP 70HX (`0x248A`) **не поддержан**: его
   device ID отсутствует в списке. Потенциально переносимый механизм, не
   готовое решение.
2. **Новый механизм — VBIOS override через реестр драйвера без прошивки SPI**
   в `Panchovix/nvidia-windows-vbios-vix-loader` + `nvidia-vbios-vix-editor`
   (драйвер 616.56+, Ampere GA1XX). На GA104M (`10de:24DD`) успешно применён
   проектом `CFK-Nem0/Legion-RTX3070M-150W-Unlocker` для изменения
   power-limit/OCP. Это **не fuse-unlock**: SM/L2/media/RT/TTU/Gen2 он не
   включит, но может быть рычагом для частот/лимитов/вентиляторов на 70HX
   (на 70HX не проверялся).
3. **Новое внешнее подтверждение по RT/GA102, не переносится на GA104:**
   `NanChi765/CMP-90HX-GEN3-Research` сообщает, что на CMP 90HX (GA102)
   `FEAT_OVR_QUADRO 0x823808=0x03900888` (`SM_TTU=1`) даёт
   `0x823814=0x300` и `D3D12_RAYTRACING_TIER_1_2`. На нашей CMP 70HX тот же
   `QDRV` (применённый **до** загрузки Windows в прогоне `unlock_fullprobe.efi`)
   оставляет `d3d12_raytracing_tier=10` (DXR 1.0), без `VK_KHR_ray_query`, а
   `0x00820168` (`OPT_SM_TTU_EN`) = `0`. Вывод: одного Quadro/SM_TTU override
   на GA104 недостаточно.
4. **`Yrun00/cmp70hx-linux-unlock`** — существующий Linux-набор под открытый
   драйвер 610.43.03, заявляющий compute/GFX/MME/**PCIe Gen2** на 70HX.
   Текущий релиз не прошёл полный аппаратный цикл (так написано в его
   `docs/VALIDATION.md`); Gen2-код пишет те же XVE/XP3G-policy-регистры, серию
   которых наш проект уже исчерпал с отрицательным результатом (xgate15).
   Не новое доказательство, но интересный непроверенный заявитель.

## 1. `BrightRaider/universal-gpu-unlock` — S3 sleep persistence

Ссылка: <https://github.com/BrightRaider/universal-gpu-unlock> (на 2026-12-31:
246 звёзд, последний push 2026-12-30T23:50Z, HEAD `71ac40a5`).

Что это: пре-OS UEFI-анлок tensor-rate (SS0/SS1) для RTX 20/30/40 с
установкой через постоянный UEFI DXE-драйвер `AdaUnlockDxe.efi` и S3-восстановлением.

Подтверждённые детали кода:

- `src/gpu_device_ids.h` — список `GU_AMPERE_DEVICE_IDS`: `0x2482`, `0x2484`,
  `0x2486`, `0x2487`–`0x2489`, `0x2414`, `0x24xx` laptop, а также CMP 40HX
  (`0x1F0B`) и CMP 50HX (`0x1E09`) в Turing. **`0x248A` (CMP 70HX) в списке
  нет**; CMP 90HX не поддерживается (в CHANGELOG ошибочная запись `0x2207`,
  которая на деле RTX 3070 Ti, удалена; `0x220D` в списке нет).
- `src/dxe_main.c` — драйвер `Driver####`; подписывает `ReadyToBoot` и
  `BootServices->StartImage`, вызывает unlock на раннем BDS/ReadyToBoot.
- `src/s3_facs.c` / `src/s3_resume.c`:
  - Tier 1: стандартный `EFI_ACPI_S3_SAVE_PROTOCOL` (Boot Script);
  - Tier 2: «ACPI FACS Shadow Trampoline» — копия resume-кода в ACPI NVS,
    подмена `FADT.FirmwareCtrl` на Shadow FACS и перехват
    `RealFACS.FirmwareWakingVector`; на пробуждении вызывается
    `GuS3ResumeDispatch`;
  - для Ampere/Ada resume-код сбрасывает SEC2, запускает booter и **перезаписывает
    только `SS0` (`0x82381c`) и `SS1` (`0x823820`)** с readback; PLM, render-маски,
    `GFX_SPEED_SELECT` и `QDRV` не восстанавливаются;
  - требуется BAR0 < 4 ГиБ (у нас `BAR0=0xF6000000` — условие выполнилось бы).
- Документация проекта заявляет, что S3-механизм проверен на части GeForce
  RTX 30/40, но **для CMP 70HX это не проверялось и не поддерживается**.

Вывод: механизм реальный и потенциально полезный (сохранение анлока после
S3-сна), но это не готовый анлок для 70HX; нужен порт и проверка полного набора
наших регистров. В текущем проекте S3-путь не реализован.

## 2. `Panchovix/nvidia-windows-vbios-vix-loader` + editor — VBIOS override через реестр

Ссылки:

- <https://github.com/Panchovix/nvidia-windows-vbios-vix-loader> (v0.5.1,
  2026-12-18; README обновлён в декабре 2026)
- <https://github.com/Panchovix/nvidia-vbios-vix-editor>
- <https://github.com/CFK-Nem0/Legion-RTX3070M-150W-Unlocker>
  (создан 2026-12-30)

Механизм:

- `vbios-loader load <rom>` пишет бинарный образ VBIOS (`REG_BINARY`) в
  драйверный ключ
  `HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\NNNN`
  (значение `vbios`) и удаляет старые `romOverride00..FF`; драйвер NVIDIA
  подхватывает override при следующем старте Windows. `unload` удаляет значение
  и возвращает исходное состояние. SPI-флеш карты не трогается.
- Требуется драйвер NVIDIA **616.56 или новее** (в README протестировано на
  621.01; у нас 616.92 — в заявленном диапазоне).
- `nvidia-vbios-vix-editor` (`nvbios.exe`/GUI) поддерживает Ampere GA1XX и умеет
  редактировать таблицы VBIOS.
- `CFK-Nem0/Legion-RTX3070M-150W-Unlocker` применяет это на **GA104M
  `10de:24DD`** (Lenovo Legion RTX 3070 Laptop): меняет `power_max_w`
  (`140 → 150 Вт`), `nvvdd_output_ocp_rated_ma` (`123 → 148 А`) и через
  NVAPI `ClientPowerPolicies` (`0x34206D86`/`0x70916171`/`0xAD95F5ED`)
  выставляет лимит мощности. Это подтверждает, что registry-override работает
  на кристалле GA104 (на ноутбучной реализации и другой плате).

Важно: **это не fuse-unlock.** VBIOS не обходит fuse-sense для SM/L2/media/RT/TTU/Gen2;
он может изменить только таблицы, которые драйвер загружает на старте: лимиты
мощности, boost/voltage/fan-кривые, возможно тепловые лимиты. Для нашей карты
это непроверенный рычаг производительности (потенциально — поднять boost выше
1545 МГц или power limit выше 220 Вт), но не способ получить 48 SM/NVENC/RT/Gen2.
Требуется дамп собственного VBIOS (GPU-Z/NVAPI), отдельный review и VRAM/игровые
A/B-тесты; повышение напряжения/мощности несёт риск повреждения карты.

## 3. `NanChi765/CMP-90HX-GEN3-Research` — RT через SM_TTU на GA102

Ссылка: <https://github.com/NanChi765/CMP-90HX-GEN3-Research> (2026-12-28).

Заявления авторов на CMP 90HX (`10de:220d`, GA102):

- `FEAT_OVR_QUADRO 0x823808 = 0x03900888` (`SM_TTU=1, TTU_OVR=1`) →
  `FEAT_READOUT_0 0x823814 = 0x00000300`; DirectX 12
  `CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS5)` возвращает
  **`D3D12_RAYTRACING_TIER_1_2` (`RaytracingTier = 12`)**;
- `NvReBar90HX.efi` поднимает BAR1 с 256 МиБ до 16 ГиБ (у 90HX существует
  extended capability `0x15`);
- PCIe Gen2 x16 достигнут, Gen3 программно недостижим — `DSOV=1`,
  `OPT_SECURE_FUSE_RESENSE_DISABLE=1` (то же, что у нас).

Проверка на нашей CMP 70HX (2026-12-31, загрузка `unlock_fullprobe.efi` с
`QDRV`, применённым **до** инициализации Windows-драйвера):

```text
0x823808 = 0x03900888
0x823814 = 0x00000300
0x820168 = 0x00000000   (OPT_SM_TTU_EN)
d3d12_raytracing_tier = 10   (D3D12_RAYTRACING_TIER_1_0)
VK_KHR_ray_query: отсутствует
```

То есть результат GA102 не переносится на GA104 CMP 70HX: одного `SM_TTU=1`
в `FEAT_OVR_QUADRO` недостаточно. Единственное объяснимое оставшееся различие —
`OPT_SM_TTU_EN` (0 на 70HX) и/или иная fuse-логика GA104; запись в OPT-тени
заблокирована `SECURE_FUSE_RESENSE_DISABLE=1`/DSOV (измерено: запись
`0x820168←1` отброшена, media-тени также `UNCHANGED`).

## 4. `Yrun00/cmp70hx-linux-unlock` — Linux-набор с заявленным Gen2

Ссылка: <https://github.com/Yrun00/cmp70hx-linux-unlock> (обновлён 2026-10-23).

- Пакет под NVIDIA **Open 610.43.03**: патчит ядерный модуль open driver и
  userspace-библиотеки, заявляет Compute/Tensor, GFX, MME и **PCIe Gen2** на
  `10de:248a`.
- `docs/VALIDATION.md` прямо говорит: полный hardware build/boot/recovery
  lifecycle текущего релиза не прогонялся; Gen2 x1/x2, suspend/resume и др. без
  завершённого validation record.
- Gen2-код (`overlay/kernel-open/nvidia/nv.c`, `nv_cmp70_gen2`) пишет те же
  поля `0x8841c`, `0x8c2c0`, `0x8c040`, `0x8872c`, затем TLS=2 на GPU и
  bridge, retrain и ждёт `LNKSTA` = 5.0 GT/s x4. Наша серия E-A…E-P и
  post-OS-прогоны xgate15 уже показали, что при `OPT_PCIE_BOOT_GEN23_DISABLE=1`
  линк остаётся Gen1, хотя отражения LNKCAP/LNKCAP2 переворачиваются.
  Следовательно, это скорее непроверенное заявление, чем новый механизм.
- MME-патч относится к `libnvidia-glcore.so`/`libnvidia-eglcore.so`
  610.43.03 (Linux); для Windows 616.92 в нашем аудите соответствующий паттерн
  отсутствует.

## 5. Прочие найденные проекты (кратко)

| Проект | Дата | Что делает | Вердикт для CMP 70HX |
|---|---|---|---|
| [`gfarhad93/cmp70hx-field-report`](https://github.com/gfarhad93/cmp70hx-field-report) | 2026-11-27 | 3× CMP 70HX: compute-unlock через патченный open kernel module, FP16 1.4→34.5 TFLOPS; прямо пишет, что 30 SM/3840 cores — OTP-маска и 48 SM не получить | Подтверждение, новых механизмов нет |
| [`1922708082/90HX-Studio`](https://github.com/1922708082/90HX-Studio) | 2026-12-22 | GUI-тулбокс 30/40/50/70/90/170HX. В README: 70HX — только «保留/无» (участвует в идентификации); firmware unlock только 40HX (Cyridd) и 90HX | Не полезно для 70HX |
| [`0xHashRaptor/ForgeMiner`](https://github.com/0xHashRaptor/ForgeMiner/wiki/CMP-unlock) | 2026-12-20/25 | `--cmp-unlock-v2`: one-boot volatile compute unlock 50/70/90HX через UEFI; без VBIOS/OTP | Тот же класс, что наш SS-анлок; доп. возможностей нет |
| [`aapon228666-alt/CMP-70HX-Check`](https://github.com/aapon228666-alt/CMP-70HX-Check) | 2026-12-12 | Windows x64 CUDA-диагностика CMP 70HX (SM, FP32, FP16 MMA) | Только диагностика |
| [`kai-inko/CMP70HX-90HX-Development`](https://github.com/kai-inko/CMP70HX-90HX-Development) | 2026-11-29 | Пустой/docs-only workspace, сам README говорит, что это не рабочий unlock | Ничего нет |
| [`vorken/unlatched-gpu-unlock`](https://github.com/vorken/unlatched-gpu-unlock) | 2026-12-01 | Windows KMDF lower filter + native UEFI интеграции Zagitta SS-анлока; тест на GA104 `249c`, ночью наблюдался `0x116` deadlock | Иной способ интеграции SS-анлока, не CMP 70HX; новых HW-возможностей нет |
| [`lemonaide152/gpu-unlock-3070-lhr`](https://github.com/lemonaide152/gpu-unlock-3070-lhr) | 2026-12-05 | UEFI pre-OS SS-анлок для GA104 `2488` (RTX 3070 LHR); S3/тёплый ребут не измерялись | Тот же SS-механизм |
| [`cheurteen/GPU-`](https://github.com/cheurteen/GPU-) | 2026-10-03 | Реверс VBIOS MSI RTX 3070 GA104: CERT20-стена, подтверждение canary-exploit на GA104, GSP-RM power policy | Полезный контекст по VBIOS/питанию, но нового анлока нет |
| [`BrightRaider/universal-gpu-unlock`](https://github.com/BrightRaider/universal-gpu-unlock) | 2026-12-30/31 | DXE `Driver####` + ACPI FACS trampoline для S3; SS0/SS1 только; поддержка RTX 20/30/40, CMP 40/50HX (Turing); `0x248A` нет | Новый механизм (S3), не готово для 70HX |
| [`Panchovix/nvidia-windows-vbios-vix-loader`](https://github.com/Panchovix/nvidia-windows-vbios-vix-loader) + [`editor`](https://github.com/Panchovix/nvidia-vbios-vix-editor) | 2026-10/12 | VBIOS override через registry `vbios`, без флеша; драйвер 616.56+; Ampere GA1XX | Новый perf-рычаг (частота/лимит/вентилятор), не fuse-unlock; на 70HX не проверено |
| [`CFK-Nem0/Legion-RTX3070M-150W-Unlocker`](https://github.com/CFK-Nem0/Legion-RTX3070M-150W-Unlocker) | 2026-12-30 | Применяет Panchovix-override на GA104M `24DD`: power 140→150 Вт, OCP 123→148 А, NVAPI power limit | Доказательство работы VBIOS override на GA104-кристалле; целевая карта — ноутбучная, не CMP 70HX |
| [`ArseniiGoPro10/cmp50hx-display-unlock`](https://github.com/ArseniiGoPro10/cmp50hx-display-unlock) | 2026-12-30/31 | CMP 50HX (TU102): display HDMI/DP, RT (`0x21168=1`), media shadows; требует пайки | Не применимо: TU102 и физические выводы; у 70HX нет портов |
| [`ioifly/CMP30HX-AllInOne-Unlocker`](https://github.com/ioifly/CMP30HX-AllInOne-Unlocker), [`pw066750-dotcom/cmp30hx-tu116-unlock`](https://github.com/pw066750-dotcom/cmp30hx-tu116-unlock), [`nie2100/40hx-unlock-recovery`](https://github.com/nie2100/40hx-unlock-recovery), [`cat3399/cmp40hx-display-unlock`](https://github.com/cat3399/cmp40hx-display-unlock) | 2026-12-30/31 | Turing TU116/TU106: re-sense Row 0/1, TPC, media, display, Gen3 | Не применимо: на GA10x Row-0/1 re-sense заблокирован `0x821058=1`/DSOV |
| [`nvdriver/nvdriver`](https://github.com/nvdriver/nvdriver) | 2026-12-31 | Linux-драйвер: VFIO/compute для 70HX, GR для Ampere Mining — вне scope; новые PR — Turing/BAR2/GP104 | Не даёт новых возможностей CMP 70HX |
| [`physicsdolphin/nv-uefi-unlocker` issue #424](https://github.com/physicsdolphin/nv-uefi-unlocker/issues/424) | 2026-12-30/31 | Владелец проекта отвечает: нет software CUDA-core unlock для CMP 90/70; GA104 не в TPC-EDIT die table; voltage glitching вне рамок UEFI-проекта | Подтверждает нашу стену |

## 6. Что можно проверить дальше (по убыванию пользы)

1. **VBIOS registry override (только производительность, не unlock)** —
   если нужен прирост FPS: снять VBIOS нашей карты (GPU-Z/NVAPI), проверить
   поддержку `vbios-loader status`, при необходимости изменить boost/power
   таблицы, проверить 3 прогонами Cyberpunk + VRAM-тестом + `pp512`.
   Это не откроет SM/L2/media/RT/Gen2 и не отменяет fuse-ограничения.
2. **S3 persistence** — адаптировать FACS/Driver####-подход BrightRaider к
   нашему набору регистров; для 70HX в текущем проекте не поддержано. Требует
   отдельной реализации и проверки.
3. **RT/TTU** — новых программных путей нет; для проверки аппаратных RT-ядер
   понадобилось бы установить `OPT_SM_TTU_EN=1` через re-sense/DSOV-обход,
   то есть тот же VFI/FF-путь, что и для SM (запрещено при одной карте).
4. **Gen2/Gen3, 48 SM, L2, media** — новых механизмов не появилось; Software-
   путь закрыт, см. [`FULL-UNLOCK-RESEARCH-2026-12-31.md`](FULL-UNLOCK-RESEARCH-2026-12-31.md).

## 7. Источники

- GitHub API: поиск репозиториев/issue/PR по запросам `CMP 70HX`, `70HX`,
  `cmp70hx`, `GA104 unlock`, `CMP unlock nvidia`, `OPT_SM_TTU_EN`, `248a
  nvidia`, `nvidia gpu unlock S3`; HEAD клона
  `physicsdolphin/nv-uefi-unlocker` — `7295ed6` (2026-12-31T07:23:53Z).
- `BrightRaider/universal-gpu-unlock` HEAD `71ac40a5` (2026-12-30/31):
  `README.md`, `docs/OPERATIONS_AND_PERSISTENCE.md`, `src/gpu_device_ids.h`,
  `src/s3_resume.c`, `src/s3_facs.c`, `src/dxe_main.c`.
- `Panchovix/nvidia-windows-vbios-vix-loader` README (v0.5.1, 2026-12-18),
  `Panchovix/nvidia-vbios-vix-editor` README,
  `CFK-Nem0/Legion-RTX3070M-150W-Unlocker` README/scripts.
- `NanChi765/CMP-90HX-GEN3-Research` README и
  `docs/03-raytracing-and-vbios-notes.md` (2026-12-28).
- `Yrun00/cmp70hx-linux-unlock` README, `docs/VALIDATION.md`,
  `overlay/kernel-open/nvidia/nv.c`.
- `gfarhad93/cmp70hx-field-report` README (2026-11-27).
- `physicsdolphin/nv-uefi-unlocker` issue #424 (2026-12-30/31).
