# Raw-журнал UEFI-приложения

## Назначение

Журнал — главный источник аппаратной приёмки. Единственный носитель —
**ESP-файл**: при загрузке EFI на ESP системного диска приложение пишет
предвыделенный `\EFI\70HX\70HXLOG.DAT` своим BlockIo/FAT-писателем.
Raw-запись на GPT-диск не используется никогда: LBA 4 000 000 там — чужие
разделы. Формат тела одинаков для всех сборок: `CMPUNLOG v1 … END`.

## Контракт записи

- начало содержит `CMPUNLOG v1` и профиль карты;
- текст хранится в ASCII; неподдерживаемые символы заменяются `?`;
- сектор считается действительным только после полной записи;
- последний незаписанный буфер теряется при выключении питания;
- завершённый прогон заканчивается `END   ---- end of log ----`.

`END` нельзя заменять промежуточным успехом. Лог с правильными SS/GFX строками,
но без финального `END`, считается оборванным.

### ESP-файл (единственный путь)

При загрузке EFI на системном ESP raw-область не используется никогда: на
GPT-диске LBA 4000000 — это чужие разделы. Вместо неё `log_init` пробует
ESP-sink на томе загрузки:

- файл `\EFI\70HX\70HXLOG.DAT` (по умолчанию 4 МиБ, допустимо 1–16 МиБ),
  созданный `out\install-esp.ps1`
  нулями; кластеры файла уже зарезервированы FAT установщиком;
- EFI пишет только данные файла по его кластерной цепочке своим
  BlockIo/FAT-писателем — FAT, каталог и размер не правятся,
  SimpleFileSystem не используется (на целевой AMI-плате вешает прошивку);
- сектор 0 файла не используется (как sector 0 raw-области), текст —
  с сектора 1; перед каждым прогоном файл обнуляется целиком, поэтому
  хвост прошлого прогона в текущий не примешивается;
- sink включается только если цепочка кластеров точно соответствует
  размеру файла, рядом лежит собственный `70HXUNLK.EFI`, а после первой
  записи readback заголовка совпал. Иначе — экран и честный отказ
  в `[log] ESPLOG mode=none reason=...`; raw-запись на GPT-диск запрещена;
- маркеры в логе: `[log] ESPLOG mode=esp-file ...` на экране и строка
  `ESPLOG mode=esp-file ...` в теле. Формат тела (`CMPUNLOG v1`, `END`)
  тот же, поэтому `verify-log.ps1` работает без изменений критериев;
- читается `out\read-log.ps1 -EspFile` / `out\pull-log.ps1 -EspFile -Tag ...`
  (ESP монтируется временно и размонтируется).

Повторный вход в том же цикле загрузки (прошивка выполнила запись снова после
возврата из первого прогона) намеренно **не пишет второй лог**: ранний
REENTRY-passthrough в начале `efi_main`, до `log_init`, возвращает управление
прошивке по уже разлоченным SS0/SS1. Отсутствие второго журнала при ESP-записи
первой в BootOrder — ожидаемое поведение исправленной сборки, а не потеря
данных. Признак повторного входа на экране: `REENTRY (early): карта уже
разлочена в этом цикле — passthrough`.

### GR topology census

Сборка с `GR_TOPOLOGY=1` добавляет read-only формат `GRTOPOFMT 2`
(до 2026-12-13 — `1`). Она обязана содержать два полных блока:

```text
GRTOPO BEGIN PRE read-only
GRTOPO PRE FUSE ...
GRTOPO PRE EFFECTIVE ...
GRTOPO2 PRE FUSECTL ...
GRTOPO2 PRE GATES ...
GRTOPO PRE PTOP ...
GRTOPO PRE GPC0 ...
GRTOPO2 PRE GPC0 ...
...
GRTOPO PRE GPC5 ...
GRTOPO2 PRE GPC5 ...
GRTOPO2 PRE BANKS ...
GRTOPO2 PRE BANKSB ...
GRTOPO2 PRE MEDIA ...
GRTOPO2 PRE MEMFLR ...
GRTOPO2 PRE MEMFLR2 ...
GRTOPO PRE CORR ...
GRTOPO END PRE
```

Второй блок имеет стадию `POST` и снимается перед финальным FLR. Наличие
`GRTOPOFMT 1` или `2` делает оба блока обязательными для `verify-log.ps1`;
формат `2` дополнительно требует ровно по одному `FUSECTL/GATES/BANKS/
BANKSB/MEDIA/MEMFLR/MEMFLR2` и шесть строк `GRTOPO2 ... GPCn` на стадию.
В обычном release-логе без формата проверка остаётся необязательной.
Эти строки доказывают только прочитанные значения MMIO, но не исправность
скрытых блоков.

Строки `GRTOPO2` (census v2, SM48 Phase 1):

- `FUSECTL` — fuse-контроллер: `ctrl` (`0x820000`), `iff` (`0x820050`
  IFF_RECORD), `dbg` (`0x820060`), `crc` (`0x820070`), `enprog`
  (`0x820078`), `disprog` (`0x82007C`);
- `GATES` — `featovrdis` (`0x8203F0`), кандидаты SBFE `sbfe_a`
  (`0x820314`, адрес GA102) и `sbfe_b` (`0x821108`, адрес GA100), PLM
  `plmwd/plmctrl/plmopt` (`0x8200F4/F8/FC`);
- `GPCn` — `opt_tpc` (`0x820760+4n`, сырой OPT_TPC_DISABLE), `reconf_fused`
  (`0x820788+4n`), `tpcdef_cand` и `cp_tpc` (адресные таблицы-кандидаты
  из GA100-литературы, **на GA104 не верифицированы** — сырые значения
  для корреляции со STATUS в том же снимке), `pes_stat` (`0x820DBC+4n`);
- `BANKS/BANKSB` — сырые банки `0x8203A0..` / `0x8205C0..` (8 слов),
  `gpc_cp` (`0x82022C`);
- `MEDIA` — статусы NVDEC/NVENC/NVJPG/display и OPT-disable слова media;
- `MEMFLR/MEMFLR2` — disable/defective/status триплеты FBP, FBPA, FBIO.

Поле fmt-1 `reconf=` в строке `GRTOPO ... GPCn` читает банк `0x820A40`;
по GA100-литературе это OVR-остров отмены RECONFIG, а не fused RECONFIG
(для него в fmt-2 есть отдельное поле `reconf_fused`). Имя fmt-1 поля
сохранено ради совместимости формата.

### SM48 volatile probe (Phase 2a)

Сборка `SM48_PROBE=1` (цель `unlock_sm48probe.efi`, только вместе с
census) выполняет не более одной волатильной записи сразу перед
POST-снимком и финальным FLR. Рука 2a (host MMIO) показала дроп записи
(исторический лог SM48 Phase 2a: `HOSTWR res=UNCHANGED`); текущая рука —
SEC2/V67 payload. Маркеры:

```text
SM48PROBE BEGIN v67-write gpc2_tpc0 raw=... status=... gpc_disable=...
SM48PROBE V67WR raw_rb=... status=... res=CLEARED|UNCHANGED
SM48PROBE HOSTWR raw_rb=... status=... res=CLEARED|UNCHANGED
SM48PROBE REFUSED precondition raw=... status=... gpc_disable=...
```

`REFUSED` означает, что interlock не увидел точных census-значений
(`raw=1, status=0x31, gpc_disable=3`) и запись не выполнялась.
`HOSTWR` — readback сразу после записи и до FLR: `res=CLEARED`, только
если STATUS GPC2 стал `0x30`. `verify-log.ps1` при наличии `BEGIN`
требует ровно один исходный маркер. Переживание записи через FLR из
UEFI-лога не доказывается: вердикт — число SM в Windows после загрузки
(32 вместо 30). В релизной сборке маркеров нет.

### Media-disable shadow probe (MEDIA_PROBE)

Сборка `MEDIA_PROBE=1` (цель `unlock_mediaprobe.efi`, только вместе с
census) выполняет два волатильных V67-выстрела по media-полям
(`OPT_NVENC_DISABLE 0x820414`, `OPT_NVDEC_DISABLE 0x820378`) по образцу
xrip PR #82 — но на GA104 примитив re-sense из тех PR не работает
(#169), поэтому проба именно замеряет, пишется ли media-банк:

```text
MEDIAPROBE BEGIN v67-write nvdec_dis=... nvenc_dis=... stat_nd=... stat_ne=...
MEDIAPROBE GATES en_sw=... dsov=... fuwdata_plm=... resense=... ttu_cand_21168=... nvjpg_dis=...
MEDIAPROBE V67WR NVENC addr=0x00820414 rb=... status=... res=CLEARED|UNCHANGED
MEDIAPROBE V67WR NVDEC addr=0x00820378 rb=... status=... res=CLEARED|UNCHANGED
MEDIAPROBE REFUSED precondition ...
```

`REFUSED` — interlock не увидел census-значений (`disables 1/1,
statuses 3/1`). Второй выстрел идёт после свежего FLR-цикла, который
может переснять первый: вердикт по каждому полю — его собственная
строка `V67WR` до следующего FLR. В релизной сборке маркеров нет.

`out/read-log.ps1` включает `MEDIAPROBE` в сводку ключевых строк;
`out/verify-log.ps1` при наличии блока требует ровно один `BEGIN`, один
`GATES` и либо две строки `V67WR` (NVENC и NVDEC), либо один `REFUSED`.
Если блока нет, проверяющий печатает `Note` и не меняет код возврата.
Каждый `MEDIAPROBE V67WR` выполняет собственный `early_unlock_path`, поэтому
ожидаемое число `WPR2 ESTABLISHED` в `verify-log.ps1` увеличивается на число
таких строк (на прогоне fullprobe: 3 базовых + 2 = 5). Комбинированная
исследовательская сборка `FULL_PROBE=1` дополнительно включает `QDRV` и
`RBPROBE`; их контракты — в разделах выше.

### Read-only fuse-row dump (SM48 Phase 4 prep)

Сборка `FUSEROWS=1` (цель `unlock_fuserows.efi`, только вместе с
census) после PRE-снимка читает все 768 fuse-строк командой `CMD_READ`
контроллера (`0x820004`/`0x820000`/`0x820008`), дважды, со сверкой
в загрузчике; `FUSEADDR` восстанавливается в исходное значение.
Команды записи/программирования не выдаются. Формат:

```text
FUSEROWS1 BEGIN rows=768 addr0=... ctrl0=...
FUSEROWS1 row=0x000 val=...
...
FUSEROWS1 END verify_mismatch=0 restore_ok=1
```

При наличии `BEGIN` проверяющий требует ровно один `END` с
`verify_mismatch=0 restore_ok=1`, 768 уникальных строк и отсутствие
`ABORT`. Строки `row=` в сводку `read-log.ps1` намеренно не включены
(768 строк затопили бы ключевые строки); для разбора дамп берётся
из тела лога.

### SW-IFF host-path test (SM48 Phase 4 prep)

Сборка `SWIFFTEST=1` (цель `unlock_swifftest.efi`, только вместе с
census) перед POST-снимком выполняет одну последовательность записи
overlay-слота SW-IFF с хоста (`IFF_RECORD` временно расширен на 4 строки
вниз, слот 514 = `WRITE_DW 0x820040`), читает слот обратно `CMD_READ`
и **восстанавливает** `IFF_RECORD`/`FUSEADDR` до финального FLR —
replay тестовой записи не происходит. Маркеры:

```text
SWIFF1 BEGIN host-slot518m4 iff=... ensw=... addr0=... swf=... plmwd=...
SWIFF1 HOST slot=514 want=... got=... iff_rb=... idle=... res=LANDED|DROPPED
SWIFF1 RESTORE iff_rb=... addr_rb=... ok=1
SWIFF1 REFUSED precondition iff=...
```

`verify-log.ps1` при наличии `BEGIN` требует ровно один исход
(`HOST` или `REFUSED`) и `RESTORE ok=1`; `LANDED/DROPPED` — данные
опыта, не pass/fail приёмки. Интерпретация дампа строк и IFF-потока —
[`SM48-RESEARCH.md`](SM48-RESEARCH.md).

### SW-IFF arm (SM48 Phase 4)

Сборка `SWIFFARM=1` (цель `unlock_swiffarm.efi`, только вместе с
census) перед POST-снимком заполняет 62 overlay-слота SW-IFF
interleaved-выстрелами bendy2-payload (предпропатченный выстрел №1
пишет `FUSEWDATA`, хост ставит `FUSEADDR`, выстрел №2 без FLR коммитит;
окно расширено до слотов). Финальный FLR загрузчика переигрывает
поток. Маркеры interleaved-формы:

```text
SWIFFARM BEGIN arm63 iff=... ensw=... raw=... status=... gpc_disable=...
SWIFFARM WITNESS wit=... res=LANDED|DROPPED
SWIFFARM EXT iff_rb=0x023F01C7 res=ARMED|DROPPED
SWIFFARM SLOT i=<0..62> slot=<455..517> ok=1 swf=... addr=...
SWIFFARM ARMED slots=63
SWIFFARM ABORTED precondition|witness|ext|slot=...
```

`verify-log.ps1` при наличии `BEGIN` требует: `ARMED` требует
`WITNESS` (любой res), `EXT res=ARMED`, ровно 62 или 63 `SLOT ok`
(форма по числу) и ноль `ABORTED`; один `ABORTED` без `ARMED` —
штатно завершённый отрицательный опыт (приёмка лога проходит,
arm — нет). Старая falcgen-форма (`SWITCH`/`wit=` в SLOT, прогон
arm-r0) верификатором по-прежнему распознаётся. Эффект replay
(32 SM) из UEFI-лога не следует: вердикт — число SM в Windows
после загрузки. Прогон длинный (~65 FLR-цикла, 2–3 минуты) —
прерывать нельзя.

### SW-IFF interleaved test v2 (SM48 Phase 4)

Сборка `SWIFF2=1` (цель `unlock_swiff2.efi`, только вместе с census)
пробует собрать один swwr из шагов без FLR между ними: выстрел
bendy2-payload пишет `FUSEWDATA`, затем хост пишет `FUSEADDR` и
`IFF_SW_FUSING=1`; слот читается обратно при стоковом и расширенном
окне, окно восстанавливается третьим выстрелом. Маркеры:

```text
SWIFF2 BEGIN interleave iff=... addr0=...
SWIFF2 SLOT slot=514 want=0x0820043d got=... iff_rb=... swf_rb=... res=REPLAY
SWIFF2 REPLAY window=514-515 final-flr
SWIFF2 REFUSED precondition iff=...
```

Мини-replay форма (r5): окно ровно 514..515, слоты
`WRITE_DW 0x820040` + `0`; финальный FLR загрузчика переигрывает их,
вердикт — `EN_SW_OVERRIDE` в Windows через ssdiag (0 = слоты легли и
replay исполнился; 1 = нет). Старая форма r0–r4 (`got_stockwin`/
`got_extwin`/`RESTORE`) верификатором по-прежнему распознаётся.
Порядок шагов (r0 дал `DROPPED` при рабочем выстреле `IFF_RECORD`:
окно было расширено после записи слота, индекс слота ушёл в минус):
сначала выстрел расширения окна, затем `FUSEWDATA`, затем host
`FUSEADDR`+`IFF_SW_FUSING` без FLR между ними.

`verify-log.ps1` требует ровно один `SLOT` или `REFUSED` и
`RESTORE ok=1`. Третий выстрел внутри себя делает FLR при уже
расширенном окне — если загрузка повиснет после строки `SLOT`,
лечение — полное обесточивание (overlay и `IFF_RECORD` волатильны).

### Read-only ReBAR probe

Сборка `REBAR_PROBE=1` добавляет формат `RBPROBE format=1`. Диагностика не
делает PCI/MMIO-записей и отсутствует вместе со строками маркеров в обычном
release-бинарнике. Полный блок имеет однозначные границы и стадии:

```text
RBPROBE BEGIN format=1 read-only ...
RBPROBE STATE ...
RBPROBE BRIDGE ...
RBPROBE APERTURE ...
RBPROBE VERDICT ...
RBPROBE END read-only
```

`STATE` содержит BAR1/BAR3, XVE `0x88724`, `0x88BBC`, `0x88BC0`, `0x88DCC`
и стандартную PCIe Extended Capability Resizable BAR. `BRIDGE` фиксирует
upstream bridge и его 64-битное prefetchable-окно. `APERTURE` перечисляет
дескрипторы `EfiMemoryMappedIO` и отдельно сообщает, покрывает ли один из них
8-ГиБ выровненный диапазон внутри окна моста.

`VERDICT CANDIDATE` означает только согласованность capability и адресного
окна; это не доказательство безопасной записи и не разрешение включать
`REBAR_EXPERIMENT`. При наличии `RBPROBE BEGIN` проверяющий требует ровно по
одному `BEGIN`, `BRIDGE`, `VERDICT`, `END` и полный набор стадий. В старых и
release-логах без `RBPROBE` проверка остаётся необязательной.

### Opt-in Quadro feature-tier override (`FX_QUADRO_OVR=1`)

Экспериментальная сборка `-DFX_QUADRO_OVR=1` (PR #372, по умолчанию `0`, в
релизе строк и кода нет) добавляет однозначный маркер `QDRV` перед `PREFLR`:

```text
QDRV   SET old=0x%08x -> 0x%08x READOUT_0 0x%08x -> 0x%08x (AON: check in OS)
QDRV   ROLLBACK plm=0x%08x dis=0x%08x old=0x%08x wr=0x%08x ro_before=0x%08x ro_after=0x%08x
QDRV   SKIP plm=0x%08x dis=0x%08x READOUT_0=0x%08x
```

`SET` означает, что `0x00823808 = 0x03900888` принят и `(0x00823814 & 0x33F)
== 0x300`; `ROLLBACK` восстанавливает исходное `0x00823808` при расхождении;
`SKIP` — fail-closed при закрытом `0x00823804` или ненулевом `0x008203F0`.
После FLR MMIO не читается принципиально, поэтому выживание в AON проверяется
только в ОС (BAR0-чтение `0x00823814`), а не строкой `QDRV`. `verify-log.ps1`
контракт релиза не меняет; при наличии `QDRV` это отдельная экспериментальная
стадия, не часть приёмки ESP.

## Жизненный цикл

Единственный цикл — ESP. Пользователь сам перезагружает машину; **снятие и
проверку журнала выполняет только агент**:

```powershell
out\pull-log.ps1 -EspFile -Tag <метка>
out\verify-log.ps1 out\esp-log-<метка>.txt
```

Предварительной очистки не требуется: файл обнуляет EFI при старте записи.
Оговорка: если в этом включении EFI не запускалось, файл хранит прошлый лог —
свежесть доказывает только `END` при фактически выполненной записи.

`pull-log.ps1` сохраняет stdout `read-log.ps1`, включая сводку ключевых строк.
Поэтому отдельные строки встречаются в транскрипте дважды. Для подсчётов
используйте только тело между баннерами; `verify-log.ps1` делает это сам.

## Что доказывает журнал

Журнал может доказать, что конкретный профиль стартовал, достиг нужных стадий,
прочитал ожидаемые регистры и завершился. Запись в ESP-файл подтверждается
строкой `ESPLOG mode=esp-file ...`. Журнал не доказывает сам по себе FPS,
CUDA throughput или работоспособность скрытых блоков — для этого нужны
отдельные измерения и API-проверки.

Минимальные маркеры успешного release-прогона:

```text
CMPUNLOG v1 profile=CMP 70HX (GA104)
G2RMC ... already open 0 of 2
G2RMC ... already open 1 of 2
G2GFX ... GFX_SPEED_SELECT=0x00000004 SET
G2SUM ... readback 0x00000004 OK
END   ss0=0x88888888 ss1=0x00000008 PLM=0xFFFFFFFF
END   ---- end of log ----
```

## Синхронные изменения

При изменении формата или маркера одновременно обновляйте:

1. writer в `src/unlock_v2.c`;
2. `out/read-log.ps1` и `out/pull-log.ps1`;
3. критерии `out/verify-log.ps1`;
4. этот документ и `out/BUILDS.md` после аппаратной проверки.

Полное описание формата, указателей, кольца и исправленных ловушек сохранено в
[`history/LOGGING.md`](history/LOGGING.md).
