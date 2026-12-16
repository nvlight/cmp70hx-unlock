# SM48 Фаза 1: desk-исследование внешних механизмов

Дата: 2026-12-13. Только desk: локальный корпус + веб (GitHub, cmp.wiki).
Железо не трогалось, payload'ы не запускались. Шкалы доказательности:
**[P]** — доказано на железе (указана карта) · **[Code]** — прочитано в
исходниках · **[Rep]** — сообщено и воспроизведено другими · **[Anecd]** —
анекдот/неповторено · **[Inf]** — сильный вывод. Локальная база фактов —
[`SM48-PHASE0-INVENTORY.md`](SM48-PHASE0-INVENTORY.md).

## TL;DR: спор про «DSOV=1» растворяется разделением путей

| Путь | Что пишет | Гейт | Статус |
|---|---|---|---|
| 1. FEAT rate (SS0/SS1, `0x8238xx`) | SEC2 booter payload | гейт DSOV не участвует; работает при `0x820084=1` | ✅ наш текущий анлок |
| 2. Fuse floorsweep (OPT_TPC/GPC через SW-IFF) | интерпретатор fuse-блока при replay | нужен `DISABLE_SW_OVERRIDE=0` **латч** | ❌ на GA104 при стоке не коммитится (наш Phase 4); ✅ GA100 после RIR |
| 3. FF burn (permanent записи в main array) | fuse-контроллер в goldilocks-окне | полная конъюнкция: DSOV=0, SBFE=0, WDATA_WR_SECURE=0, PLM открыты, CRC ok | ✅ GA100; на GA104 окно не открыто никем |

Вывод: заявление physicsdolphin «`DISABLE_SW_OVR_STAT=1` не блокирует
override и виден на всех разблокированных картах» истинно **только для
пути 1**. Их собственный goldilocks-код для путей 2/3 требует DSOV=0.
Локальный вывод Phase 4 («replay исполняется, OPT не коммитится при
DSOV=1») с внешними данными **не противоречит**; противоречие было в
формулировках. Ни один внешний источник не показывает коммит OPT
floorsweep при DSOV=1 ни на одном кристалле.

## WS-A. Семантика гейта

### A-источники

1. **physicsdolphin/nv-uefi-unlocker (ssdiag/diag-unlock), [Code]+логи.**
   Регистры: `EN_SW_OVERRIDE=0x820040`, `DISABLE_SW_OVR_STAT=0x820084`,
   `FUSE_OPT_FEATURE_OVR=0x8203F0` — это **разные** регистры разных путей.
   Трипл `1/1/0` подтверждён same-boot на разблокированных GA102/GA106/
   GA104M/AD102 и 7 стоковых AD102 (issue #328) — т.е. норма для consumer.
   `EN_SW_OVERRIDE=1` стоково объясняется тем, что VBIOS app08 пишет его
   сам при каждой загрузке. FEAT-вердикт кода не консультируется с
   DSOV вообще. Goldilocks-вердикт того же кода (GA10x-профиль): окно =
   DSOV bit0=0 + CRC nibble 5 + `PLM_FUSECTRL(0x8200F8)` открыт + FUSECTRL
   idle `0xE0040000`; burn-ready добавляет 15 sec-алиасов в нуле +
   WDATA_WR_SECURE=0 + SBFE=0 (GA10x SBFE — `0x820314`, не GA100 `0x821108`).
   `APP08_WRITE_GATE` — отдельный VBIOS-internal гейт (`0x8203F4/0x8204E4` +
   PL2 биты `0x823B24/28`), не host-путь.
   URL: https://github.com/physicsdolphin/nv-uefi-unlocker (tools/diag-unlock.py, tools/ssdiag/main.rs)
2. **GA10B nvgpu (NVIDIA open driver), [Code].** `tpc_gv11b.c`
   (`gv11b_tpc_pg`): если железо уже floorswept-нуло TPC (`STATUS!=0`),
   маска пользователя, пытающаяся *un-floorsweep*, отклоняется (`-EINVAL`);
   принимается только суперсет fused-off бит. Пишет CTRL, поллит STATUS
   до равенства. Контракт: `STATUS = fused_disable | CTRL_additional`;
   CTRL может только **добавить** отключений. Следовательно запись в
   CTRL-регистры (`0x820838+4g`) SM добавить не может ни при каком DSOV —
   локальный Phase 2 вывод согласуется.
   URL: https://raw.githubusercontent.com/OE4T/linux-nvgpu/patches-rel-36/drivers/gpu/nvgpu/hal/tpc/tpc_gv11b.c
3. **cmp.wiki GA100 lab (CMP 170HX 10GB, 74→122/108 SM), [P-GA100].**
   DSOV = бит 5 строки 0 фьюзов (primary) и строки 1 (redundant);
   недостижим FF-записями, читается как латч («reads latched hardware
   state»). Сбросы: FLR replay-ит SW-IFF, но **не пересенсит гейт**
   (после RIR-burn `0x820084` остался 1 после FLR, стал 0 после bus
   reset); secondary bus reset / cold boot пересенсят; bind+unbind
   драйвера открывает PLM'ы; power cycle убивает overlay. SW-IFF
   precondition: `0x820084=0`, `0x8200E0=0x8200F4=0xFFFFFFFF` (F4 напрямую
   не открывать — карта терялась), `IFF_RECORD=0x01fb01e8`,
   `EN_SW_OVERRIDE=0` на момент arm. Формат: op-слово
   `((addr>>2)<<6)|op`, WRITE_DW `0x3D`, MODIFY_DW `0x3C`; первая запись
   стрима — `EN_SW_OVERRIDE=1` (`0x0820043D`); все слоты заполнены
   (интерпретатор останавливается на первом пустом).
   URL: https://cmp.wiki/wiki/SW-IFF_unlock_on_the_10_GB_card ·
   https://cmp.wiki/wiki/RIR_fuse_burn

### A-выводы для GA104

- DSOV-first внутри SW-IFF стрима (старый кандидат E-3): на GA100 гейт —
  латч фьюзов строк 0/1, не пересенсится FLR; запись в тень `0x820084`
  внутри стрима латч не изменит **[Inf для GA104]**. Вердикт: **закрыть**,
  если только наш ssdiag-исходник не покажет иного; прямого GA104
  доказательства нет ни за, ни против — помечено как остаточная неизвестность.
- Локальные ssdiag-выводы нашей карты (`out/ssdiag-swiffarm-r3.txt:199,205,331`):
  `EN_SW_OVERRIDE=1`, `FUSEWDATA_PLM=0xFFFFFF8F` (закрыт на PL0),
  DSOV bit0=1 — полностью стоковый трипл. Host-arm дроп объясняется
  закрытым `0x8200F4`-PLM **независимо** от DSOV (два достаточных блокера).
- Открыто: GA104-семантика `0x8203F0` (у нас 0, как на всех consumer GA10x —
  путь 1 открыт, что и работает), точное место commit-гейта интерпретатора
  (per-write/per-bank/global) — нужен исходник интерпретатора ssdiag
  (`iff_apply`) для GA10x-варианта; локально не вендорен.

## WS-B. Writer, payload, #332

### B1. #332 состояние (проверено фетчем дискуссии, 2026-12-13)

Discussion #332 (RTX 3060 Vision OC GA104 `10de:2487`, oliboy234):
Stage 0 read-only завершён; Stage 1 — только дизайн мейнтейнера. Payload:
falcgen 0.3.3 `--family ga102 --gate six`, 3 записи
`0x820764=0x0, 0x1480=0xc0de0001, 0x823804=0xFFFFFFFF` (PLM flip последним),
sha256 `cea9b3b7…`, replay-верифицирован на GA102 booter. Arm N (без FLR,
chain в GRUB) / Arm F (loader FLR сам). Для Windows Arm N неприменим
(handoff без FLR отклоняется, B7 из их же заметок) — у нас возможен
только Arm F + pre-FLR чтения, которые логирует сам loader.
URL: https://github.com/physicsdolphin/nv-uefi-unlocker/discussions/332

### B2. Чем это отличается от нашего probe-r1 (локально)

Наш V67-arm писал **одну** запись патчем A/V в payload (`phi+0xf948/f960`,
как render-маски) и читал UNCHANGED. falcgen six-write lane доставляет
до 6 записей **одним выстрелом без host-записей между**; field-proven
на GA106 (6/6, attempt B5, 2026-11-30 — по заявлению автора, [Rep]).
Для прямой shadow-записи (одна запись) атомарность вряд ли решающа, но
для SW-IFF стейджинга (FUSEADDR+FUSEWDATA+commit) — это новый механизм
относительно наших interleaved host-попыток, где host commit стабильно
дропался. Локально falcgen 0.3.3 доступен (`~/sm48work/falcgen-0.3.3`,
ELF x86-64, работает `--help`), а также существуют два офлайн-артефакта:
`~/sm48work/fc/A.bin` (манифест: `0x820004=0x514, 0x82000c=0x820043d,
0x820088=0x1` + witness) и `W.bin` (`0x820050=0x23f01c8` + witness).
⚠ Оба требуют полного ревью перед любым железным использованием;
манифесты сами помечены «hardware execution is a separately gated
decision». В Фазе 1 не запускались.
URL falcgen: https://github.com/physicsdolphin/nv-uefi-unlocker (tools/falcgen)

### B3. Дифференциал 3070 Ti

Не выполнен: публичных ssdiag-дампов именно 3070 Ti с нужными строками
в локальном корпусе нет; метод (STATUS+fuserows в одном прогоне) описан
в [#169](https://github.com/physicsdolphin/nv-uefi-unlocker/issues/169)
и `docs/SM48-RESEARCH.md:163-165`. Остаётся desk-задачей Фазы 2.

## WS-C. RIR / goldilocks / glitch (desk-only; реализация — spare-карта)

- **RIR [P-GA100, только 10GB GA100 `10de:2082`]:** 8 строк × 32 бита =
  16 слотов × 16-бит записей через `DEBUGCTRL(0x820060)` RWL-апертуру;
  запись `0x00950015` в строку 0 форсит биты 5 строк 0 и 1 в 0 (DSOV);
  только 0→1 по фьюзам, гуарды в туле lixiangwuxian/170hx-rir-tool.
  На 8GB GA100 все 16 слотов заняты/отравлены — RIR недоступен.
  URL: https://cmp.wiki/wiki/RIR_fuse_burn ·
  https://raw.githubusercontent.com/lixiangwuxian/170hx-rir-tool/main/README.md
- **GA102 90hx-vfi [fact-негатив]:** NVVDD 5050 выстрелов, PERST#
  shaping 276, 1V8 FB 150, PEX_DVDD ~29 — goldilocks 0 раз, DSOV всегда 1,
  CRC `0x4555`, дифф 768 строк = 0. Single-row FF probe не взялся.
  **MSVDD [Anecd]:** ветки `fb-msvdd`/`pwmvid-msvdd` — «third-party report
  says an MSVDD dip opens the window; not yet repeated», без имени
  репортёра и логов; на main ветке MSVDD выстрелов ноль.
  URL: https://github.com/Aubrey3281/90hx-vfi/blob/main/docs/90hx-goldilocks.md
- **GA104 выводы:** RIR-формат/наличие свободных слотов на GA104 неизвестны
  (наш spare FF-пул `0x143..0x205` — не RIR); sense-rail GA104 неизвестен;
  стрельба по единственной карте запрещена независимо от desk-выводов.

## WS-D. Каналы: VBIOS, драйвер, BYOVD

- **VBIOS.** Локально доказано: FWSEC PROD/DBG + 3 sig-слота RSA3K в VBIOS
  (`docs/history/70HX-VBIOS-ANALYSIS.md:86-107`); FRTS-команда в ROM пуста,
  собирается GFW/GSP при POST (`:218-227`). Неизвестно: аутентифицируется ли
  VBIOS при загрузке на GA104 (прецеденты nvflash — desk-задача, требуется
  бинарь и дизасм INIT-токенов); трогает ли VBIOS-код fuse-контроллер
  (строка ssdiag про APP08 — [Anecd] до декодирования).
  SPI-программатор у владельца есть → read-only дамп своей карты дешёвый
  первый шаг (сверка с `GA104-etalon.rom`, который с нашей VROM не идентичен).
- **Драйвер 616.92.** Публичный RM — только GET по топологии
  (`docs/STAGE1-FUSE-SEMANTICS.md:89-125`); RE-PATCH точки 610.74/GA102
  (`docs/history/RE-PATCH-PROCEDURE.md:51-99`) на 616.92/GA104 не сверены.
  Бинарник `nvlddmkm.sys` локально не найден — desk-RE отложен до его
  появления; без него D2 не закрывается.
- **BYOVD (принят владельцем).** Локально: ThrottleStop.sys — physmem RW
  (write-ioctl существует, обёртка read-only, `src/tools/bar0-read.py:15-32`);
  WinRing0x64.sys — PCI config (`src/tools/pci-config-dump.py:47-92`).
  Внешне xrip оба использует для Gen2 из Windows. Для SM48 BYOVD даёт
  только (a) триггер FLR/PnP-restart из ОС и (b) возможную доставку
  mailbox-загрузки; сам commit-гейт пути 2 он не снимает (WS-A).
  Риски: Win11 vulnerable-driver blocklist/HVCI, BSOD, палимость античиту.

## Ранжированная очередь volatile-экспериментов (Фаза 2, НЕ начата)

Каждый — обратимый, с интерлоком, флагом default 0, заранее записанными
PASS/FAIL маркерами, по протоколe AGENTS.md. Ни один не является
повтором закрытого из Фазы 0 §7.

| # | Эксперимент | Что нового vs закрытого | Риск | Spare? |
|---|---|---|---|---|
| E-1 | #332-стиль direct shadow probe: falcgen six выстрел `0x820768=0x0` + witness + PLM flip последним, Arm F, pre/post-FLR чтения raw+STATUS | falcgen-grammar (6 записей одним выстрелом, PLM последним), Arm F-семантика, value `0x0` в raw (не `0x30`) | низкий: volatile, выжил бы даже probe-r1-стиль; восстановление POST | нет |
| E-2 | SW-IFF arm с payload-внутренним стейджингом+коммитом (по типу `fc/A.bin`+`W.bin` после ревью): все записи одним six-выстрелом, без host interleave | устраняет host-commit дроп (SWIFF2 r1) и FLR-сброс FUSEADDR (r2) | средний: прецедент mini-replay Code 43/D3 (`out/BUILDS.md:143`); восстановление POST обязательно | нет |
| E-3 | Post-FLR host/BYOVD запись raw OPT из ОС после открытия gate (Stage-2 стиль #332) | тайминг после FLR vs до | низкий-средний; host-дроп уже наблюдался (r0), шанс низок | нет |
| — | DSOV-first в SW-IFF стриме | — | **исключён WS-A** (латч фьюзов, FLR не перелатчивает) до обратных доказательств | — |
| — | armed E1 / RIR / FF burn / glitch / SPI-патч VBIOS | — | необратимо или неизвестно | **да, обязательно** |

## Остаточные неизвестности (честный список)

1. Место commit-гейта интерпретатора GA10x (нужен исходник `iff_apply` ssdiag).
2. RIR-слоты и формат на GA104; sense-rail GA104.
3. Дифференциал 3070 Ti (WS-B3) не выполнен.
4. VBIOS-аутентификация GA104; `nvlddmkm.sys` 616.92 локально отсутствует → D2 открыт.
5. Причина r3 (T3 Фазы 0): staging vs гейт vs CMD_READ≠overlay.

**Готовность Фазы 1:** WS-A разрешён до уровня «какой гейт и почему»;
WS-B — дизайн #332 разобран, локальный falcgen доступен, артефакты fc/
требуют ревью; WS-C — desk завершён с вердиктом «реализация только со
spare»; WS-D — частично (VBIOS-остаток и драйвер-RE требуют бинарей/
дампа владельца). Дальше по плану — только E-1/E-2/E-3 как отдельные
эксперименты по протоколу, железо в Фазе 1 не трогалось.
