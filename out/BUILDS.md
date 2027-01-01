# Реестр актуальных сборок

Полная хронология промежуточных сборок сохранена в
[`../docs/history/BUILDS.md`](../docs/history/BUILDS.md).

Все логи в таблицах ниже — **исторические доказательства**: имена сохранённых
файлов, MD5/SHA-256, даты и отрицательные результаты оставлены как есть и не
переписываются под новую сборку. Текущий единственный путь журнала —
`\EFI\70HX\70HXLOG.DAT` на ESP, снятие и проверка —
`out\pull-log.ps1 -EspFile` и `out\verify-log.ps1`.

## Релизные и rollback-сборки

| Состояние | Коммит/тег | MD5 | Размер | Аппаратная проверка |
|---|---|---|---:|---|
| release 1.0.0, v3.52 | binary `b88b4a1`; tag `v1.0.0` at `5e80408` | `C68878AFAFD0D2D246D2E25C5ACBD888` | 680960 | PASS, 4 894 мс |
| эталон в скриптах | `rollback-2026-10-10` | `3C076AF7CF7C2BDA65FDA01F7678982C` | 680960 | исторический PASS, включая исправленный PCI capability walk |
| v3.40 | `rollback-2026-10-04` | `2ABF59A0D147B9D5744CFBEC5D58EC65` | 671744 | PASS, 8 451…8 470 мс |
| v3.15 | `rollback-2026-10-01` | `DEE0BAAB1B7C222399C091EAD15D071B` | 657408 | исторический PASS |

`$REF_MD5` и `$REF_SIZE` в `out\install-esp.ps1` — эталон в скриптах
(`3C076AF7…` / 680960), он не изменён до отдельного решения владельца.
Аппаратно доказанные ESP-бинарники `3E1E2FB3…` (релизы 1.0.1/1.0.2) и
`38E954E1…` (705536 байт, PASS `esp-log-bootnext-r4.txt`) приведены ниже;
установка обеих сборок требует `-AllowNewBuild`.

## Релиз 1.0.2 (тег `v1.0.2`, опубликован 2026-12-31)

Релизный бинарник `cmp70hx-unlock-1.0.2.efi` =
`3E1E2FB3D72777428CE8B9E1C23309AA` (707584 байт, SHA-256
`825CE9B4BF24E091E65FCC6D06399B341B6F30C0C29CFB33077275D763D8C0E1`) —
**byte-identical релизному бинарнику 1.0.1** (`-DFX_QUADRO_OVR=1`, Quadro
override). Новых изменений EFI-кода в 1.0.2 нет; релиз фиксирует накопленные
результаты исследований и исправления инструментов:

- [`../docs/FULL-UNLOCK-RESEARCH-2026-12-31.md`](../docs/FULL-UNLOCK-RESEARCH-2026-12-31.md)
  — полная матрица направлений разблокировки и живые измерения;
- [`../docs/NEW-PROJECTS-GLOBAL-SEARCH-2026-12-31.md`](../docs/NEW-PROJECTS-GLOBAL-SEARCH-2026-12-31.md)
  — глобальный поиск новых проектов/механизмов;
- [`../docs/UPSTREAM-REVIEW-2026-12-31.md`](../docs/UPSTREAM-REVIEW-2026-12-31.md)
  — обзор 36 коммитов `physicsdolphin/nv-uefi-unlocker` за 24 часа;
- [`../docs/PLAN-VBIOS-OVERRIDE-2026-12-31.md`](../docs/PLAN-VBIOS-OVERRIDE-2026-12-31.md)
  — registry VBIOS override: +100/+200/+300/+350 PASS, **+350 max stable**
  (1890 МГц, Cyberpunk 59,830 fps медиана, +16,87 %), **+400 FAIL**
  (падения во время бенчмарка);
- `out/install-esp.ps1` — исправлен promote-режим (`bcdedit /set {fwbootmgr}
  displayorder` вместо несуществующей команды `/setbootentryorder`);
- `out/verify-log.ps1` / `out/read-log.ps1` — поддержка блока `MEDIAPROBE`
  (и учёт его выстрелов в `WPR2 ESTABLISHED`); `src/tools/bar0-read.py` —
  исправлен адрес `GFX_SPEED_SELECT` (`0x00823830`) и добавлены fuse/L2/media
  поля; `src/build.sh` — опциональные цели `MEDIA_PROBE=1` и `FULL_PROBE=1`;
- Результаты: `MEDIA_PROBE` для NVENC/NVDEC — `UNCHANGED`; `RBPROBE` —
  `REJECT no_bar1_rebar_capability`; `OPT_SM_TTU_EN (0x820168)=0`, DXR 1.0
  только (см. документы).

Аппаратная приёмка (тот же MD5 `3E1E2FB3…`):
- `esp-log-release101-vbios-stock.txt` — `verify-log.ps1` код 0, 4828 мс;
- `esp-log-release101-fgpc100.txt` — код 0, 4834 мс;
- `esp-log-release101-fgpc200.txt` — код 0, 4823 мс;
- `esp-log-release101-fgpc300.txt` — код 0, 4833 мс;
- `esp-log-release101-fgpc350.txt` — код 0, 4826 мс;
- `esp-log-fullprobe-r0.txt` (отдельный исследовательский образ
  `unlock_fullprobe.efi`, не входит в релиз) — код 0, 7936 мс.

## Релиз 1.0.1 (тег `v1.0.1`, опубликован 2026-12-30)

Релизный бинарник `cmp70hx-unlock-1.0.1.efi` =
`3E1E2FB3D72777428CE8B9E1C23309AA` (707584 байт, SHA-256
`825CE9B4BF24E091E65FCC6D06399B341B6F30C0C29CFB33077275D763D8C0E1`),
GCC 12.5.0, `-DFX_QUADRO_OVR=1`. Аппаратно доказан:
`esp-log-esp-quadro-r0.txt` (`verify-log.ps1` код 0, 4824 мс),
`ssdiag-quadro-r0.txt` (AON `0x300`), OpenGL A/B ×18–53
([`../docs/QUADRO-BENCH.md`](../docs/QUADRO-BENCH.md)), Cyberpunk 2077
без регрессии. Экспериментальные цели `RENDER_MATRIX=1` в сборку не входят.
Скриптовый REF `3C076AF7…` не изменён — установка с `-AllowNewBuild`.

Единственный путь запуска — EFI на ESP системного
диска: `out\install-esp.ps1` ставит `\EFI\70HX\70HXUNLK.EFI`,
`\EFI\70HX\70HXLOG.DAT` (4 МиБ), fallback-загрузчик и firmware-запись
«CMP 70HX Unlock» в BCD. Запуск — автоматически, если запись первая в
BootOrder, либо вручную из Boot Menu прошивки (F8 на целевой плате,
F12 на AMI). Альтернативные носители и загрузочные образы не используются.

Проверка воспроизводимости 2026-12-31: пересборка текущего HEAD (GCC 12.5.0,
`-DFX_QUADRO_OVR=1`) даёт `FA8FA345EDD2C9EF1D8749D840A917CF` (706560 байт),
а не `3E1E2FB3…` (707584); дизассемблированный QDRV-блок эквивалентен
(PLM/диз-проверки, запись `0x03900888`, readback `0x823814 & 0x33f == 0x300`,
rollback), но бинарник 1.0.1 из этого checkout побайтно не воспроизводится.
Release-цель без Quadro воспроизводится байт-в-байт: `38E954E1…` (705536).
Подробнее — [`../docs/FULL-UNLOCK-RESEARCH-2026-12-31.md`](../docs/FULL-UNLOCK-RESEARCH-2026-12-31.md).

Критерии приёмки перед публикацией (для 1.0.1 выполнены):

1. чистая сборка GCC 12 с фиксацией MD5/размера — `3E1E2FB3…`, 707584;
2. установка на ESP через `out\install-esp.ps1 -BootNextOnly -AllowNewBuild`
   с бэкапом BCD и `-DryRun` перед записью;
3. перезагрузка на целевой CMP 70HX (выполняет пользователь);
4. сохранённый ESP-лог `esp-log-esp-quadro-r0.txt` и PASS
   `out\verify-log.ps1` (код 0, финальный `END`), снятие/проверку выполнил
   агент; AON подтверждён `ssdiag-quadro-r0.txt`;
5. результат записан в этот реестр, после чего создан тег/релиз `v1.0.1`.

## Экспериментальная серия Gen2

E-A…E-P доказала работоспособность privileged writer и выставление TLS=2, но
физический линк во всех вариантах остался Gen1 x4 (на момент серии; позже
владелец перепаял карту в x16, текущее состояние — Gen1 x16 по NVML,
см. `../KNOWN-ISSUES.md` §5). Экспериментальные MD5 и логи
хранятся в историческом реестре; ни один из этих бинарников не является
релизом или rollback.

## Read-only снимок GR topology

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `GR_TOPOLOGY=1`, base `4c1b1c3` + pre-correction worktree | 12.5.0 | `3ACF4B3173270719994A7070F115AF7B` | 682496 | `usb-log-grtopo-r0.txt` | PASS, около 4 928 мс |
| E0 `GR_TOPOLOGY=1` + `GRTOPO2`, source commit `3844b07` | 12.5.0 | `2408843EC6E5A97775D760C75728A55C` | 684544 | `usb-log-e0.txt` | PASS, 4 899 мс |
| E1 dry `GR_TOPOLOGY_WRITE=1`, source commit `1d2aa94` | 12.5.0 | `85A12B1E4ECEFA667886E35F3211E082` | 685568 | `usb-log-e1-dry.txt` | PASS, 4 906 мс |

`verify-log.ps1` подтвердил полный PRE/POST, два render-гейта, SS0/SS1,
`GFX_SPEED_SELECT=0x4` и финальный `END`. PRE и POST совпали. Полезные низкие
биты: `gpc_disable=0x3`; TPC status для GPC0..5 — `F,F,1,0,0,0`. Это даёт 15
активных TPC и 30 SM. `ctrl_gpc=0`, все `ctrl_tpc=0`, все `reconf=0`, поэтому
дополнительная runtime software-маска не обнаружена.

E0 добавил `GRTOPO2`-строки и подтвердил ту же картину расширенным набором
fuse/control-регистров: `FUSE_EN_SW_OVERRIDE=1`, `FUSE_DIS_SW_OVR=1`,
`FUSE_OPT_GPC_DIS=0x3`, `FUSE_EN_PROGRAM=1`, `CTRL_OPT_GPC=0`,
`STATUS_OPT_GPC=0x43`, все `CTRL_TPC=0`, все `RECONF=0`, `MIG=0`. PRE и POST
побитово совпали. `FUSE_EN_PROGRAM=1` — причина, по которой запись в
`0x00820350` нельзя делать вслепую: это не обычная runtime-маска.

E1 dry-run завершился PASS с полным unlock; журнал содержит ровно один PRE и
один `DRYRUN`, без `ARM` и `REFUSED`. `0x00820350` после прогона по-прежнему
`0x3`, `STATUS_OPT_GPC=0x43`, SM не добавились. Armed-ветка существует в
исходнике, но требует `CMP70HX_SPARE=1` и `CMP70HX_SPARE_CONFIRMED=1`; на
единственной карте не запускалась. Подробный разбор:
[`../docs/STAGE1-FUSE-SEMANTICS.md`](../docs/STAGE1-FUSE-SEMANTICS.md) и
[`../docs/STAGE1-30SM-AUDIT.md`](../docs/STAGE1-30SM-AUDIT.md).

Census v2 (SM48 Phase 1, `GRTOPOFMT 2`):

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `GR_TOPOLOGY=1`, HEAD + census v2 | 12.5.0 | `C980F9692885BB08D36BF8DBF068B062` | 685056 | `usb-log-sm48-census-r1.txt` | PASS, 4 898 мс; PRE=POST побитово |

SHA-256 `usb-log-sm48-census-r1.txt`:
`DDEFCB1130EDC96255486A822825B392CCCE719E1B0A433F3DA52530026A1D3A`.

SM48 Phase 2 (пробы записи GPC2.TPC0):

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `SM48_PROBE=1` host-arm | 12.5.0 | `2F87B262FAD4526953086760EB0C0C86` | 685568 | `usb-log-sm48-probe-r0.txt` | PASS; `HOSTWR res=UNCHANGED` — host-запись в OPT дропается |
| `SM48_PROBE=1` V67-arm | 12.5.0 | `9270CF29A46994EB8338EBC9F781B3DB` | 685568 | `usb-log-sm48-probe-r1.txt` | PASS (после +1 WPR2 в верификаторе); `V67WR res=UNCHANGED` — payload-выстрел отработал, запись не принята |

SHA-256 `usb-log-sm48-probe-r0.txt`:
`5C9FC9B805AB5DB394054BE98676E82E416B2CFF731237391895FC39934B1C84`;
`usb-log-sm48-probe-r1.txt`:
`6255F08F94D5D525A41BEAF9D5EDF23B884DB9BE2C5979B7CF3BA822E08E97EC`.

Fuse-row dump (SM48 Phase 4 prep):

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `FUSEROWS=1` | 12.5.0 | `07775260225255ADC99DEFE94BCCEBE5` | 688640 | `usb-log-sm48-fuserows-r0.txt` | PASS; 768 строк, `verify_mismatch=0 restore_ok=1` |

SHA-256 `usb-log-sm48-fuserows-r0.txt`:
`F42DD74D450A642990B387F416E5A43E7A4CDC04D8927F72B9A001BF01FBC63C`.
Декодировка (FF chain1: GPC@66, TPC@117 шаг 6; devid@chain2:522;
IFF-окно 518..575; spare FF rows 0x143..0x205):
[`../docs/SM48-RESEARCH.md`](../docs/SM48-RESEARCH.md).

SW-IFF host-тест слота:

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `SWIFFTEST=1` | 12.5.0 | `0782E12631DBC5AE11854E30F5035A69` | 686080 | `usb-log-sm48-swiff-r0.txt` | PASS; `HOST res=DROPPED` — host-записи в fuse-контроллер дропаются целиком |

SHA-256 `usb-log-sm48-swiff-r0.txt`:
`C90279BF239A4C6C133826339EE8FCCAC186D7E5C6398730C77D83655EE8EA13`.

SW-IFF interleaved v2, первая попытка (окно после слота — неверный порядок):

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `SWIFF2=1` r0 | 12.5.0 | `57C8C2E4276C7172FDE95A266F85B6B4` | 686080 | `usb-log-sm48-swiff2-r0.txt` | PASS; `SLOT res=DROPPED` при живом `IFF_RECORD`-выстреле (`iff_rb=0x023F0202`) — порядок шагов неверен |

SHA-256 `usb-log-sm48-swiff2-r0.txt`:
`7A26E1225283DC9C011ED400E04FE4AA238A64742C71C2135469D7CB84AA43E3`.

SW-IFF interleaved v2, вторая попытка (окно до слота, коммит с хоста):

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `SWIFF2=1` r1 | 12.5.0 | `FA8B4559C22DC1F56AD8EAE8D50CFFFA` | 686080 | `usb-log-sm48-swiff2-r1.txt` | PASS; `SLOT DROPPED`, `swf_rb=0` — host-коммит `IFF_SW_FUSING=1` не липнет |

SHA-256 `usb-log-sm48-swiff2-r1.txt`:
`4AB0A9E77521FED4C1244EFED9C9CDF609F9D4300BD2B8AF0152E2527B99C34E`.

SW-IFF arm interleaved, пятая попытка (MODIFY_DW форма TPC-записи):

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `SWIFFARM=1` r5 | 12.5.0 | `22EFF25A2BA4AEB30B1978ECEB7DED4CE` | 688128 | `usb-log-sm48-swiffarm-r5.txt` | PASS, `ARMED slots=63`; Windows SM=30, STATUS 0x31 — MODIFY форма тоже не применилась |

SHA-256 `usb-log-sm48-swiffarm-r5.txt`:
`93B5ABC4E3025FC3C4D7814C042753DC63AFC6196D62A249F1A855733F70006A`;
`out/ssdiag-swiffarm-r5.txt`:
`23588CE507F6F34F5303458FE2D9DE1FCE013FB33D1BDB33724E72242F1D85CB`.

SW-IFF mini-replay (окно 514..515 без стоковых записей):

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `SWIFF2=1` r5 | 12.5.0 | `2A8B753F6CB227B7230BC6AB7F900751` | 686080 | `usb-log-sm48-swiff2-r5.txt` | fwsec FAIL ×2 на циклах с битым окном (replay исполняется); после финального FLR GPU не enumerated в Windows (D3/Code43) — нужен POST для восстановления |

SHA-256 `usb-log-sm48-swiff2-r5.txt`:
`50307C35C9D6B0FE626B3FE478C13D1F5161B5EDFC6285F0674BDC5866E689FB`;
`out/ssdiag-swiffarm-r3.txt` (r3, до mini-replay):
`C1407988420A6812A07B797781050E1F7D66BB7E3928590C7C14BDB03C737A5D`.

SW-IFF interleaved v2, третья попытка (коммит выстрелом, staging теряется на FLR):

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `SWIFF2=1` r2 | 12.5.0 | `6041A44990408A05B880ADEC5BFEDC03` | 686592 | `usb-log-sm48-swiff2-r2.txt` | PASS; `SLOT DROPPED`, `swf_rb=1`, `addr_rb=514→0x23F` на FLR коммита |

SHA-256 `usb-log-sm48-swiff2-r2.txt`:
`E0DA1BDC9CE71B3096214B90C41366B04646916A6163C21927918FD8A8710474`.

SW-IFF arm interleaved, третья попытка (без witness-гейта, полный прогон):

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `SWIFFARM=1` r3 | 12.5.0 | `B1BC12CC446AD6541A3C5B0FBF81BD49` | 688640 | `usb-log-sm48-swiffarm-r3.txt` | PASS, `ARMED slots=62`; replay не применил запись: Windows SM=30, STATUS_TPC GPC2=0x31, слоты 456..517 читаются нулями (staging FUSEWDATA пуст к коммиту) |

SHA-256 `usb-log-sm48-swiffarm-r3.txt`:
`8FD480A750B5A7A9E83108F889DC8F6FB4FD6D9DDCB0982D8557AAC316D3C91B`;
`out/ssdiag-swiffarm-r3.txt`:
`C1407988420A6812A07B797781050E1F7D66BB7E3928590C7C14BDB03C737A5D`;
`out/fuse-arm-r3.json`:
`66B91CECE125EEA87A30A35A705BC88B23A6641F7DBB3B0F966120DCCFB08B53`.

SW-IFF arm interleaved, четвёртая попытка (crafted WDATA + host-коммит):

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `SWIFFARM=1` r4 | 12.5.0 | `794648C070C096B5D33E10396058577A` | 688128 | `usb-log-sm48-swiffarm-r4.txt` | PASS, `ARMED slots=62`; Windows всё равно SM=30, STATUS 0x31 — WRITE_DW в OPT при replay не применился |

SHA-256 `usb-log-sm48-swiffarm-r4.txt`:
`1800163801B3B3615582D7A1FD66D6D17C48DFD55AD923F3BA98AD7410BE1355`;
`out/ssdiag-swiffarm-r4.txt`:
`A6883DA278D06E0101399552923675B1E518E46937B47CF7EA34F83516AB72EB`.

SW-IFF interleaved v2, третья попытка (коммит без FLR — выстрел не сработал):

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `SWIFF2=1` r3 | 12.5.0 | `58152DD4150C9744B98F2E41F6B00D1E` | 687104 | `usb-log-sm48-swiff2-r3.txt` | PASS; `SLOT DROPPED`, `addr_rb=514/514` (staging цел), `swf_rb=0` — noflr-выстрел не стреляет |

SHA-256 `usb-log-sm48-swiff2-r3.txt`:
`C578608839F2E28861BC19B1842BC2D7D417E6F83724022E89F3F0B6C0169D2C`.

SW-IFF arm, первая попытка (falcgen-шаблон на нашем booter):

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `SWIFFARM=1` | 12.5.0 | `744CD8A6F0E283023C5EF1B4F8D29824` | 815616 | `usb-log-sm48-swiffarm-r0.txt` | `ABORTED slot=456` на первом слоте: falcgen ga102 payload на GA104-booter не выстреливает (witness=0) |

SHA-256 `usb-log-sm48-swiffarm-r0.txt`:
`E37048E639A079371279DA32409B71C30F691360BDD3A7C6639C25F8F3A0346D`.

SW-IFF arm, interleaved попытка 1 (witness на PBUS-scratch):

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `SWIFFARM=1` interleaved r1 | 12.5.0 | `545BB24DC8A2BFC26371BE458FCB1948` | 688640 | `usb-log-sm48-swiffarm-r1.txt` | PASS; `WITNESS DROPPED` на `0x1480` — witness-регистр неоднозначен (SEC2→PBUS может быть закрыт) |

SHA-256 `usb-log-sm48-swiffarm-r1.txt`:
`8924B6468A5E36C135A9BFCA744899F4207F32DB4EAFAD1F38AB04A9838255D4`.

SW-IFF arm interleaved, вторая попытка (witness на FUSEADDR):

| Сборка | GCC | MD5 | Размер | Лог | Итог |
|---|---|---|---:|---|---|
| `SWIFFARM=1` r2 | 12.5.0 | `F7B1B6B9CAA9D5DEBCA8CDF2EB34A2CC` | 688640 | `usb-log-sm48-swiffarm-r2.txt` | PASS; `WITNESS DROPPED` (`wit=0x23F`) — witness неоднозначен, убран из гейтов |

SHA-256 `usb-log-sm48-swiffarm-r2.txt`:
`151F9B6696AF518A372207223D3A56050B97791D7686A9F0176C348444B64F49`.
Интерпретация (OPT-корреляция, ceiling 48): [`../docs/SM48-RESEARCH.md`](../docs/SM48-RESEARCH.md).
Первый прогон тем же днём случайно загрузил релизный бинарник
(`usb-log-sm48-census-r0.txt`, PASS 4 892 мс, census нет) — сохранён
как есть, эталоном не является.

SHA-256 журналов E0/E1 dry-run:

```text
82271D795264C19B706AF02BF436FA3AD579A4C891D84F79935000565F36E957  usb-log-e0.txt
969ED9893FFB097D31BA80245F5A7C5A768C313B7AB7D1F2D15D9245B12F214B  usb-log-e1-dry.txt
```

В протестированной строке PTOP три подписи были неверны, хотя адреса и сырые
значения корректны: `0x2243C` — FBPAS, `0x22454` — LTCS, `0x22470` —
FS_STATUS. Исходник исправлен после прогона; исправленная диагностическая
сборка из `1a22476` имеет MD5 `94FDA778C541F041E5CF9084FDF66837` и аппаратно
не проверялась. Точный протестированный checkout отсутствует: `3ACF...` был
собран из явно указанного незакоммиченного состояния до исправления трёх
строковых подписей. Релизный эталон этим экспериментом не менялся.

## Native Linux RM topology

| EFI | Среда | UEFI-лог | RM-доказательство | Итог |
|---|---|---|---|---|
| release `3C076AF7...`, 680960 | Ubuntu 24.04, kernel 7.0.0-30, NVIDIA 580.178.04 | `usb-log-linux-rm-r0.txt`, PASS, 4 918 мс | `rm-topology-cmp70hx.json` | 15 GFX TPC / 30 SM, полный доступный GR |

Сохранены также `nvidia-smi-q.txt`, `lspci.txt` и `uname.txt`; tinygrad был на
зафиксированном commit `2ff83c7f...`. RM вернул `gpcMask=0x3C`,
`physGfxGpcMask=0x3C`, TPC masks `0,0,E,F,F,F`, `numGfxTpc=15`, global order
`15 TPC / 30 SM`, 8 ROP units / 64 operations. Это совпадает с отдельным UEFI
census и закрывает гипотезу дополнительной runtime GFX-маски.

Probe завершился кодом 2 только потому, что старая версия считала ошибкой
любой необязательный отказ: physical GPC mask потребовал privilege, а TPC
reconfiguration не поддерживается. Обязательные topology-запросы прошли.

UEFI перечислил две записи `10de:248a` с одним BAR0, тогда как `lspci` и NVML
видят одну карту `01:00.0`. Это зафиксировано как duplicate firmware
enumeration данного стенда, а не как доказательство двух физических GPU.

SHA-256 доказательств:

```text
CEEB656F3D0EFB6798397829709A87F5EAAC3A09B463852618A894F75B34B9C8  rm-topology-cmp70hx.json
2D737A9A501AEFF58D32194693487AEB3CDAE3457F2292A51179667AF943BE2B  nvidia-smi-q.txt
9D95F54BA53B556DF9E9DA38480DB7ADB689D8FE0BB4ED3F07BDDAE8734A7E5F  lspci.txt
DBB06C6D95A372B72444E77770F5C7A8AFCAD86A641B164A4402EF993C39662D  uname.txt
07ABF24D2DEE879077664FFEB072348C7FD1DC9E24410E0C7CD5CDA459D6E274  usb-log-linux-rm-r0.txt
```

## ESP (BootNextOnly), первый аппаратный запуск — 2026-12-16

| EFI | Среда | UEFI-лог | Итог |
|---|---|---|---|
| ESP `9926C0E193041350EAE15C8007D5A652`, 692736 | GCC 12.5.0, база `d3bc4d5` + ESP-патч этого коммита | нет: `\EFI\70HX\70HXLOG.DAT` остался нулевым шаблоном (MD5 `B5CFA9D6C8FEBD618F91AC2843D50A1C`), `pull-log.ps1 -EspFile` — код 2 | `verify-log.ps1` не пройден (лога нет); анлок при этом сработал |

Установка: 2026-12-16 08:32, `install-esp.ps1 -BootNextOnly -AllowNewBuild`
(запись `{723d4242-aff6-11ee-b20b-e2213d0fdf42}`, манифест
`esp-install-manifest-20261216-083254.txt`; BCD-бэкап в git не включён —
машинный файл, остался локально в `out\`). Включение 19:22:33:
`bootsequence` потреблён, прошивка подняла `CMP 70HX Unlock` первой в
BootOrder, Windows загрузилась с работающим анлоком (подтверждено
пользователем). Экранная строка причины отказа ESP-sink
(`[log] ESPLOG mode=none reason=...`) не зафиксирована — дефект открыт
(`KNOWN-ISSUES.md` §52). Эталоном MD5 не становится: требуется
повторный прогон с сохранённым PASS-логом.

## ESP double-run диагностика (исторический лог) — 2026-12-16

| EFI | Среда | UEFI-лог | Итог |
|---|---|---|---|
| ESP `958DFCCDDD25BC3683EBC744A4DB1F9D`, 700928 | GCC 12.5.0 | `usb-log-espdiag.txt` (исторический лог, raw-sink при ESP-загрузке) | FAIL: `verify-log.ps1` код 1 — второй прогон: маски 0 из 2, FWSEC FAIL ×2, внутри EFI 16,5 с |

SHA-256 `usb-log-espdiag.txt`:
`269acf26865fad972aebdb907c0283863c82334583a82c6b0987fd48f1d7d611`.
Причины по логу: ESP-sink умирал на `blocksize != 512` (медиаблок
NVMe 4096), повторный вход — с BAR0=0 в конфиге, preload
пропускался по фантомной `g_mcAdvance`. Исправлено в `8970C33F…`
(см. `KNOWN-ISSUES.md` §52); эталоном не является до PASS-прогона.

## ESP запуск с PASS-логом (исторический raw-sink) — 2026-12-16

| EFI | Среда | UEFI-лог | Итог |
|---|---|---|---|
| ESP `8970C33F7ADD7784994957E6D2750EE9`, 705536 | GCC 12.5.0 | `usb-log-espdiag2.txt` (исторический лог, raw-sink при ESP-загрузке) | PASS: `verify-log.ps1` код 0, `TIME final` 4924 мс, одиночный прогон |

SHA-256 `usb-log-espdiag2.txt`:
`fbe06bd3ac7070aa8c96ad3dc99d09a9f62416e5c8cfb34308ba235d0afe9432`.
ESP-sink в этом прогоне отклонил пробу по bps=4096 (ESP отформатирован
Windows секторами по 4096, spc=1); исправлено в `38E954E1…`,
ожидает ESP-лог PASS. Эталон в скриптах `3C076AF7…` не изменён.

## ESP PASS (ESP-лог) — 2026-12-16

| EFI | Среда | UEFI-лог | Итог |
|---|---|---|---|
| ESP `38E954E1FE9665FF16A1CC9CCB8889A6`, 705536 | GCC 12.5.0 | `esp-log-bootnext-r4.txt` (`ESPLOG mode=esp-file`, readback OK) | PASS: `verify-log.ps1` код 0, `TIME final` 4774 мс, одиночный прогон |

SHA-256 `esp-log-bootnext-r4.txt`:
`f97e5b73ecf41009046a6a56ed8937e1309a32439da91672f15fbe05e46d8b89`.
Исходник сборки — `c474761` (ESP-sink для медиаблоков 4096), PASS-прогон
записан коммитом `05ce6dc`.
ESP-путь принят по железу и является основным (sink на медиаблоке 4096 +
BPB bps=4096, без двойного прогона, запись первая в BootOrder). REF в
скриптах (`3C076AF7…`) не изменён — смена эталона является отдельным решением.

## ESP PASS после переключения BootOrder на «CMP 70HX Unlock» — 2026-12-30

| EFI | Среда | UEFI-лог | Итог |
|---|---|---|---|
| `38E954E1FE9665FF16A1CC9CCB8889A6`, 705536 (GCC 12.5.0, source `c474761`, HEAD docs `be58737`) | ESP, «CMP 70HX Unlock» первая в `{fwbootmgr}` displayorder; 50HX-запись отодвинута третьей | `esp-log-esp-70hx-after-switch.txt` (`ESPLOG mode=esp-file`, readback OK) | PASS: `verify-log.ps1` код 0, одиночный прогон 4778 мс, `G2RMS 2 of 2`, `GFX_SPEED_SELECT=0x4 SET`, `END   ss0=0x88888888 ss1=0x00000008 PLM=0xFFFFFFFF` |

SHA-256 `esp-log-esp-70hx-after-switch.txt`:
`5e8d3fbb56f4a1b365b9c475a5c8243e1a79466cc99f36964604937be0ae1d25`
(110412 байт). Снятие и проверку выполнил агент: `out\pull-log.ps1 -EspFile`
и `out\verify-log.ps1`. Нового бинарника и смены REF нет: на ESP остаётся
проверенный `38E954E1…`, experimental `FX_QUADRO_OVR=1` (`3E1E2FB3…`)
не устанавливался, маркеров `QDRV` в логе нет.

## ESP PASS: opt-in Quadro override (`FX_QUADRO_OVR=1`, PR #372) — 2026-12-30

| EFI | Среда | UEFI-лог | Итог |
|---|---|---|---|
| `3E1E2FB3D72777428CE8B9E1C23309AA`, 707584 (GCC 12.5.0, source HEAD `be58737`, `-DFX_QUADRO_OVR=1`) | ESP, `-BootNextOnly -AllowNewBuild`, запись «CMP 70HX Unlock» | `esp-log-esp-quadro-r0.txt` (`ESPLOG mode=esp-file`, readback OK) | PASS: `verify-log.ps1` код 0, одиночный прогон 4824 мс, `G2RMS 2 of 2`, `GFX_SPEED_SELECT=0x4 SET`, `QDRV SET old=0x01100280 -> 0x03900888 READOUT_0 0x00000033 -> 0x00000300`, финальный `END` |

SHA-256 `esp-log-esp-quadro-r0.txt`:
`b1ece8d37439c180775910a2d26b7d5322f9532235ae76a5ea2414e1b4b3788f`
(110493 байт). In-OS read-only проверка AON после FLR и загрузки Windows —
`out/ssdiag-quadro-r0.txt` (SHA-256
`49f80a33ff5d88b0ce3f558ee8c67e85779bbd3b1f367ae5d45489c8e9f369d8`,
56772 байт), `ssdiag 0.9.14`: `PMC_BOOT_0=0xb74000a1`,
`QUADRO 0x00823808=0x03900888`,
`READOUT_0 0x00823814=0x00000300 [smooth=QUADRO poly=QUADRO twosided=QUADRO tfq=ON ttu=ON] (QUADRO)`,
`VERDICT [ampere]: UNLOCKED (override values live)`, SM 30/48 без изменений.
BCD-бэкап перед установкой:
`C:\cmp70hx-quadro-test\out\esp-bcd-backup-20261230-190332.bcd`.
OpenGL A/B на CMP 70HX выполнен и дал ×18–53 на затронутых профилях
(контроль `polymode_wire` 1,02×): [`../docs/QUADRO-BENCH.md`](../docs/QUADRO-BENCH.md),
сырые JSON в `out/quadro-bench/`. Влияние на D3D12/compute не измерялось.
Откат на доказанный release `38E954E1…` — повторная установка через
`out\install-esp.ps1 -AllowNewBuild` с соответствующим EFI.

## ESP PASS: комбинированный исследовательский образ FULL_PROBE — 2026-12-31

| EFI | Среда | UEFI-лог | Итог |
|---|---|---|---|
| `74039352B4EFF4CC906639E14F0BB256`, 718848 (GCC 12.5.0, source HEAD `a62eb6c` + незакоммиченный MEDIA_PROBE, цель `FULL_PROBE=1`: `-DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS -DCHIP_SIZE_SCAN=1 -DFX_DIAG_GR_TOPOLOGY=1 -DMEDIA_PROBE=1 -DFX_QUADRO_OVR=1 -DREBAR_PROBE=1`) | ESP, `-BootNextOnly -AllowNewBuild`; загрузка 2026-12-31 10:09 | `esp-log-fullprobe-r0.txt` (`ESPLOG mode=esp-file`, readback OK) | PASS: `verify-log.ps1` код 0, одиночный прогон 7936 мс, `G2RMS 2 of 2`, `GFX_SPEED_SELECT=0x4 SET`, `QDRV SET old=0x01100080 -> 0x03900888 READOUT_0 0x00000033 -> 0x00000300`, `MEDIAPROBE V67WR NVENC ... res=UNCHANGED`, `MEDIAPROBE V67WR NVDEC ... res=UNCHANGED`, `RBPROBE VERDICT REJECT no_bar1_rebar_capability`, `GRTOPO PRE==POST`, финальный `END` |

SHA-256 `esp-log-fullprobe-r0.txt`:
`296bb834a9a166ccabc9c1e71e5213388e8a0fc0ca90dce346f6d09b88397b48`
(160967 байт; тело между баннерами 102991 байт).
`out/verify-log.ps1` дополнен учётом `MEDIAPROBE`-выстрелов в
`WPR2 ESTABLISHED` (на этом прогоне 3 базовых + 2 MEDIAPROBE = 5), после чего
приёмка — код 0. В Windows после загрузки: `ssdiag` читает
`0x823808=0x03900888`, `0x823814=0x00000300`, `SS0=0x88888888`,
`SS1=0x00000008`, `GFX_SPEED_SELECT=0x4`; media-фьюзы без изменений
(`ssdiag-after-fullprobe.txt` в `out/research-2026-12-31/`).
`out/read-log.ps1` включает `MEDIAPROBE` в сводку; `out/verify-log.ps1`
проверяет блок `MEDIAPROBE` и при отсутствии печатает `Note`.

## Финальное состояние ESP после исследования — 2026-12-31

На ESP установлен релиз 1.0.1 `3E1E2FB3D72777428CE8B9E1C23309AA`
(707584 байт, Quadro override) в promote-режиме через
`out\install-esp.ps1 -AllowNewBuild -EfiPath ...\cmp70hx-unlock-1.0.1.efi`,
код 0. В `out\install-esp.ps1` исправлен несуществующий вызов
`bcdedit /setbootentryorder` (promote и `-Remove`): добавлена
`Get-FwDisplayOrder` и используется
`bcdedit /set {fwbootmgr} displayorder ...` с сохранением существующих записей.
Итоговый `displayorder`:
`{723d4242-aff6-11ee-b20b-e2213d0fdf42}` (CMP 70HX Unlock),
`{bootmgr}`, `{723d4241-aff6-11ee-b20b-e2213d0fdf42}` (50HX Unlock).
Свежие журналы загрузок после этой переустановки сняты и прошли
`verify-log.ps1` (код 0): `esp-log-release101-vbios-stock.txt` (4828 мс),
`esp-log-release101-fgpc100.txt` (4834 мс),
`esp-log-release101-fgpc200.txt` (4823 мс),
`esp-log-release101-fgpc300.txt` (4833 мс),
`esp-log-release101-fgpc350.txt` (4826 мс). Для того же MD5
`3E1E2FB3…` PASS-лог `esp-log-esp-quadro-r0.txt` также в силе. На этом
же бинарнике проверен registry VBIOS override (+350 МГц PASS, +400 FAIL,
см. [`../docs/PLAN-VBIOS-OVERRIDE-2026-12-31.md`](../docs/PLAN-VBIOS-OVERRIDE-2026-12-31.md)).

## Переустановка ESP 2027-01-01: BootNextOnly PASS → promote

| EFI | Среда | UEFI-лог | Итог |
|---|---|---|---|
| `3E1E2FB3D72777428CE8B9E1C23309AA`, 707584 (релиз 1.0.1/1.0.2, Quadro) | ESP disk 1 partition 2; `-BootNextOnly -AllowNewBuild`, затем promote первым в BootOrder отдельным запуском | `esp-log-reinstall-r1.txt` (`ESPLOG mode=esp-file`, readback OK) | PASS: `verify-log.ps1` код 0, `TIME final` 4880 мс, `G2RMS 2 of 2`, `GFX_SPEED_SELECT=0x4 SET`, `QDRV SET`, финальный `END` |

SHA-256 `esp-log-reinstall-r1.txt`:
`97c47c2f6399c8057e089a9e625e839c8599c4f969b35cbac8518df0549a9e0b`
(111356 байт — транскрипт `read-log.ps1 -EspFile -EspLetter`, снят агентом
при двух GPT-ESP через временный монт системного ESP). Запись
`{091a475f-05e0-11f2-a4ea-888888888788}`; BCD-бэкапы и манифесты
`esp-bcd-backup-20270101-153659.bcd` / `...-155625.bcd` в локальной
Windows-копии `C:\cmp70hx-reinstall-20270101\out\`. Registry VBIOS override
в этом прогоне отсутствовал (сток 1545 МГц); отдельный установочный
комплект оформлен в `tools/vbios-override/` (см. `../docs/VBIOS-OVERRIDE.md`).

После этого комплектом выполнен `load -Offset 300` (payload
`a75b78c7…`, бэкап ключа `reg-0002-before-vbios-override-20270101-160640.reg`)
и перезагрузка владельца. Проверка агентом: `vbios-loader verify` —
**override-active** (running VBIOS = `a75b78c7…`, байт-в-байт),
`nvidia-smi` Max Clocks **1845 МГц**; свежий ESP-лог той же загрузки
`esp-log-reinstall-fgpc300-r2.txt` — `verify-log.ps1` код 0,
`TIME final` 4870 мс, `QDRV SET`, `G2RMS 2 of 2`, финальный `END`;
`{fwbootmgr}` displayorder: Unlock первой записью. SHA-256
`esp-log-reinstall-fgpc300-r2.txt`:
`b00f6eb68aeb0ae24fc59c229f0508345f9924f868c107a29bec495cb678156d`.

## Правило регистрации

Новая строка появляется здесь только после завершённого аппаратного прогона
на целевой CMP 70HX с ESP-загрузкой. Записывайте коммит, GCC/binutils, MD5,
размер, имя сохранённого ESP-лога (`out\esp-log-<метка>.txt`, снятого через
`out\pull-log.ps1 -EspFile -Tag <метка>`), итог и код `out\verify-log.ps1`
(0), `TIME final` и финальный `END`. Предварительная очистка
`\EFI\70HX\70HXLOG.DAT` не требуется: файл обнуляет само EFI-приложение при
старте записи, но если EFI в этом включении не запускалось, останется прошлый
лог — признаком свежего прогона служит только финальный `END` при фактически
выполненной записи. FAIL-прогоны также сохраняются в истории, но не становятся
эталоном; исторические логи прошлых путей остаются архивными доказательствами
и не переписываются под ESP.
