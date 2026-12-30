# Stage 1: семантика fuse-регистров (только чтение)

Дата: 2026-12-13.

Область: публичное дерево NVIDIA `open-gpu-kernel-modules`, локальные
E0/E1-журналы, локальные ROM-дампы. В рамках Stage 1 не выполнялось ни одной
записи в MMIO, OTP/fuse, не выполнялась установка загрузчика на ESP и не
выполнялась перезагрузка.

## Итог

Публичный исходный код **не подтверждает** проектные имена и семантику
регистров, на которых построен armed-E1:

- `0x00820040` (`EN_SW_OVERRIDE`), `0x00820078` (`EN_PROGRAM`),
  `0x00820350` (`OPT_GPC_DIS`) и `0x0082081c` (`CTRL_OPT_GPC`) в публичном
  дереве по точным адресам не найдены;
- публично подтверждён только read-only статус `NV_FUSE_STATUS_OPT_GPC`
  по адресу `0x00820c1c` (Blackwell GB10B), а также публичное поле
  `NV_FUSE_OPT_NVDEC_DISABLE` по адресу `0x00820378` (GA100/TU102);
- для GA104/GA10x публичного `dev_fuse.h` в дереве нет;
- следовательно, `FUSE_EN_PROGRAM=1` и необратимость записи в `0x00820350`
  остаются проектным выводом, а не публично доказанным фактом.

Поэтому Stage 1 **не даёт основания** вооружать E1 на единственной карте.
Armed-E1 остаётся заблокированным до появления запасной карты или явного
принятия риска владельцем. Dry-run E1 уже подтверждён отдельно и не
затрагивается этим документом.

## Источник

Клон:

```text
NVIDIA/open-gpu-kernel-modules
HEAD f6913565e860631c94879f463d0f3e0a7e7da9e2
620.85.02, 2026-12-01
```

Клон временный, вне репозитория проекта. Все ссылки ниже — пути относительно
корня этого клона.

## Что подтверждено публично

### 1. `NV_FUSE_STATUS_OPT_GPC` — read-only статус

`src/common/inc/swref/published/blackwell/gb10b/dev_fuse.h:27`:

```c
#define NV_FUSE_STATUS_OPT_GPC  0x00820c1c /* R--4R */
```

`src/nvidia/src/kernel/gpu/arch/blackwell/kern_gpu_arch_gb10b.c:45-48`:

```c
NvU32 gpuarchGetGpcFuseStatusOffset_GB10B(GpuArch *pGpuArch)
{
    return NV_FUSE_STATUS_OPT_GPC;
}
```

Факт: это read-only регистр статуса GPC-fuse, а не управляющий регистр.
Он читается в диагностических дампах, в том числе в
`g_kernel_gsp_hang_debug_dump_gb202.c` и `..._gr100.c`.

Вывод: `STATUS_OPT_GPC=0x43` в E0 — это зеркало состояния, а не рычаг.
Запись в `0x00820c1c` не является управляющим воздействием. Это не
подтверждает и не опровергает семантику `0x00820350`: E1 пишет не в статус,
а в другой адрес.

### 2. `NV_FUSE_OPT_NVDEC_DISABLE` — публичное поле disable NVDEC

`src/common/inc/swref/published/ampere/ga100/dev_fuse.h:35-37`:

```c
#define NV_FUSE_OPT_NVDEC_DISABLE       0x00820378 /* RW-4R */
#define NV_FUSE_OPT_NVDEC_DISABLE_DATA        4:0 /* RWIVF */
#define NV_FUSE_OPT_NVDEC_DISABLE_DATA_INIT  0x00000000 /* RWI-V */
```

Аналогичное поле есть для Turing TU102 по адресу `0x00021378`
(`src/common/inc/swref/published/turing/tu102/dev_fuse.h:31-33`).

Факт: в публичном дереве существует fuse-поле, предназначенное для disable
NVDEC, с шириной 5 бит на GA100. E0 не читал `0x00820378`, поэтому для
CMP 70HX нельзя утверждать, что именно этот бит включён. Stage 1 media-тесты
(см. `STAGE1-30SM-AUDIT.md`) показывают, что NVENC/NVDEC на карте недоступны,
но это факт возможности, а не доказательство конкретной fuse-причины.

### 3. RM-команды topology — только GET/OUT

`src/common/sdk/nvidia/inc/ctrl/ctrl2080/ctrl2080gr.h`:

- `NV2080_CTRL_CMD_GR_GET_PHYS_GPC_MASK`, строки 1753-1771:
  `physSyspipeId [IN]`, `gpcMask [OUT]`;
- `NV2080_CTRL_CMD_GR_GET_GFX_GPC_AND_TPC_INFO`, строки 1943-1965:
  `physGfxGpcMask [OUT]`, `numGfxTpc [OUT]`;
- `NV2080_CTRL_CMD_GR_GET_TPC_RECONFIG_MASK`, строки 1967-1991:
  `tpcReconfigMask [OUT]`.

Факт: это query-команды, а не SET-команды. Наш native-Linux снимок
`out/rm-topology-cmp70hx.json` использует именно их:

- `gpcMask = 0x3C`;
- `physGfxGpcMask = 0x3C`, `numGfxTpc = 15`;
- TPC-маски по GPC: `0x0, 0x0, 0xE, 0xF, 0xF, 0xF`;
- `GET_TPC_RECONFIG_MASK` для всех GPC вернул `NV_ERR_NOT_SUPPORTED` (86);
- `GET_PHYS_GPC_MASK` вернул `NV_ERR_INSUFFICIENT_PERMISSIONS` (27).

Вывод: RM подтверждает эффективную топологию 15 TPC / 30 SM, но не даёт
пути записи для её изменения. Это согласуется с тем, что 30 SM — fuse-пол,
а не забытая runtime-маска.

### 4. Упоминание `GPC_DISABLE` в VAB dump

`src/common/sdk/nvidia/inc/ctrl/ctrlc763.h:210-211`:

```text
gpcDisable [OUT]
     The GPC disable data from the VAB dump. See GPC_DISABLE in the Ampere-801 FD.
```

Факт: публичный интерфейс дампа описывает `gpcDisable` как **OUT**-данные из
VAB dump и ссылается на `GPC_DISABLE` в Ampere-801 FD. Это подтверждает
существование источника GPC-disable данных, но не даёт публичной карты
fuse-битов, адреса программирования или признака обратимости.

## Что не найдено публично

Точный поиск по адресам:

```text
git grep -n -I -E '00820350|0082081c|00820040|00820084|00820078|00820378|00820c1c'
```

дал только:

- `0x00820378` — `NV_FUSE_OPT_NVDEC_DISABLE` (GA100);
- `0x00820c1c` — `NV_FUSE_STATUS_OPT_GPC` (GB10B) и чтения в hang-debug dump;
- `0x00820084` — только как «сырой» адрес в hang-debug dump GB202/GR100,
  без символического имени;
- `0x00820350`, `0x0082081c`, `0x00820040`, `0x00820078` — не найдены.

Также не найдены символы:

```text
NV_FUSE_CTRL_OPT_GPC
NV_FUSE_OPT_GPC_DIS
NV_FUSE_OPT_TPC
NV_FUSE_EN_PROGRAM
NV_FUSE_EN_SW_OVERRIDE
NV_FUSE_DIS_SW_OVR
```

В публичном дереве есть `dev_fuse.h` только для:

```text
ampere/ga100
blackwell/gb10b
hopper/gh100
maxwell/gm107
t23x/t234
turing/tu102
```

`dev_fuse.h` для GA104/GA10x отсутствует. Это не значит, что регистров нет
в кремнии; это значит, что публичный источник не подтверждает их имена и
контракт записи.

## Локальные ROM-дампы

`out/stage1/rom-scan.json` (скрипт `src/tools/stage1/rom_scan.py`) показывает:

- `GA104-etalon.rom` и `GA104-etalon-2.rom` содержат строки
  `CMP 70HX VGA BIOS` и `Version 94.04.5D.00.07`, что совпадает с
  `nvidia-smi` VBIOS `94.04.5d.00.07`;
- но CRC32 первых 4 KiB у обоих — `0xB07F143B`, а E0 зафиксировал
  `VROM CRC32 first 4KB = 0x31F7E28C`;
- ни один локальный `*.rom` не даёт `0x31F7E28C`;
- `248379.rom` не является CMP 70HX: его first-4KiB CRC
  `0x57CB2198` совпадает с `NVIDIA.RTX3090...rom`, а строки CMP 70HX нет.

Вывод: локальный `GA104-etalon` — полезный референс той же версии VBIOS, но
**не** байт-идентичный дамп VROM этой карты. Его нельзя использовать как
доказательство текущих fuse-значений или как источник для записи.

## Риск-вывод для E1

E1 — одна запись `0x00820350: 0x3 -> 0x0` с немедленным readback и финальным
FLR. Dry-run уже прошёл на железе и не менял fuse-состояние. Armed-ветка
дополнительно требует `GR_TOPOLOGY_WRITE_ARMED=1`, `CMP70HX_SPARE=1` и
`CMP70HX_SPARE_CONFIRMED=1`.

Публичные данные Stage 1:

- не подтверждают, что `0x00820078` — именно `EN_PROGRAM`;
- не подтверждают, что `0x00820350` — именно программируемый `OPT_GPC_DIS`;
- не подтверждают обратимость или наличие software-rollback;
- подтверждают лишь read-only статус `0x00820c1c` и наличие публичного
  NVDEC-disable поля `0x00820378` на других чипах.

Поэтому armed-E1 на единственной карте остаётся неоправданным. Если появится
запасная карта, минимальный эксперимент остаётся прежним: только
`0x00820350 0x3 -> 0x0`, без `0x00820084`, без широкого OTP-программирования,
с readback и FLR. Перед этим полезно добавить в read-only census чтение
`0x00820378` (NVDEC disable), чтобы отделить media-гипотезу от GPC/TPC.

## Ссылки на доказательства

- `out/usb-log-e0.txt` — исторический лог E0 census,
  `VROM CRC32 first 4KB = 0x31F7E28C`;
- `out/usb-log-e1-dry.txt` — исторический лог E1 dry-run, без MMIO store;
- `out/rm-topology-cmp70hx.json` — native RM topology;
- `out/stage1/rom-scan.json` — локальные ROM и CRC;
- `out/stage1/EVIDENCE-SHA256.txt` — хэши ключевых файлов Stage 1.

Публичный клон и его HEAD не входят в git проекта; это внешний источник,
указанный для воспроизводимости.
