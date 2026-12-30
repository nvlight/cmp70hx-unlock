# Карта ключевых регистров CMP 70HX

Все адреса — BAR0 MMIO, если не указано `cfg`.

## Compute и WPR2

| Адрес | Назначение | Рабочее значение |
|---|---|---|
| `0x001FA824` | WPR2_LO | зависит от стадии; ожидаемое FRTS `0x01F7E000` |
| `0x001FA828` | WPR2_HI | `0x01F7EE00` при установке окна |
| `0x001FA7CC` | WPR2 privilege mask | защищает WPR2 |
| `0x00823804` | PLM страницы SS | `0xFFFFFFFF` |
| `0x0082381C` | SS0 | `0x88888888` |
| `0x00823820` | SS1 | `0x00000008` |
| `0x00504204` | issue-rate modifier | `0x00000005` после анлока |

## Render

| Адрес | Назначение | Рабочее значение |
|---|---|---|
| `0x00823800` | маска страницы GFX selector | `0xFFFFFFFF` |
| `0x00823B04` | вторая необходимая render-маска | `0xFFFFFFFF` |
| `0x00823830` | GFX_SPEED_SELECT | `0x00000004` |

Release-цикл открывает ровно две render-маски. Старые XVE/XP3G адреса были
исключены из release-списка после аппаратного A/B.

### Read-only topology census

Экспериментальная сборка `GR_TOPOLOGY=1` снимает эти регистры до FWSEC и
перед финальным FLR. Она ничего в них не записывает.

| Адрес | Назначение |
|---|---|
| `0x00820040`, `0x00820084` | разрешение и запрет software override |
| `0x00820350`, `0x008205C4` | OTP disable и defective GPC |
| `0x0082081C`, `0x00820C1C` | управляющая и итоговая GPC-маски |
| `0x00820838 + 4*i` | управляющая TPC-маска GPC `i`, `i=0..5` |
| `0x00820C38 + 4*i` | итоговая TPC-маска GPC `i`, `i=0..5` |
| `0x00820A40 + 4*i` | reconfiguration override GPC `i`, `i=0..5` |
| `0x00120078` | ring enumeration GPC |
| `0x00022430` | `PTOP_SCAL_NUM_GPCS` |
| `0x00022434` | `PTOP_SCAL_NUM_TPC_PER_GPC` |
| `0x00022438` | `PTOP_SCAL_NUM_FBPS` |
| `0x0002243C` | `PTOP_SCAL_NUM_FBPAS` |
| `0x00022454` | `PTOP_SCAL_NUM_LTCS` |
| `0x00022470` | `PTOP_FS_STATUS` |

Формат 2 (`GRTOPOFMT 2`, SM48 Phase 1, 2026-12-13; сборка подготовлена,
аппаратный прогон ещё не выполнен) дополнительно читает только для чтения:

| Адрес | Назначение (сырые значения; GA104-семантика — предмет корреляции) |
|---|---|
| `0x00820000`, `0x00820050`, `0x00820060`, `0x00820070` | fuse-контроллер, IFF_RECORD, DEBUGCTRL, CRC_STATUS |
| `0x00820078`, `0x0082007C` | статусы enable/disable fuse-programming |
| `0x008200F4`, `0x008200F8`, `0x008200FC` | PLM WDATA/CTRL/OPT fuse-контроллера |
| `0x008203F0` | `OPT_FEATURE_FUSES_OVERRIDE_DISABLE` (мастер feature-override) |
| `0x00820314`, `0x00821108` | кандидаты SBFE из GA102/GA100 (GA104-адрес неизвестен) |
| `0x00820760 + 4*i` | сырой `OPT_TPC_DISABLE` GPC `i` (только присутствующие TPC) |
| `0x00820788 + 4*i` | fused RECONFIG GPC `i` (кандидат по GA100) |
| `0x00820DBC + 4*i` | PES status GPC `i` (кандидат по GA100) |
| `0x008203A0..`, `0x008205C0..` | сырые банки fuse-слов (8 слов каждый) |
| `0x00820378`, `0x00820370`, `0x00820414` | OPT-disable NVDEC/NVJPG/NVENC (GA100-адреса) |
| `0x00820C24`, `0x00820D68`, `0x00820C0C`, `0x00820C04` | status NVDEC/NVENC/NVJPG/display |
| `0x00820364/0x008205CC/0x00820D38` | FBP disable/defective/status |
| `0x00820368/0x008205D0/0x00820C18` | FBPA disable/defective/status |
| `0x0082036C/0x008205D4/0x00820C14` | FBIO disable/defective/status |

Per-TPC defective и `_CP` слова печатаются по GA100-таблицам как
*кандидаты* (`tpcdef_cand`, `cp_tpc`): совпадение бит со STATUS в том же
снимке — единственный критерий, считать их GA104-адресами до корреляции
нельзя. Валидность остальных адресов consumer-GA10x независимо подтверждена
публичным `ssdiag 0.8.x` (`physicsdolphin/nv-uefi-unlocker`, issue #169,
discussion #332), но контракт записи это не доказывает.

Названия перенесены из открытых заголовков NVIDIA GA10x. Первый аппаратный
лог подтвердил стабильное чтение, но не превратил эти регистры в кандидаты
для записи. В протестированном EFI `3ACF4B31...` адреса были верны, однако
подписи `0x2243C`, `0x22454` и `0x22470` в строке лога были ошибочны; выше и в
исходнике приведены исправленные имена. Сохранённый исторический лог не
переписывается.

### Публичная проверка семантики (Stage 1)

Stage 1 read-only проверил публичное дерево `open-gpu-kernel-modules` HEAD
`f6913565e860631c94879f463d0f3e0a7e7da9e2` (620.85.02). Публично
подтверждены только:

- `NV_FUSE_STATUS_OPT_GPC = 0x00820c1c` — read-only статус (GB10B);
- `NV_FUSE_OPT_NVDEC_DISABLE = 0x00820378` — fuse-поле disable NVDEC
  (GA100/TU102; на этой карте E0 его не читал).

Для `0x00820040`, `0x00820078`, `0x00820084`, `0x00820350` и `0x0082081c`
точных публичных имён/контракта записи нет; `dev_fuse.h` для GA104/GA10x
отсутствует. Поэтому подписи `EN_SW_OVERRIDE`, `EN_PROGRAM`, `DIS_SW_OVR`,
`OPT_GPC_DIS` и `CTRL_OPT_GPC` в таблице выше — проектные, а не публично
подтверждённые. Их нельзя использовать как доказательство права записи.
Подробности и точные ссылки: [`STAGE1-FUSE-SEMANTICS.md`](STAGE1-FUSE-SEMANTICS.md).

## PCIe

| Регистр | Значение/роль |
|---|---|
| BAR0 `0x880A8` | зеркало LC2/TLS, отдельный protected domain |
| BAR0 `0x8841C` | PRIV_MISC_1 policy |
| BAR0 `0x8C040` | LINK_CONFIG_0 / MAX_RATE |
| BAR0 `0x8E110..0x8E12C` | XP3G override/value policy |
| cfg `cap+0x10` | LNKCTL, bit Retrain Link |
| cfg `cap+0x2C` | LNKCAP2, read-only |
| cfg `cap+0x30` | LNKCTL2, Target Link Speed |
| cfg `cap+0x32` | LNKSTA2, read-only |

Capability Pointer читается по cfg offset `0x34`. TLS=2 был подтверждён на GPU
и bridge, но LNKSTA остался Gen1 x4 на момент серии E-A…E-P (сейчас карта
перепаяна в x16 и работает на Gen1 x16; см. [`KNOWN-ISSUES.md`](../KNOWN-ISSUES.md) §5
и [`STATUS.md`](STATUS.md)).

## Эмпирические правила

- нужные selector/mask значения переживают FLR рабочего цикла;
- POST/VBIOS reinit уничтожает анлок;
- закрытые PLM-страницы молча отбрасывают host write;
- точный readback нужен, но сам по себе не доказывает производительность.

Полная прежняя таблица: [`history/REGISTERS.md`](history/REGISTERS.md).
