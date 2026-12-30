# SM48: исследование пути 30 → 48 SM

Дата: 2026-12-13. Статус: **Phase 1–4 выполнены на железе; программные
volatile-пути к SM>30 закрыты отрицательно. Phase 5 — офлайн-подготовка
FF-плана завершена, исполнение заблокировано одной картой.**
Записей в fuse/OPT ни в одной фазе не выполнялось.

Хронология: первая загрузка 2026-12-13 прошла релизным бинарником
(лог `out/usb-log-sm48-census-r0.txt`,
SHA-256 `2736E7C6…`, PASS, 4892 мс, census отсутствует). Затем diag
`C980F969…` записан через `flash-build.ps1 -TopologyProbe`, старый лог
затёрт, и вторая загрузка дала полный census r1
(`out/usb-log-sm48-census-r1.txt`,
SHA-256 `DDEFCB11…`, `verify-log.ps1` PASS, 4898 мс, оба GRTOPO-блока
PRE/POST полны и **побитово одинаковы**).

### Результат census r1 (факты)

| Поле | Значение (PRE = POST) | Вывод |
|---|---|---|
| `gpc_disable` / `gpc_defective` | `0x3` / `0x0` | GPC0/GPC1 выключены; defective-GPC нет |
| `opt_tpc` raw `0x820760+4g` | `F, F, 1, 0, 0, 0` | сырой OPT_TPC_DISABLE: GPC0/1 все TPC off, GPC2 только TPC0 |
| `status_tpc` | `3F, 3F, 31, 30, 30, 30` | STATUS = raw OPT + фантомные биты 4/5 (`0x30`): на GA104 raw-OPT **полностью объясняет** STATUS |
| `reconf_fused` (`0x820788`), OVR-остров (`0x820A40`), `ctrl_tpc` | все `0` | GPC2.TPC0 — **не** RECONFIG-тип; маршрут B для него закрыт |
| `tpcdef_cand`, `cp_tpc`, `gpc_cp` | все `0` | defective/CP признаков нет (адреса-кандидаты GA100 на GA104 не верифицированы; оговорка ниже) |
| `pes_stat` | `7, 7, 4, 4, 4, 4` | кодировка на GA104 не расшифрована; fused PES-слово ещё не читалось |
| `iff` (`0x820050`) | `0x023F0206` | IFF-окно rows `0x206..0x23F` (518..575) — layout как у GA102 |
| `crc` (`0x820070`) | `0x4555` | GA10x-стиль (не GA100 `0x55`) |
| `featovrdis` (`0x8203F0`) | `0` | feature-override открыт (как на всех consumer GA10x) |
| `sbfe_a` (`0x820314`) / `sbfe_b` (`0x821108`) | `1` / `0xF` | `sbfe_a=1` согласуется с GA102-адресом SBFE; GA104 не доказан |
| `plmwd/plmctrl/plmopt` | `FFFFFF8F/FFFFFFFF/FFFFFFFF` | OPT-страница открыта на PL0; WDATA-путь закрыт (сток) |
| `en_sw/dis_sw/enprog` | `1/1/1` | нормальное стоковое состояние consumer GA10x |
| MEDIA | `opt_nvdec=1 stat_nvdec=3 opt_nvenc=1 stat_nvenc=1 opt_nvjpg=0 stat_nvjpg=1` | согласуется с недоступностью NVENC/NVDEC |
| MEMFLR | `fbp_dis=0 stat_fbp=0x30`, FBPA-слова `BADF5040` | память цела; FBPA-регистры PLM-закрыты, как на consumer GA102 |

**Потолок**: все 9 отключённых TPC держатся только OPT-битами,
defective-признаков в прочитанных кандидатах нет → ceiling **48 SM**
(6144 ядер). Оговорка: GA100-адреса defective-кандидатов на GA104 не
верифицированы; если какой-то TPC помечен defective по непрочитанному
адресу, его включение повиснет на этой загрузке (volatile-проба это
переживает), а не насовсем.
**Phase 2 цель**: GPC2.TPC0 — запись `0x820768: 0x1 → 0x0`.

Ограничения задачи (решение владельца): одна карта CMP 70HX, только
Windows, сначала волатильный путь, permanent FF burn заблокирован до
появления запасной карты.

## Терминология

«CM-блоки» — SM (Streaming Multiprocessor). Сейчас: 30 SM / 3840 ядер.
Полная геометрия GA104: 6 GPC × 4 TPC × 2 SM = 48 SM / 6144 ядер
(уровень RTX 3070 Ti). Достижение 48 SM на CMP 70HX никем не показано;
48 — спецификация кристалла, не результат.

## Почему сейчас 30 (доказано)

OTP floorsweep: GPC0/GPC1 отключены целиком, в GPC2 отключён TPC0;
остаются 3+4+4+4 = 15 TPC = 30 SM. Подтверждено UEFI-census, native
Linux RM (`numGfxTpc=15`, маски `0,0,E,F,F,F`) и CUDA. Управляющие
маски уже нулевые (`CTRL_OPT_GPC=0`, `CTRL_TPC=0`, остров `0x820A40=0`),
runtime-маски для очистки нет. Детали: [`STATUS.md`](STATUS.md),
[`RM-TOPOLOGY.md`](RM-TOPOLOGY.md), [`STAGE1-FUSE-SEMANTICS.md`](STAGE1-FUSE-SEMANTICS.md).

## Уже опровергнуто на железе

Запись числа 48 в `0x8C440/448`; WPR-meta flags; драйверный GR-патч
R1–R3; «счётчики SM» на странице `0x820Cxx` (A1); скрытый per-SM массив
в BAR0; очистка любой runtime-маски. Повторять без нового механизма
нельзя — см. `KNOWN-ISSUES.md` §4 и историю SM-count.

## Внешние данные (ноябрь–декабрь 2026), изменившие оценку

1. **GA100 / CMP 170HX — полный путь доказан на чужом железе.**
   Формула `STATUS = OPT | (RECONFIG & ~OVR)`; волатильный SW-IFF
   (записи переигрываются fuse-блоком на FLR до devinit) поднимает
   целые GPC (74→122/108 SM); те же маски затем сжигаются FF-записями
   (10 ГБ карта — через RIR-гейт, 8 ГБ — только через voltage glitch).
   Источники: cmp.wiki *Full SM unlock*, *SW-IFF unlock on the 10 GB
   card*, *Fuse reference*; Kate Land, *Using voltage glitching to
   unleash the A100 in my mining card* (2026-11-10);
   `dalzyu/pico-ga100vfi`.
2. **GA102 / CMP 90HX — окно записи не открыто.** `Aubrey3281/90hx-vfi`:
   5000+ выстрелов NVVDD, goldilocks не достигнут (DSOV всегда 1);
   FF-карта GA102 построена по утечённому хидеру NVIDIA (провенанс
   см. там; числа на GA104 не переносятся), burn не выполнен.
   Сообщалось, что IFF-записи на 90HX работают, FF — нет (truvv0r,
   cmp.wiki). RIR на потребительских Ampere нет.
3. **GA104 — идёт обратимый эксперимент по нашему вопросу.**
   `physicsdolphin/nv-uefi-unlocker` discussion #332 (2026-12-10,
   RTX 3060 Vision GA104): волатильная запись сырого
   `OPT_TPC_DISABLE` через SEC2-payload с чтением STATUS до/после FLR;
   таблица исходов записана заранее. Stage 0 выполнен, результат
   Stage 1 на момент написания не опубликован. Тот же проект
   (`ssdiag` 0.8.x, issue #169) независимо подтверждает адреса банков
   `0x820760/0x820838/0x820C38`, 11-бит FF-grammar для GA10x
   (576 строк, IFF-окно из `0x820050`) и нормальное стоковое состояние
   consumer-GA10x: `EN_SW_OVERRIDE=1`, `0x8203F0=0`, `DSOV=1`.
   Их предшествующий вывод: CTRL — remove-only, контрпример с
   L2-resurrection отрицателен; запись в сырой OPT никем не тестировалась.
4. **Дополнение 2026-12-30 (после наших прогонов).** Discussion #332 закрыт
   без результата (подтверждённого GA104 TPC-реактивирования нет);
   [issue #404](https://github.com/physicsdolphin/nv-uefi-unlocker/blob/main/docs/evidence/issue404-ga10x-resense-blocked-1229/README.md)
   на GA104 `2484` (три раунда, 6/27/59 записей, 13/13 OPTB+FEAT PLM открыты)
   и на GA102 показал, что программная стена —
   `SECURE_FUSE_RESENSE_DISABLE (0x00821058)=1`: OPT-shadow не коммитится
   даже при прямом клире. Наша карта уже имела то же значение в
   `out/ssdiag-swiffarm-r3.txt:224,349`. Это независимое подтверждение вывода
   Phase 4 и уточнение его механизма; подробности —
   [`PERFORMANCE-LEVERS-2026-12.md`](PERFORMANCE-LEVERS-2026-12.md).

## Маршруты к дополнительным SM

| Маршрут | Предел | Условие |
|---|---|---|
| A. Волатильная shadow-запись OPT_TPC/OPT_GPC через V67 | 32 → 46 | STATUS должен принять запись и пережить FLR |
| B. RECONFIG OVR (`0x820A40+4g`) | +2 за TPC | только если блок держится RECONFIG-битом |
| C. SW-IFF replay на FLR | 46–48 | overlay на GA104 должен армяться без DSOV=0 |
| D. FF burn через VFI | потолок по defective | **заблокирован**: одна карта; на GA102 окно никогда не открывалось |

## Phase 1: census v2 (подготовлено 2026-12-13)

`GR_TOPOLOGY=1` сборка печатает формат `GRTOPOFMT 2`: прежние строки
fmt-1 без изменений плюс `GRTOPO2` — fuse-контроллер/гейты, сырые банки
`OPT_TPC_DISABLE` (`0x820760+4g`) и fused RECONFIG (`0x820788+4g`),
per-TPC defective/`_CP` кандидаты (GA100-таблицы, не верифицированы на
GA104), PES status, сырые банки fuse-слов, media-disable/status,
памятные триплеты FBP/FBPA/FBIO. Только чтения: 0 записей в снапшоте.

Сборки (GCC 12.5.0, gnu-efi 4.0.0, блобы GA104 вне git):

| Сборка | MD5 | Размер | Статус |
|---|---|---|---|
| release (контроль неизменности) | `3C076AF7CF7C2BDA65FDA01F7678982C` | 680960 | байт-в-байт эталон; новых строк census в PE нет |
| `GR_TOPOLOGY=1` | `C980F9692885BB08D36BF8DBF068B062` | 685056 | PASS на железе, лог `usb-log-sm48-census-r1.txt`, 4898 мс |
| `SM48_PROBE=1` (Phase 2a host) | `2F87B262FAD4526953086760EB0C0C86` | 685568 | PASS на железе: `HOSTWR res=UNCHANGED` (host-путь закрыт) |
| `SM48_PROBE=1` (Phase 2b V67) | `9270CF29A46994EB8338EBC9F781B3DB` | 685568 | PASS на железе: `V67WR res=UNCHANGED` |
| `FUSEROWS=1` (Phase 4 prep) | `07775260225255ADC99DEFE94BCCEBE5` | 688640 | PASS на железе, дамп 768 строк |
| `SWIFFTEST=1` (Phase 4 prep) | `0782E12631DBC5AE11854E30F5035A69` | 686080 | PASS на железе: `res=DROPPED` (host-путь закрыт целиком) |
| `SWIFFARM=1` falcgen (Phase 4) | `744CD8A6F0E283023C5EF1B4F8D29824` | 815616 | PASS-лог, arm `ABORTED slot=456`: falcgen ga102 цепочка на нашем GA104-booter не выстреливает (witness=0) |
| `SWIFFARM=1` interleaved r1 (witness 0x1480) | `545BB24DC8A2BFC26371BE458FCB1948` | 688640 | PASS; `WITNESS DROPPED` на PBUS-scratch — неоднозначно |
| `SWIFFARM=1` interleaved r2 (witness FUSEADDR) | `F7B1B6B9CAA9D5DEBCA8CDF2EB34A2CC` | 688640 | PASS; `WITNESS DROPPED` (`0x23F`) — witness снят с гейтов (staging может сбрасываться после выстрела) |
| `SWIFFARM=1` interleaved r3 (без witness-гейта) | `B1BC12CC446AD6541A3C5B0FBF81BD49` | 688640 | PASS, `ARMED slots=62`; replay не применил: SM=30, STATUS 0x31, слоты нулевые |
| `SWIFFARM=1` interleaved r4 (crafted WDATA + host-коммит) | `794648C070C096B5D33E10396058577A` | 688128 | **записано и сверено; не загружено** |
| `SWIFF2=1` r5 (mini-replay) | `2A8B753F6CB227B7230BC6AB7F900751` | 686080 | replay исполняется (fwsec FAIL на циклах с окном без стока); после финального FLR GPU не enumerated — восстановление через POST |
| `SWIFF2=1` r0 (окно после слота) | `57C8C2E4276C7172FDE95A266F85B6B4` | 686080 | PASS; `SLOT DROPPED`, но выстрел `IFF_RECORD` живой (`iff_rb=0x023F0202`) |
| `SWIFF2=1` r1 (окно до слота) | `FA8B4559C22DC1F56AD8EAE8D50CFFFA` | 686080 | PASS; `SLOT DROPPED`, `swf_rb=0` — host-коммит не липнет |
| `SWIFF2=1` r2 (коммит V67) | `6041A44990408A05B880ADEC5BFEDC03` | 686592 | PASS; `SLOT DROPPED`: коммит-выстрел сработал (`swf_rb=1`), но его FLR сбросил `FUSEADDR` 514→0x23F до исполнения |
| `SWIFF2=1` r3 (коммит без FLR) | `58152DD4150C9744B98F2E41F6B00D1E` | 687104 | PASS; `DROPPED`: staging цел (`addr_rb=514/514`), но noflr-выстрел не стреляет (`swf_rb=0`) |
| `SWIFF2=1` r4 (WDATA выстрелом №1, коммит №2) | `187D68A459036B1AFC4717FC6C8F92D2` | 687104 | **записано и сверено; не загружено** |

Аппаратный цикл (выполняет пользователь): записать `unlock_grtopo.efi`
осознанно как новый билд (`flash-build.ps1 -AllowNewBuild` либо ручная
замена по BUILDING.md), до загрузки запустить `reset-stick-log.ps1`,
загрузиться с USB, затем `pull-log.ps1 -Tag sm48-census-r0` и
`verify-log.ps1` (требует полные GRTOPO fmt-2 блоки PRE и POST).
`verify-log.ps1` на этой машине не запускался (нет pwsh) — логика
проверена симуляцией на fmt-1 логе E0 и синтетическом fmt-2.

### Интерпретация результата

Для каждого отключённого юнита сопоставить в одном снимке:
`STATUS` бит set + какой из банков его объясняет:

- бит есть в `opt_tpc`/`OPT_GPC_DISABLE`, defective-бита нет → кандидат
  на маршруты A/C (восстанавливаемый диапазон);
- бит только в `reconf_fused` → маршрут B;
- defective-бит set → юнит мёртв для любых маршрутов.

Потолок карты: `SM_max = 2 * Σ живых TPC по всем GPC, где GPC не
defective и TPC не defective`. Если ceiling < 48, цель — ceiling.
Совпадение defective-кандидатов с GA100-таблицей считать доказанным
только при полном совпадении expected/observed по всем 9 отключённым
TPC и GPC-битам; иначе банки остаются сырыми данными для дифференциальной
карты (метод `ssdiag --fuserows`: живой STATUS и строки fuse в одном
прогоне, device-id self-check).

## Дальнейшие фазы (гейты)

- **Phase 2a** (host-write): **выполнена, host-путь закрыт.**
  Лог `usb-log-sm48-probe-r0.txt` (PASS): interlock пройден
  (`raw=1, status=0x31`), запись `0x820768=0` с хоста молча дропнулась,
  readback `raw=1 status=0x31 res=UNCHANGED`. PLM-страница OPT с PL0
  читается, но host-записи режутся — нужен привилегированный писатель.
- **Phase 2b** (V67-write): **выполнена, запись не принята.**
  Лог `usb-log-sm48-probe-r1.txt`: payload-цикл отработал полностью
  (FLR → early path → crafted booter → poll), но
  `V67WR raw_rb=1 status=0x31 res=UNCHANGED` — даже привилегированная
  запись в сырой OPT-регистр на GA104 дропается (fuse-controller
  shadow-путь при стоковом DSOV=1 слова не принимает; см. также
  предшествующий контрпример physicsdolphin с L2-resurrection).
  Итог Phase 2: обе программные shadow-записи (host и SEC2) закрыты;
  остаётся replay-механизм на уровне fuse sense — SW-IFF (Phase 4),
  а permanent-путь — FF burn (Phase 5, заблокирован одной картой).
  Проверка SM count не потребовалась: статус не изменился ни до FLR.
- **Phase 3** (целые GPC0/GPC1 → 46): только при PASS Phase 2;
  риск позднего whole-GPC включения (таймауты devinit на GA100) —
  при провале фиксируется и ведёт в Phase 4, не повторяется вслепую.
- **Phase 4** (SW-IFF): дамп строк получен и декодирован (r0, PASS):
  - layout как у GA102: OTP/FPF до ~`0xEE`, FF-пул `0xEF..0x142`
    (84 записи, все type0, 11-бит сигнатура чистая), spare FF rows
    `0x143..0x205` все нулевые (195 строк — бюджет будущего FF-burn),
    IFF-окно `0x206..0x23F` (518..575), хвост `0x240..0x2FF` стабилен.
  - FF-assembly (11-бит, later-wins): device-id `0x248A` найден в
    chain2 по биту **522** (GA102: 531, GA106: 508) — грамматика GA10x
    подтверждена на GA104 позитивным контролем.
  - chain1: TPC-поля — уникальный хит паттерна `[F,F,1,0,0,0]` в
    6-битных полях с шага 6 от бита **117** (GA102: 126);
    `GPC_DISABLE` кандидат — бит **66** (gap до TPC 51 бит, как у GA102;
    ширина 6/7 по одной карте не различима). Блоки: GPC — chain1
    block 6, TPC — blocks 10–13. Подтверждение differential'ом
    (3070 Ti полная) — только для будущего FF-burn, она заблокирована.
  - IFF-поток декодируется грамматикой GA100 без остатка:
    WRITE_DW парами и MODIFY_DW тройками, цели включая
    `0xC800/C804/C808/C844/C848`, `0x137098`, `0x118388…`, PMC `0x20C`.
  - Механика arm'а по `iff_apply` (GA100): окно не проваливается в
    массив — все слоты заполняются (свои записи + дословная копия
    стока), `IFF_RECORD` расширяется вниз, FLR переигрывает на sense.
    На GA104 сток уже `EN_SW_OVERRIDE=1`; открытый вопрос — host-путь
    записи слота (`FUSEWDATA` PLM `0xFFFFFF8F`, bit4=0).
  - Host-тест выполнен: **DROPPED целиком** — дропнулись все host-записи
    в fuse-контроллер (`IFF_RECORD` readback остался стоковым, слот
    пуст). Нужен привилегированный мульти-запись payload.
  - Попытки arm'а (все на железе, логи в BUILDS):
    1. falcgen-шаблон (ga102/six) на нашем booter — цепочка не
       выстреливает (witness=0), `ABORTED slot=456`.
    2. Interleaved swwr по одному слоту (swiff2 r0–r5): выстрел
       `IFF_RECORD` летит всегда; `FUSEWDATA` crafted-выстрелом и
       host-коммит по отдельности не верифицируются (CMD_READ на GA104
       читает массив, не overlay). Mini-replay (окно 514..515 без стока)
       ломает fwsec на циклах и не поднимает GPU в Windows — replay
       исполняется, стоковые записи ему нужны для GSP.
    3. Полный arm ×3 разными staging-схемами (prepatched WDATA,
       crafted WDATA + host-коммит, MODIFY_DW форма): все `ARMED`,
       загрузка ~3 мин, Windows поднимается, но **SM=30, STATUS 0x31,
       opt_tpc=1** во всех случаях.
  - **Вывод по Phase 4: ветка закрыта.** Совокупность улик (стоковые
    копии потока исполняются — иначе fwsec в Windows падал бы как в
    mini-replay; слоты пишутся — иначе replay вставал бы на первом
    слоте с тем же эффектом) показывает: интерпретатор на GA104
    исполняет поток на sense, но записи в fuse OPT-регистры
    (`0x820768` WRITE и MODIFY) в эффективный floorsweep не коммитятся
    при стоковом `DISABLE_SW_OVERRIDE=1`. На GA100 тот же приём работает
    только с открытым гейтом (RIR burn / glitch). Остающиеся пути к
    дополнительным SM — снятие DSOV-гейта (VFI, Phase 5) либо FF-записи
    (тоже требуют открытого гейта). Программных volatile-путей на
    стоковой карте не осталось; повторять arm-варианты без нового
    механизма не следует.
- **Phase 5** (FF/VFI): офлайн-подготовка завершена, исполнение
  запрещено при одной карте. План из дампа r0 этой карты:
  - Кодирование GA10x подтверждено перекодированием существующих
    записей (chain1 block6: chunk `0x283` ↔ word `0x14180181` в дампе
    совпали бит-в-бит); chain2 devid@522 = `0x248A`.
  - Записи (chain1, later-wins, spare rows с `0x143`, резерв
    `0x201..0x205` не трогаем, бюджет 190 строк):
    1. row `0x143`: block6 как есть (`0x14180181`) — валидация
       write-пути (ненулевая запись читается обратно; не легла — стоп);
    2. row `0x144`: block10 → 0 (`0x00000281`) — снимает TPC_GPC0;
    3. row `0x145`: block11 → 0 (`0x000002C1`) — снимает TPC_GPC1/GPC2.TPC0;
    4. row `0x146`: block6 → `0x280` (`0x14000181`) — снимает
       GPC_DISABLE биты 0–1, соседние биты блока (73, 75) сохранены.
    Blocks 12/13 уже нулевые — записей не нужно. Порядок: сначала
    валидация, потом TPC, GPC последним (префикс плана при обрыве
    окна безопасен). Data=0 записи readback'ом не верифицируются —
    эффект смотреть по shadow-регистрам после cold boot.
  - Перед любым burn'ом обязательно: (а) запасная карта;
    (б) per-TPC defective по GA104-подтверждённым адресам (сейчас
    только GA100-кандидаты, все нули — недостаточно для burn'а);
    (в) goldilocks-окно на GA104 (параметры неизвестны; GA102 не
    открыт за 5000+ выстрелов); (г) план перегенерируется из дампа
    именно той карты, которую жгут. Откат FF-записи — новая запись
    со старым chunk'ом в следующем окне (бюджет строк тратится).
- **Phase 6** (продуктизация): выигрышный volatile write-set в релиз
  только после полного цикла BUILDING.md; откат — текущий эталон.
