# Разблокировка NVIDIA CMP 70HX

UEFI-загрузчик снимает вычислительные и часть графических ограничений
**NVIDIA CMP 70HX** (GA104, 8 ГБ, PCI ID `10de:248a`) до старта Windows.
После работы загрузчика Windows запускается без дополнительного POST, поэтому
состояние GPU сохраняется.

Загрузка выполняется **исключительно через EFI на ESP системного диска**:
firmware-запись «CMP 70HX Unlock» (`\EFI\70HX\70HXUNLK.EFI`) стоит первой в
BootOrder и запускается автоматически, а при необходимости выбирается вручную
из Boot Menu прошивки (F8 на целевой плате, обычно F12 на AMI). USB-носители
не используются.

## Результат

| Область | Подтверждённое состояние |
|---|---|
| Compute | потолок issue-rate 1/32 снят, ×11,25 по `pp512` |
| Render | `GFX_SPEED_SELECT=0x4`, Cyberpunk 2077 50 fps / 135 Вт (сток VBIOS) |
| Quadro-фичи | override `0x823808=0x03900888` → `FEAT_READOUT_0=0x300` (OpenGL/CAD ×18–53) |
| Частота | 1545 МГц сток; **1890 МГц** с registry VBIOS override (`factory_gpc_offset_mhz=350`), без троттлинга |
| VBIOS override | +350 МГц: Cyberpunk 2077 **59,83 fps** медиана (+16,87 %), 140,9 Вт / 57 °C; **не fuse-unlock**, +400 МГц — FAIL |
| FP64 | 0,185 TFLOPS (кремниевый тракт 1:64) |
| Конфигурация | 30 SM / 3840 CUDA cores; native RM подтвердил все 15 активных TPC в GFX |
| PCIe | Gen1 x16 (после перепайки владельца); software-путь к Gen2 исчерпан серией E-A…E-P |
| Время UEFI-прогона | около 4,8–4,9 с вместо 218,1 с |

VBIOS override — это отдельный Windows-комплект в проекте
(`tools/vbios-override/`, см. [`docs/VBIOS-OVERRIDE.md`](docs/VBIOS-OVERRIDE.md)),
не входящий в EFI: драйвер загружает изменённый VBIOS из
реестра без прошивки SPI и поднимает только частоты. План и результаты:
[`docs/PLAN-VBIOS-OVERRIDE-2026-12-31.md`](docs/PLAN-VBIOS-OVERRIDE-2026-12-31.md),
сырые логи: [`out/vbios-override-2026-12-31/`](out/vbios-override-2026-12-31/README.md).
Подробности и границы доказательств: [`docs/STATUS.md`](docs/STATUS.md).

## Как это работает

1. Приложение находит CMP 70HX и подготавливает защищённую область WPR2.
2. Через подписанный SEC2 booter и stack-canary exploit исполняется
   привилегированный V67 payload.
3. Открываются PLM, compute-селекторы SS0/SS1 и две необходимые render-маски.
4. FLR сбрасывает временное защищённое состояние, но нужные селекторы
   переживают переход к Windows.
5. Встроенный FAT32 reader загружает `bootmgfw.efi`; SimpleFileSystem намеренно
   не используется из-за зависаний на некоторых AMI-платах.

Анлок волатилен: после полного reboot/POST его нужно выполнить снова.
Boot-запись «CMP 70HX Unlock» на ESP системного диска (*не перепрошивка BIOS*)
выполняется на каждом включении без выбора носителя. Лог пишется в
предвыделенный файл `\EFI\70HX\70HXLOG.DAT` на ESP собственным
BlockIo/FAT-писателем; raw-секторы на GPT-диск не пишутся никогда.

## Требования

| Компонент | Требование |
|---|---|
| GPU | CMP 70HX GA104, 8 ГБ, `10de:248a` |
| ОС | Windows на GPT/UEFI |
| Above 4G Decoding | Enabled |
| Resizable BAR | Auto/Enabled |
| Secure Boot | Disabled — EFI не подписан |
| CSM | Disabled |
| Fast Boot | Disabled |
| ESP системного диска | место под EFI, fallback-копию и журнал 4 МиБ (установка — `out\install-esp.ps1`) |

Для игр стоковый NVIDIA-драйвер недостаточен: он отдельно блокирует CMP в
render-пути. Используйте совместимую версию
[NVIDIA-patcher](https://github.com/dartraiden/NVIDIA-patcher).

## nvidia-pstated: ручной запуск для лёгких нагрузок

В `tools/nvidia-pstated.exe` лежит губернатор P-state
[sasha0552/nvidia-pstated](https://github.com/sasha0552/nvidia-pstated)
версии **v1.0.9** (2025-08-30; тот же бинарь встроен в установщик
разблокировки CMP 50HX). SHA-256
`fc6ef96ebf84046dcff5771543e04ce72779e1ffc56bd027340bc786f1a1675d`
побайтно совпадает с ассетом релиза `v1.0.9` upstream. Лицензия —
**GPL-3.0** (текст: `tools/LICENSE-nvidia-pstated.txt`, исходники — по
ссылке выше); это отдельная программа, не часть EFI-загрузчика. Он
работает через приватный NVAPI `SetForcePstate` (`0x025BFB10`): на
простое форсит низкий P-state, под нагрузкой отпускает в AUTO.
Автозагрузка намеренно **не** делается (см. предупреждение ниже).

Запускать вручную только там, где нужна полная частота под **лёгкой**
нагрузкой, которую авто-политика драйвера сама не бустит:

- GPU-Z render test и похожие лёгкие 3D-тесты: без pstated карта остаётся
  примерно на 20 Вт на низких часах, с pstated — полные часы (около 100 Вт
  в тесте при VBIOS override +350, 1890 МГц; замерено 2026-12-31).

Для игр и compute pstated **не нужен**: авто-буст сам поднимает P0
(проверено в тот же день: Cyberpunk 2077 59.365 fps, все сэмплы телеметрии
на 1890 МГц, без pstated).

> **Предупреждение (проверено 2026-12-31):** нельзя убивать pstated, пока
> он держит forced P8 (его состояние простоя): запрос силы переживает
> смерть процесса, и карта остаётся прибитой к 420 МГц даже под 100 %
> нагрузкой (26.9 Вт, сорванный бенчмарк). Закрыв pstated, выполните
> `python tools\set_force_pstate.py 16` (отпуск силы в AUTO) либо
> перезагрузитесь. pstated также умирает сам после гибернации — после
> пробуждения, если под нагрузкой часы остались низкими, сделайте то же
> самое. Оригиналы замеров и скриптов проверки:
> [`out/vbios-override-2026-12-31/nopstated-check-summary.txt`](out/vbios-override-2026-12-31/nopstated-check-summary.txt).

## Установка и обновление ESP

Из локальной Windows-копии репозитория (не по UNC-пути), с правами
администратора:

```powershell
powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -DryRun
# первый запуск на непроверенной плате — только одна загрузка:
powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -BootNextOnly -AllowNewBuild
# после PASS-результата тот же установщик без -BootNextOnly
# ставит запись первой в BootOrder на каждую загрузку:
powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -AllowNewBuild
# частота: отдельным комплектом после ESP (EFI её не делает), затем перезагрузка:
powershell -ExecutionPolicy Bypass -File tools\vbios-override\install-vbios-override.ps1 -DryRun
powershell -ExecutionPolicy Bypass -File tools\vbios-override\install-vbios-override.ps1 -Offset 350
```

`-AllowNewBuild` здесь осознанная необходимость, а не обход проверки:
эталоном в скрипте по-прежнему остаётся сборка `3C076AF7…` (680960 байт,
выпущена до ESP-sink), а текущая ESP-сборка `38E954E1…` (705536 байт) другая.
PASS-лога достаточно, чтобы считать её доказанной для ESP-пути, но скриптовый
REF меняет только отдельное решение владельца (в коммите `05ce6dc` оставлено
намеренно).

Boot-запись «CMP 70HX Unlock» можно выбрать из Boot Menu BIOS (F8 на целевой
плате, F12 на AMI), если она не первая в BootOrder; в промоушен-режиме выбор
не требуется. Откат: `out\install-esp.ps1 -Remove` (удаляет запись,
`\EFI\70HX` и восстанавливает исходный fallback `\EFI\Boot\bootx64.efi`
из `.70hx.bak`).

Аппаратный PASS на ESP получен 2026-12-16: одиночный прогон 4774 мс,
ESP-лог прошёл `verify-log.ps1` (код 0), двойной прогон и отказ sink'а
закрыты (см. [`KNOWN-ISSUES.md`](KNOWN-ISSUES.md) §52). Подробности:
[`out/BUILDS.md`](out/BUILDS.md), [`docs/FLASH-AND-LOG.md`](docs/FLASH-AND-LOG.md),
[`docs/LOGGING.md`](docs/LOGGING.md).

## Сборка из исходников

Нужны x86_64 Linux/WSL, GCC 12, gnu-efi, binutils, Python 3 и локально
полученные firmware/payload blobs. Блобы и ROM не распространяются проектом.

```bash
cd src
BLOBS=/path/to/blobs bash build.sh
```

Результат — один `src/unlock_v3r.efi`. GCC 15 создаёт другой бинарник и не
подходит для воспроизводимой сборки. Полная процедура: [`BUILDING.md`](BUILDING.md).

Примечание о флагах: обычная цель `build.sh` без `-DFX_QUADRO_OVR=1` даёт
`38E954E1…` (без Quadro); опубликованный EFI 1.0.1/1.0.2
(`3E1E2FB3…`) собран с `-DFX_QUADRO_OVR=1` и побайтно из текущего checkout не
воспроизводится (детали — [`out/BUILDS.md`](out/BUILDS.md)).

## Аппаратная приёмка

Пользователь сам перезагружает машину; запись «CMP 70HX Unlock» запускается
сама (или выбирается из Boot Menu BIOS). Снятие и проверку журнала выполняет
**только агент**:

```powershell
out\pull-log.ps1 -EspFile -Tag <метка>
out\verify-log.ps1 out\esp-log-<метка>.txt
```

Предварительной очистки `70HXLOG.DAT` не требуется: файл обнуляет само EFI
при старте записи. Если в этом включении EFI не запускалось, файл хранит
прошлый лог — свежесть доказывает только финальный `END` при фактически
выполненном прогоне.

Успешный лог обязан содержать:

```text
G2RMC ... already open 0 of 2
G2RMC ... already open 1 of 2
G2GFX ... GFX_SPEED_SELECT=0x00000004 SET
G2SUM ... readback 0x00000004 OK
END   ss0=0x88888888 ss1=0x00000008 PLM=0xFFFFFFFF
END   ---- end of log ----
```

Промежуточные строки без последнего `END` не доказывают завершение.

## Состояние публикации

- `1.0.2` (тег `v1.0.2`, актуальный релиз, 2026-12-31):
  исследовательский/документационный релиз; **EFI-бинарник не изменён относительно
  1.0.1** — `cmp70hx-unlock-1.0.2.efi`, **MD5
  `3E1E2FB3D72777428CE8B9E1C23309AA`**, 707584 байт, SHA-256
  `825CE9B4BF24E091E65FCC6D06399B341B6F30C0C29CFB33077275D763D8C0E1`.
  Добавлены: глобальный поиск проектов, обзор upstream, полное исследование
  разблокировки, план и результаты VBIOS override (+350 МГц → 1890 МГц,
  Cyberpunk 59,830 fps медиана; +400 МГц — FAIL), исправление promote-режима
  `out\install-esp.ps1`, поддержка `MEDIAPROBE` в `read-log.ps1`/`verify-log.ps1`,
  исправление `bar0-read.py` (`0x00823830`). Свежие аппаратные PASS-логи:
  `esp-log-release101-vbios-stock.txt` (4828 мс) и
  `esp-log-release101-fgpc350.txt` (4826 мс), `verify-log.ps1` код 0.
- `1.0.1` (тег `v1.0.1`): ESP-загрузчик
  `cmp70hx-unlock-1.0.1.efi`, **MD5 `3E1E2FB3D72777428CE8B9E1C23309AA`**,
  707584 байт, SHA-256 `825CE9B4BF24E091E65FCC6D06399B341B6F30C0C29CFB33077275D763D8C0E1`.
  Включает opt-in Quadro feature-tier override (`FX_QUADRO_OVR=1`, PR #372):
  OpenGL/CAD ×18–53, D3D12 без изменения. Аппаратно доказан ESP-логом
  `esp-log-esp-quadro-r0.txt` (`verify-log.ps1` код 0, 4824 мс) и AON-дампом
  `ssdiag-quadro-r0.txt` (`0x00823814 = 0x00000300`); подробности —
  [`docs/QUADRO-BENCH.md`](docs/QUADRO-BENCH.md).
- `1.0.0`: первый опубликованный загрузчик, MD5 `C68878AFAFD0D2D246D2E25C5ACBD888`,
  680960 байт.
- Предыдущий доказанный ESP-бинарник без Quadro-оверрайда:
  `38E954E1FE9665FF16A1CC9CCB8889A6`, 705536 байт
  (`esp-log-bootnext-r4.txt`, PASS).

## Документация

- [`docs/STATUS.md`](docs/STATUS.md) — текущее техническое состояние;
- [`KNOWN-ISSUES.md`](KNOWN-ISSUES.md) — действующие ограничения;
- [`BUILDING.md`](BUILDING.md) — сборка, установка на ESP и приёмка;
- [`docs/FLASH-AND-LOG.md`](docs/FLASH-AND-LOG.md) — установка на ESP и снятие лога;
- [`docs/LOGGING.md`](docs/LOGGING.md) — формат raw-журнала;
- [`docs/REGISTERS.md`](docs/REGISTERS.md) — карта регистров;
- [`docs/RENDER-PROBE.md`](docs/RENDER-PROBE.md) — контракт повторяемых raster,
  topology и RT/media доказательств (`render-probe-v1`);
- [`docs/STAGE1-FUSE-SEMANTICS.md`](docs/STAGE1-FUSE-SEMANTICS.md) — публичная
  семантика fuse-регистров и границы armed-E1;
- [`docs/STAGE1-30SM-AUDIT.md`](docs/STAGE1-30SM-AUDIT.md) — read-only аудит
  CUDA/D3D/Vulkan/NVENC/NVDEC/NVJPG на 30 SM;
- [`docs/GR-DRIVER-PATCH.md`](docs/GR-DRIVER-PATCH.md) — статический перенос и
  аппаратная A/B-матрица экспериментального GR-патча 616.92;
- [`docs/PERFORMANCE-LEVERS-2026-12.md`](docs/PERFORMANCE-LEVERS-2026-12.md) —
  аудит новых рычагов производительности;
- [`docs/FULL-UNLOCK-RESEARCH-2026-12-31.md`](docs/FULL-UNLOCK-RESEARCH-2026-12-31.md) —
  масштабное исследование полной разблокировки (живые измерения 2026-12-31,
  матрица всех направлений, аппаратные границы); сырые выводы —
  [`out/research-2026-12-31/`](out/research-2026-12-31/README.md);
- [`docs/UPSTREAM-REVIEW-2026-12-31.md`](docs/UPSTREAM-REVIEW-2026-12-31.md) —
  обзор 36 коммитов `physicsdolphin/nv-uefi-unlocker` за 24 часа и их
  применимость к CMP 70HX;
- [`docs/NEW-PROJECTS-GLOBAL-SEARCH-2026-12-31.md`](docs/NEW-PROJECTS-GLOBAL-SEARCH-2026-12-31.md) —
  глобальный поиск новых проектов разблокировки (S3-persistence, registry
  VBIOS override, CMP 90HX SM_TTU/RT, Linux-набор Yrun00 и др.);
- [`docs/PLAN-VBIOS-OVERRIDE-2026-12-31.md`](docs/PLAN-VBIOS-OVERRIDE-2026-12-31.md) —
  пошаговый план проверки registry VBIOS override на CMP 70HX (только
  производительность/частоты, не fuse-unlock); read-only разведка и dry-run
  артефакты — [`out/vbios-override-2026-12-31/`](out/vbios-override-2026-12-31/README.md);
- [`docs/QUADRO-BENCH.md`](docs/QUADRO-BENCH.md) — OpenGL A/B opt-in Quadro-оверрайда;
- [`docs/VBIOS-OVERRIDE.md`](docs/VBIOS-OVERRIDE.md) — установка registry VBIOS override отдельным комплектом `tools/vbios-override/`;
- [`out/BUILDS.md`](out/BUILDS.md) — актуальные MD5 и аппаратные эталоны;
- [`docs/history/`](docs/history/README.md) — полная хронология исследований.

## Лицензия и происхождение

Код распространяется по GPL-2.0-only; см. [`LICENSE`](LICENSE) и
[`NOTICE`](NOTICE). Репозиторий не распространяет подписанные NVIDIA firmware,
VBIOS ROM и exploit payload. Проект основан на исследованиях xrip,
WildFlash1st, bendy2, Jon Pry и cmpunlocker; подробные ссылки сохранены в
исторической документации и `NOTICE`.

## Отказ от ответственности

Код выполняет привилегированные записи в GPU до загрузки ОС. Используйте его
только на поддерживаемой карте, сохраняйте исходный VBIOS и не прерывайте
аппаратный прогон. Все действия выполняются на ваш риск.
