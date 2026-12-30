# SM48 Фаза 0: инвентарь и сверка

Дата: 2026-12-13. HEAD: `d3bc4d5`. Метод: только локальные источники —
код, логи на диске, `out/BUILDS.md`, история git. Железо не трогалось,
сборки не запускались. Иерархия доверия при конфликтах:
исполняемый код/проверки > тела логов > `out/BUILDS.md` > сводки в
`docs/` > история (`AGENTS.md`). Этот документ **не** переписывает
историю: расхождения оформлены тикетами для отдельных правок.

Связанные документы: [`SM48-RESEARCH.md`](SM48-RESEARCH.md) (основное
исследование), [`SM48-PHASE1-DESK.md`](SM48-PHASE1-DESK.md) (внешние
механизмы), [`STATUS.md`](STATUS.md), [`STAGE1-FUSE-SEMANTICS.md`](STAGE1-FUSE-SEMANTICS.md).

## 1. Базовые факты (доказано на этой карте)

Из census r1 (`out/usb-log-sm48-census-r1.txt`, PRE=POST побитово):

- `gpc_disable=0x3`, `gpc_defective=0x0` (`:125`);
- raw OPT_TPC банк `0x820760+4g` = `F,F,1,0,0,0`; STATUS_TPC =
  `3F,3F,31,30,30,30` = raw OPT + фантомные биты 4/5 (`:130-141`);
- `iff=0x023F0206`, `crc=0x4555`, `en_sw/dis_sw/enprog=1/1/1`,
  `featovrdis=0`, `plmwd=FFFFFF8F` (WDATA-страница закрыта на PL0),
  `plmctrl/plmopt=FFFFFFFF` (`:127-128`);
- `pes_stat=7,7,4,4,4,4`; `reconf_fused`, OVR-остров `0x820A40`,
  `ctrl_tpc`, defective-кандидаты — все 0 (`:131-141`).
- Fuserows: 768 строк, `verify_mismatch=0 restore_ok=1`
  (`out/usb-log-sm48-fuserows-r0.txt:149,918`).

Непроверено на GA104 (имена — проектные метки, публичного `dev_fuse.h`
для GA104 нет, `docs/STAGE1-FUSE-SEMANTICS.md:14-22,165-167`):
адреса defective/`_CP` банков (GA100-кандидаты, все читаются нулями),
кодировка `pes_stat`, адрес SBFE (`sbfe_a=0x820314` GA102-стиль,
`sbfe_b=0x821108` GA100-стиль — GA104 не доказан). Потолок 48 SM —
условный вывод при оговорке о defective
(`docs/SM48-RESEARCH.md:36-41`).

## 2. Матрица аппаратных прогонов

Логи в таблицах ниже — исторические доказательства; текущий путь журнала —
`\EFI\70HX\70HXLOG.DAT` на ESP.

DSOV-окружение всех прогонов: стоковая карта, `0x820084=1` ни разу
не снимался.

### 2a. Census / read-only фундамент

| Прогон | MD5 / размер | Итог | Лог |
|---|---|---|---|
| GR_TOPOLOGY fmt1 (grtopo-r0) | `3ACF4B31…` / 682496 | 30 SM объяснены; описаны неверные PTOP-метки | `usb-log-grtopo-r0.txt` PASS |
| E0 GRTOPO2 fmt1 | `2408843E…` / 684544 | PRE=POST | `usb-log-e0.txt` PASS |
| E1 dry (GR_TOPOLOGY_WRITE) | `85A12B1E…` / 685568 | ровно 1 PRE + 1 DRYRUN, без ARM/REFUSED (`out/usb-log-e1-dry.txt:623-624`) | `usb-log-e1-dry.txt` PASS 4906 мс |
| Census r0 (ошибочно релиз) | `3C076AF7…` / 680960 | PASS, census отсутствует | `usb-log-sm48-census-r0.txt` |
| Census r1 fmt2 | `C980F969…` / 685056 | §1 выше | `usb-log-sm48-census-r1.txt` PASS |
| FUSEROWS | `07775260…` / 688640 | 768 строк verify ok | `usb-log-sm48-fuserows-r0.txt` PASS |

### 2b. Phase 2 — shadow-запись GPC2.TPC0 (`0x820768: 1→0`)

| Прогон | MD5 | Writer | Итог |
|---|---|---|---|
| probe r0 | `2F87B262…` | host MMIO | `HOSTWR res=UNCHANGED` при прошедшем интерлоке (`docs/SM48-RESEARCH.md:170-173`) |
| probe r1 | `9270CF29…` | V67 payload (FLR→early→crafted booter→poll) | `V67WR res=UNCHANGED`, STATUS `0x31` pre-FLR (`docs/SM48-RESEARCH.md:175-184`) |

### 2c. SWIFF2 / SWIFFTEST

| Прогон | MD5 | Форма | Итог |
|---|---|---|---|
| SWIFFTEST r0 | `0782E126…` | host slot 514, без replay | всё DROPPED (`out/BUILDS.md:105`) |
| SWIFF2 r0 | `57C8C2E4…` | interleaved, окно после slot | `SLOT DROPPED`, выстрел `IFF_RECORD` жив (`iff_rb=0x023F0202`) |
| SWIFF2 r1 | `FA8B4559…` | host commit | `SLOT DROPPED`, `swf_rb=0` |
| SWIFF2 r2 | `6041A449…` | V67 commit | `SLOT DROPPED`; commit-FLR сбросил FUSEADDR 514→0x23F |
| SWIFF2 r3 | `58152DD4…` | commit без FLR | `DROPPED`, выстрел не срабатывает |
| SWIFF2 r4 | `187D68A4…` ⚠T1 | двухвыстрельная interleaved (старая форма) | **по логу запускался**: `SLOT … res=DROPPED` + `RESTORE ok=1` до END (`out/usb-log-sm48-swiff2-r4.txt:771,853,945`) |
| SWIFF2 r5 | `2A8B753F…` | mini-replay окно 514-515 без stock | replay исполняется, fwsec FAIL на циклах, **GPU не энумеруется после финального FLR (D3/Code 43)**, восстановление через POST (`out/BUILDS.md:143`) |

### 2d. SWIFFARM

| Прогон | MD5 | Форма | Итог |
|---|---|---|---|
| arm r0 (falcgen) | `744CD8A6…` / 815616 | GA102 falcgen-шаблон | `ABORTED slot=456`, цепочка не срабатывает на GA104 booter |
| arm r1 | `545BB24D…` | witness PBUS | `WITNESS DROPPED`, останов на гейте |
| arm r2 | `F7B1B6B9…` | witness FUSEADDR | `WITNESS DROPPED (0x23F)`, witness убран из гейтов |
| arm r3 | `B1BC12CC…` | prepatched WDATA, 62 слота | `ARMED slots=62`; Windows SM=30; строки 456..517 из Windows читаются нулями (`out/fuse-arm-r3.json`) ⚠T3 |
| arm r4 | `794648C0…` | crafted WDATA + host commit, WRITE_DW, 62 | **по логу+BUILDS запускался**: `ARMED slots=62`, SM=30, STATUS `0x31` (`out/BUILDS.md:176`, `out/usb-log-sm48-swiffarm-r4.txt:5849,5861`) ⚠T2 |
| arm r5 | `22EFF25A…` | MODIFY_DW `0x820768`, 63 слота | `ARMED slots=63`; SM=30, STATUS `0x31` (`out/BUILDS.md:128-137`) |

Phase 3 (целые GPC0/GPC1 → 46 SM) была загейчена «только при PASS
Phase 2» и не запускалась (`docs/SM48-RESEARCH.md:185-187`).

## 3. Что собирается из HEAD, а что нет

Собирается (env в `src/build.sh:235-308`, все флаги default 0 в
`src/unlock_v2.c:839-908`): релиз; `GR_TOPOLOGY`; `FUSEROWS`;
`SWIFFTEST`; `SWIFFARM` — **только форма r5** (63 слота, MODIFY,
`src/unlock_v2.c:5301-5306,5367`); `SWIFF2` — **только r5 mini-replay**
(`src/unlock_v2.c:5517-5557`); `SM48_PROBE` — **только V67-arm**
(`src/unlock_v2.c:5594,5632`; host-формы в HEAD нет, только комментарий
`:845,5571`).

Не собирается из HEAD: host-arm SM48_PROBE; SWIFFARM r3/r4 (62/WRITE);
SWIFF2 r0-r4 (старые формы); E0/E1 исходники (коммиты `3844b07`,
`1d2aa94` — `git cat-file` в этом репо: `fatal: Not a valid object
name`); armed-E1 (см. §4). Артефакты на диске соответствуют HEAD-формам:
`9270CF29…` (V67 r1), `22EFF25A…` (arm r5), `2A8B753F…` (swiff2 r5).

## 4. Гейты (критичная находка Фазы 0)

- **Документированный armed-E1 гейт отсутствует в коде.**
  `docs/STAGE1-FUSE-SEMANTICS.md:188-191` и `out/BUILDS.md:62-64`
  описывают ветку, требующую `GR_TOPOLOGY_WRITE_ARMED=1`,
  `CMP70HX_SPARE=1`, `CMP70HX_SPARE_CONFIRMED=1`. Факт: `grep SPARE`
  и `grep GR_TOPOLOGY_WRITE` по `src/` — пусто. В HEAD armed-ветки
  нет вообще; строка про SPARE существует только внутри старого лога
  (`out/usb-log-e1-dry.txt:624`). Исторический гейт жил во внешнем
  дереве `1d2aa94`, которого в репо нет.
- Runtime-интерлоки HEAD (все fail-closed, без записи при несоответствии):
  SM48PROBE требует `raw==1 && status==0x31 && gpcDis==3 && v67/ucode!=0`
  (`src/unlock_v2.c:5597-5602`); SWIFF1 — `iff0==0x023F0206` (`:5186`);
  SWIFFARM — `iff0/raw/status/gpcDis` + EXT-проверка `0x023F01C7` +
  per-slot `addrRb==slot` (`:5311-5362`); SWIFF2 — `iff0` + nonzero
  буферы (`:5527-5530`); FUSEROWS — только CMD_READ (`:5110-5115`).
- Flash/verify: взаимоисключающие диагностические свитчи в историческом
  скрипте записи, обязательные маркеры в бинарнике, diag-сборка с MD5 релиза
  отклоняется; verify правила 9d2-9d6 (`out/verify-log.ps1:567-683`) —
  форма-толерантны (принимают DROPPED-witness вопреки собственному
  комментарию `:637`).

## 5. Глоссарий коллизий имён

- «E1»: (i) armed fuse-write `0x350 3→0`; (ii) стадия `[E1] BL`
  загрузчика (`src/unlock_v2.c:11681`); (iii) `WPR_META_FB_SIZE`
  эксперимент (`src/build.sh:346-352`). Отдельно серия Gen2 «E-A…E-P».
- Нумерация `r3/r4/r5` повторно используется в SWIFF2 и SWIFFARM —
  различать только по полному имени лога и MD5.
- «DSOV» в локальных доках = проектное отождествление `dis_sw=1`
  (`0x820084`) с гейтом; семантика см. Фазу 1.

## 6. Тикеты расхождений (требуют отдельных правок, здесь не исправляются)

| # | Место | Дока говорит | Первоисточник говорит | Вердикт |
|---|---|---|---|---|
| T1 | `docs/SM48-RESEARCH.md:139` | SWIFF2 r4 «не загружено» | Лог: SLOT DROPPED + RESTORE + END (`out/usb-log-sm48-swiff2-r4.txt:771,853,945`); в BUILDS записи нет, MD5 `187D…` неверифицируем | Лог прав; MD5 — ⚠ непроверяемо |
| T2 | `docs/SM48-RESEARCH.md:133` | SWIFFARM r4 «не загружено» | `out/BUILDS.md:176` + лог ARMED (`:5849`) + ssdiag r4 | BUILDS+лог правы |
| T3 | BUILDS vs синтез SM48 | r3: «staging пуст к коммиту» vs «replay исполняется, DSOV блокирует OPT-commit» | Лог r3 без per-slot content readback; Windows CMD_READ может читать array, не overlay (`docs/SM48-RESEARCH.md:217-219`) | **Причина не установлена** — оба объяснения непроверены |
| T4 | `docs/REGISTERS.md:49-50` | fmt2 «HW-прогон не выполнялся» | Census r1 PASS | Устарело |
| T5 | исторический профиль свитчей в скрипте записи | SM48=host-write, SWIFFARM=62/falcgen | HEAD: V67-only; 63/MODIFY bendy2 | Устарело |
| T6 | `docs/LOGGING.md:144-198` | 62 слота, RESTORE обязателен для SWIFF2 | HEAD 63; verifier принимает REPLAY-форму (`out/verify-log.ps1:669-674`) | Устарело |
| T7 | `out/BUILDS.md:49-50` | «TPC status F,F,1,0,0,0» | STATUS=`3F,3F,31,30,30,30` (лог `:130-141`) | Смешение raw/STATUS |
| T8 | `out/BUILDS.md:44-45,62-64` | коммиты `3844b07/1d2aa94`, SPARE-гейт | Коммитов нет в репо; гейта нет в коде | Висячая провенанс |
| T9 | `out/verify-log.ps1:637` | комментарий «ARMED requires WITNESS LANDED» | Код `:650-651` принимает любой witness | Комментарий врёт |
| T10 | `docs/SM48-RESEARCH.md:132` | r3 «слоты читаются нулями» как факт staging | CMD_READ≠overlay оговорка самого дока | Переоценка |

## 7. Закрыто / открыто-заблокировано

**Закрыто (повтор без нового механизма запрещён):**
host shadow (§2b r0), V67 shadow (§2b r1), полный SW-IFF arm WRITE и
MODIFY при стоковом гейте (r3-r5), falcgen-GA102 шаблон (arm r0),
RECONFIG-маршрут для GPC2.TPC0, запись «48» в SM-счётчики, WPR flags,
driver GR-патч R1-R3, скрытый per-SM BAR0-массив, runtime-маски.

**Открыто, но заблокировано:**
- armed E1 (потолок 46 SM) — нет кода в HEAD и нет spare-карты;
- снятие гейта уровня DSOV (механизмы — Фаза 1, WS-A/C);
- FF burn / VFI (Phase 5 план готов офлайн, `docs/SM48-RESEARCH.md:238-261`;
  пререквизиты: spare-карта, GA104-подтверждённые defective, goldilocks-окно GA104);
- внешний GA104 volatile-зонд #332 (Stage 1 не завершён — Фаза 1, WS-B).

**Готовность Фазы 0:** матрица §2 полна; пересобираемость §3
установлена экспериментально по коду; гейты §4 проверены grep'ом;
расхождения §6 разрешены по первоисточникам, кроме T1-MD5 и T3-причины
(помечены непроверяемыми). Критерий выхода выполнен.
