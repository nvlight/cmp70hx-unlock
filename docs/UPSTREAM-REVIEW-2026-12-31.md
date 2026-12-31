# Обзор physicsdolphin/nv-uefi-unlocker за последние 24 часа (2026-12-31)

Окно: `2026-12-30T07:30:00Z` — `2026-12-31T07:30:00Z` (на момент проверки
10:34 MSK = 07:34 UTC). Источник: `GET
https://api.github.com/repos/physicsdolphin/nv-uefi-unlocker/commits?since=2026-12-30T07:30:00Z&per_page=100`.
Получено **36 коммитов**, HEAD на момент проверки
`7295ed664f54bdcc5ac10f3e3d91494c140ef173`
(`docs(evidence): archive #469 TU104 1e89 48SM report`, 2026-12-31T07:23:53Z).

Диффы проверялись локальным shallow-клоном репозитория; никаких изменений
в upstream не вносилось.

## Короткий ответ

**Прямого нового механизма для CMP 70HX (GA104 `10de:248a`) в этих 36
коммитах нет.** Все реальные изменения кода за сутки — это:

1. Turing whole-GPC / `tpc_lock` two-pass FLR (#415, #469, #449);
2. ReBAR/SBR/PCIe multi-root инфраструктура (#411, #445, #446);
3. ACPI-патчи для ноутбучных Optimus-платформ (#464/#477);
4. предупреждения о S3 и plain disable/enable для Ada/GA10x **OVR RECONF**
   разблокировок (#416);
5. архивные полевые отчёты, подтверждающие нашу же стену `0x821058=1` /
   DSOV на GA104/GA102.

Единственный практический пункт, который стоит иметь в виду нашему
Windows-стенду, — **RTD3** из отчёта #422: на нашем `ssdiag` ключ
`EnableRuntimePowerManagement` отсутствует (runtime D3 разрешён), а
upstream- FAQ рекомендует `EnableRuntimePowerManagement=0`, чтобы парк
dGPU в D3cold не стирал волатильный анлок в простое. Это не fuse-unlock и не
меняет текущий анлок; подробности в конце.

## Все коммиты окна и применимость

| Коммит | Дата (UTC) | Суть | Применимость к нашему CMP 70HX |
|---|---|---|---|
| `7295ed6` | 12-31 07:23 | docs(evidence): #469 TU104 `1e89` 48 SM report | Нет: Turing whole-GPC (TU104) |
| `c066585` | 12-31 06:58 | fix(acpi): DerefOf SuperName / raw container parity (#464) | Нет: ACPI-патч-путь Optimus-ноутбуков |
| `b0a8e2d` | 12-31 06:56 | Merge PR #477: ACPI OpRegion arithmetic TermArgs | Нет: то же |
| `203251a` | 12-31 06:48 | docs: #463 второй сэмпл GB203M laptop | Нет: Blackwell laptop |
| `bf35558` | 12-31 04:06 | feat(sbr): post-SBR grace poll, snapshots, bus restore, Link Retrain (#445) | Нет: восстановление после GPU-SBR, не разгон шины/не разлок |
| `1530244` | 12-31 04:05 | docs: #449 GTX 1650 TU106 → 36 SM, Cyberpunk | Нет: Turing |
| `66a15a5` | 12-31 03:52 | docs: #433 follow-up по 4060 Ti 16 GB | Нет: Ada, power scaling 34 vs 36 SM |
| `ce6b289` | 12-31 03:49 | docs: #430 AD103M OVR 76→78 SM | Нет: Ada plain RECONF + OVR race |
| `822f395` | 12-31 03:20 | docs: #422 lockdown root cause и reboot follow-ups | Частично: RTD3 / порядке BootOrder, см. ниже |
| `e03b5af` | 12-31 03:13 | feat(tx): auto two-pass FLR, если `tpc_lock` опустошает живой GPC | Нет: только `TpcBankKind::Turing`; GA104 OPT cut всё равно `ResenseBlocked` |
| `ad78a65` | 12-31 03:13 | fix(loader): pre-SBR port state, DLLLA bit13 (#445) | Нет: диагностика SBR-восстановления |
| `b35a26c` | 12-31 03:13 | fix(reswin): sibling BAR relocation перед target aperture (#446) | Нет: ReBAR-планировщик; у нас нет ReBAR cap и окно 2 ГиБ |
| `02ade03` | 12-31 02:53 | docs: #420 RTX 3070 Ti `2482` (GA104) + cuBLAS A/B | Да как подтверждение: тот же SS-анлок, новых Hardware-возможностей нет |
| `a339cfe` | 12-31 02:44 | docs: #417 follow-up, GPC8 confirmed | Нет: AD102/другой сэмпл |
| `c460bdb` | 12-31 02:40 | feat(ssdiag,diag-unlock): предупреждать про S3/plain re-init после OVR race | Ограниченно: относится к runtime OVR RECONF, не к нашим OPT cut; общая осторожность с S3 |
| `b3782a4` | 12-31 02:39 | docs(faq): Code 43 после plain disable/enable при OVR TPC unlock | То же |
| `a319800` | 12-31 02:32 | docs: tidy rc7 field-validation summary | Нет |
| `ed6754e` | 12-31 02:31 | Merge PR #447: rc7 field-validation logs (#415) | Нет |
| `4457631` | 12-31 02:21 | docs: #404/#421/#169 follow-ups, #470 report | Да как подтверждение: GA104/GA102 `0x821058=1`, OPT-записи дропаются |
| `d3877e8` | 12-31 02:13 | docs: #410/#414 follow-up replies | Нет: Ada OVR |
| `0c12567` | 12-31 01:48 | fix(acpi): OpRegion TermArgs + lenient rescan (#464) | Нет: ACPI-патч |
| `d2d0646` | 12-30 19:06 | Update README.en.md | Нет |
| `82078e8` | 12-30 19:04 | docs(readme): sync UPDATE banners | Нет |
| `53ff47f` | 12-30 19:00 | docs(readme): zh/en compatibility table 16/20/30/40 | Нет: таблица, 70HX-статус не изменился |
| `2c5b4de` | 12-30 18:57 | docs: archive #449 #453-#466 и др. | Нет |
| `b632c29` | 12-30 11:02 | docs: rc7 field-validation logs for #415 | Нет |
| `ac83c4a` | 12-30 10:25 | docs: D#358 2070S/4070TiS/4090 | Нет |
| `5ce394b` | 12-30 09:56 | docs(release): rc7 ReBAR wording — register restore, не flow rerun | Нет |
| `8139937` | 12-30 09:50 | release: v2.3.0-rc7 — Turing whole-GPC two-pass PCIe FLR (#415) | Нет: Turing only |
| `1629a3f` | 12-30 09:41 | docs(images): GPC/TPC matrix diagram | Нет |
| `3c54507` | 12-30 09:37 | docs: #413 #169 #422 field reports | Частично: #169 подтверждает нашу стену |
| `e9d4b5b` | 12-30 09:30 | Merge PR #411: multi-root PCIe Root Ports + sibling disconnect перед SBR | Нет: ReBAR/SBR-инфраструктура |
| `2755b6f` | 12-30 09:10 | docs: #379 #407 #440-#442 | Нет |
| `6036521` | 12-30 07:40 | docs: SYS-7049GP-TRT 4×2080 Ti A/B + preflight | Нет: multi-root ReBAR |
| `5fb97ad` | 12-30 07:40 | fix(rebar,sbr,pci): review P2, cap walker, host tests | Нет: ReBAR/SBR-инфраструктура |
| `28c35a2` | 12-30 07:37 | docs: #383 GA107 25a2 | Нет: Ampere GA107 (RTX 3050 Laptop) |

Все времена в таблице — UTC (в `git log` большинство коммитов автора в +0800; `b632c29` в +0700).

## Разбор значимых изменений

### 1. Turing whole-GPC и `tpc_lock` (#415, #469, #449)

- `8139937` — релиз `v2.3.0-rc7`: «Turing whole-GPC two-pass PCIe FLR
  unlock». Плюс `e03b5af`: при `tpc_lock`, опустошающем целый живой GPC, на
  **Turing** разрешается сценарий «залочить все TPC GPC» и коммит через
  two-pass FLR (в коде явная ветка `layout.bank != TpcBankKind::Turing ||
  lock == 0 => WouldEmptyGpc`).
- `7295ed6` (#469): ASUS RTX 2060 6GB TU104 `1e89`, 30→48 SM, 6/6 GPC.
- `1530244` / `2c5b4de` (#449): GTX 1650 TU106 `1f0a` 14→36 SM,
  Tensor/RT path оживает.
- У upstream на HEAD в `loader/src/cmp_fuse_core.rs` `GA10X_TPC_LAYOUTS`
  по-прежнему содержит **одну** запись (GA102); GA104 не добавлен.
- Вывод для нас: не применимо. Наш GPC/TPC cut — это OPT-биты
  (`OPT=0x0f,0x0f,0x01,0,0,0`, `RECONF=0`), а не plain RECONF. На GA104
  upstream/внешние прогоны (#404, #421, #470, #169, #482) упираются в
  `SECURE_FUSE_RESENSE_DISABLE (0x821058)=1`, и Turing-путь этого не меняет.

### 2. ReBAR / SBR / PCIe (#411, #445, #446)

- `5fb97ad` + `e9d4b5b` (#411): корректная работа с несколькими PCIe Root
  Ports/`PciRootBridgeIo` и отключение sibling-функций перед GPU-SBR;
  дедупликация обхода PCI capabilities и 10 host-тестов.
- `b35a26c` (#446): разрешено перемещение sibling BAR перед целевой
  апертурой, если после 32-ГиБ aperture не хватает места для BAR3.
- `bf35558` + `ad78a65` (#445): после GPU-SBR опрос vendor ID до 10 с вместо
  фиксированных 2 с, снимки состояния порта (LnkCap/LnkCtl/LnkSta/Slot
  registers, DLLLA bit13), восстановление bus range и одноразовый Link
  Retrain при залипшем Link Training/нулевой ширине.
- `6036521`: 4×2080 Ti multi-root ReBAR A/B.

Вывод: для нашей карты не полезно. У CMP 70HX нет extended capability
`0x15` (ReBAR), BAR1 = 64 МиБ, окно upstream root port = 2 ГиБ;
`RBPROBE` в нашем `unlock_fullprobe.efi` дал `VERDICT REJECT
no_bar1_rebar_capability`. SBR-восстановление нужно для случая «шина/порт
спрятали GPU», у нас GPU нормально энумерируется с bus 1/2, а проблема Gen2 —
OTP-sense `OPT_PCIE_BOOT_GEN23_DISABLE=1` на уровне DevInit/LTSSM, что
подтвердила серия xgate15 + post-OS-пробы.

### 3. ACPI-патчи (#464/#477)

- `0c12567` и `c066585`: разбор арифметических `TermArg` в `OpRegion`,
  `DerefOf` как `SuperName`, синхронизация Python- и Rust-парсеров, регрессионные
  тесты.
- Это относится к пути ACPI-патчей (например, AMD Optimus `PG00._OFF` /
  `_PR3`) для ноутбуков; наш загрузчик на десктопе ACPI не патчит и
  полагается на firmware BDS/`bootmgfw`. Вывод: не применимо.

### 4. S3 и plain disable/enable после runtime-разблокировки

- `c460bdb` и `b3782a4`: после успешного `ssdiag --ovr-race` (Ada/GA10x
  plain RECONF) нельзя уходить в S3, делать plain disable/enable,
  `pnputil /restart-device`, обновлять/переустанавливать драйвер — иначе
  драйвер видит `OVR=1` при подписанной проверке SEC2 AHESASC и даёт Code 43.
- Для нашего OPT-cut это не тот механизм (у нас `RECONF=0`, а не OVR), но
  общий вывод «runtime-only состояние не переживает S3/переинициализацию
  драйвера» полезен как напоминание: наш анлок самодостаточно
  восстанавливается boot-записью «CMP 70HX Unlock» при каждой перезагрузке,
  но не после S3-пробуждения.

### 5. Полезный операционный пункт: RTD3 на Windows

- В `docs/evidence/issue422-linux-sb-chainload-4hosts-1230/README.md` и FAQ
  upstream описан механизм, при котором runtime D3 / D3cold в простое
  сбрасывает волатильный анлок. Рекомендация upstream: установить DWORD
  `EnableRuntimePowerManagement = 0` в ключе драйверной записи видеокарты
  (скрипт `tools/disable-rtd3.ps1`; `-Check`, `-Undo`). Ключ действует со
  следующей инициализации драйвера.
- На нашем стенде `ssdiag 0.9.14` в текущей загрузке показывает:
  `GPU 1 RTD3: EnableRuntimePowerManagement = absent (driver default: runtime
  D3 allowed) - a cleared canary pairs with this line; fix = FAQ
  #relock-winrtd3 / tools/disable-rtd3.ps1` и `POWER: card PMCSR = D0`.
  При этом текущая загрузка (с 10:09:54) держит `UNLOCKED` и Quadro `0x300`.
- Вывод: это **опциональная страховка**, а не fuse-unlock. В этом сеансе ключ
  реестра не изменялся (системная настройка меняется только по отдельному
  решению владельца). Upstream-скрипт — `tools/disable-rtd3.ps1` в
  `physicsdolphin/nv-uefi-unlocker`: он находит драйверный ключ каждого
  присутствующего NVIDIA-адаптера и пишет DWORD
  `EnableRuntimePowerManagement = 0` (режимы `-Check` и `-Undo` у него есть).
  Эквивалент для проверки вручную: посмотреть значение
  `EnableRuntimePowerManagement` в
  `HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\000N`
  у адаптера с `DriverDesc = NVIDIA GeForce RTX 3070 Ti` (наша маскированная
  CMP 70HX). Учтите: с ключом карта не будет парковаться в D3, idle-потребление
  может вырасти; после переустановки драйвера ключ может потребоваться заново.

### 6. GA104-контекст из отчётов в окне

- `02ade03` (#420): RTX 3070 Ti `2482` (GA104), тот же SS-анлок:
  FP16 +80 %, BF16 +98 %, TF32 +94 %, FP32 +0,61 % при 1950→1920 МГц.
  Подтверждает, что GA104 получает только compute speed-select (и, как у
  нас, отдельно render/Quadro), но не дополнительные SM/media.
- `4457631` (#404/#421/#169/#470): GA10x OPT-вырезки не восстанавливаются
  software: `0x821058=1` отвергает heavy-secure очистку, прямые записи в
  OPT-shadow дропаются. `#169` comment 8177155243: чистый SW-IFF canary на
  GA102/GA104 заблокирован DSOV; `DEBUGCTRL.bit5` не распаян;
  `XVE 0x88700` — холодный сброс AON без питания, но возвращает то же
  состояние `DSOV=1/0x821058=1`.
- `#482` (issue, не коммит; создан 2026-12-31 04:55 UTC): владелец GA104
  `2487` просит TPC-edit; ответ по коду тот же — GA104 не в
  `GA10X_TPC_LAYOUTS`, а при `0x821058=1` OPT-cut всё равно не
  восстанавливается.

## Итог для проекта

- В `src/unlock_v2.c` ничего переносить не нужно.
- Новых компилируемых целей/флагов для CMP 70HX эти коммиты не создают.
- Подтверждены ранее сделанные выводы по SM/L2/media/Gen2/RT-TTU.
- Единственный новый пункт, который имеет смысл держать в чек-листе
  владельца: **RTD3** (`EnableRuntimePowerManagement=0`) как страховка от
  потери волатильного анлока при D3cold в простое Windows (не применено).
- Полезный внешний факт: upstream-сообщество по-прежнему не имеет успешного
  software-восстановления GA104 OPT-cut; его внешний статус совпадает с нашим
  выводом в [`FULL-UNLOCK-RESEARCH-2026-12-31.md`](FULL-UNLOCK-RESEARCH-2026-12-31.md).
