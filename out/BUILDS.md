# Реестр актуальных сборок

Полная хронология промежуточных сборок сохранена в
[`../docs/history/BUILDS.md`](../docs/history/BUILDS.md).

## Релизные и rollback-сборки

| Состояние | Коммит/тег | MD5 | Размер | Аппаратная проверка |
|---|---|---|---:|---|
| release 1.0.0, v3.52 | binary `b88b4a1`; tag `v1.0.0` at `5e80408` | `C68878AFAFD0D2D246D2E25C5ACBD888` | 680960 | PASS, 4 894 мс |
| текущий эталон | `rollback-2026-10-10` | `3C076AF7CF7C2BDA65FDA01F7678982C` | 680960 | PASS, включая исправленный PCI capability walk |
| v3.40 | `rollback-2026-10-04` | `2ABF59A0D147B9D5744CFBEC5D58EC65` | 671744 | PASS, 8 451…8 470 мс |
| v3.15 | `rollback-2026-10-01` | `DEE0BAAB1B7C222399C091EAD15D071B` | 657408 | исторический PASS |

`$REF_MD5` и `$REF_SIZE` в `flash-build.ps1` — исполняемый источник истины для
текущего эталона. Значения выше обязаны ему соответствовать.

## Кандидат 1.0.1

Кандидат использует текущий проверенный release-бинарник `3C076AF7…` и включает
исправления инфраструктуры/документации после 1.0.0. Экспериментальные цели
`RENDER_MATRIX=1` не входят в обычную сборку.

Статус: **не выпущен**. До тега нужны:

1. сборка GCC 12 и совпадение release MD5/размера;
2. `make-image.ps1 -Version 1.0.1` и `verify-image.ps1` с кодом 0;
3. запись образа на USB и `reset-stick-log.ps1`;
4. загрузка на CMP 70HX, сохранённый лог и PASS `verify-log.ps1`;
5. `verify-image.ps1 -CompareOnly` на фактически загруженном носителе.

## Экспериментальная серия Gen2

E-A…E-P доказала работоспособность privileged writer и выставление TLS=2, но
физический линк во всех вариантах остался Gen1 x4. Экспериментальные MD5 и логи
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

## Правило регистрации

Новая строка появляется здесь только после аппаратного прогона. Записывайте
коммит, GCC/binutils, MD5, размер, имя сохранённого лога, итог `verify-log.ps1`
и время. FAIL-прогоны также сохраняются в истории, но не становятся эталоном.
