# Сборка, установка на ESP и приёмка

Этот документ описывает единственный поддерживаемый путь CMP 70HX:
`unlock_v3r.efi` собирается из исходников и устанавливается на ESP системного
диска как firmware-запись «CMP 70HX Unlock». Загрузчик запускается сам, если
запись первая в BootOrder, либо выбирается из Boot Menu BIOS (F8 на целевой
плате, F12 на AMI). USB-носители и загрузочные образы не используются.
История экспериментов вынесена в [`docs/history/`](docs/history/README.md).

## 1. Среда

Поддерживаемая сборка выполняется на x86_64 Linux/WSL:

```bash
sudo apt install build-essential gcc-12 gnu-efi python3
```

Для воспроизводимого PE нужен **GCC 12**. GCC 15 создаёт файл другого размера.
`src/build.sh` может храниться с CRLF: `bash -n` это допускает, а реальный
запуск падает. Делайте временную LF-копию рядом с исходником, чтобы вычисление
`dirname "$0"` продолжало указывать на `src/`:

```bash
mkdir -p /tmp/cmp70hx-gcc12
printf '#!/bin/sh\nexec /usr/bin/gcc-12 "$@"\n' > /tmp/cmp70hx-gcc12/gcc
chmod +x /tmp/cmp70hx-gcc12/gcc
cd src
tr -d '\r' < build.sh > _build-lf.sh
chmod +x _build-lf.sh
PATH=/tmp/cmp70hx-gcc12:$PATH BLOBS=/path/to/blobs bash _build-lf.sh
rm -f _build-lf.sh
```

Проверенные комбинации включают gnu-efi 3.0.15/4.0.0 и современные binutils.
Явный input format и список PE-секций в `build.sh` менять нельзя.

## 2. Локальные блобы

Firmware, VBIOS и exploit payload не входят в репозиторий. Каталог `blobs/`,
`*.bin` и `*.rom` игнорируются намеренно. Для release-сборки нужны:

```text
v67_payload.bin
booter_ucode_dbg_patched.bin
booter_ucode_prod_patched.bin
gsp_rm_boot_dbg.bin
fwsec_ga104.bin
fwsec_ga104_sig.bin
fwsec_ga104_prod_sig0.bin
fwsec_ga104_prod_sig1.bin
fwsec_ga104_prod_sig2.bin
sec2_ucode_vbios_49_patched.bin
sec2_ucode_vbios_89_patched.bin
```

FWSEC и подписи должны происходить от GA104. Не подставляйте GA102/CMP 90HX.
Извлечение FWSEC из локального VBIOS выполняют скрипты `src/tools/`.

## 3. Release-сборка

```bash
cd src
BLOBS=/path/to/blobs bash build.sh
```

Обычная сборка создаёт ровно один файл: `src/unlock_v3r.efi`. Он одновременно
рабочий загрузчик и rollback-бинарник. Compute-only варианта нет.

Обязательные флаги release-цели задаются в `build.sh`:

```text
RELEASE_BUILD MULTI_CARD PCIE_GEN2_REJOIN FULL_NOGEN2
GEN2_LINK_TRY RENDER_MASKS CHIP_SIZE_SCAN=1
```

`RENDER_MATRIX=1` строит экспериментальные варианты и не используется для
релиза. В частности, отсутствие `RENDER_MASKS` оставляет рабочий compute, но
ломает графику — поэтому такой дефект легко пропустить.

Read-only ReBAR/XVE census собирается только явно:

```bash
REBAR_PROBE=1 BLOBS=/path/to/blobs bash build.sh
```

Скрипт сначала воспроизводит обычный `unlock_v3r.efi`, затем создаёт отдельный
`unlock_rebar_probe.efi`. Обычная release-цель не получает код или строки
`RBPROBE`. `REBAR_EXPERIMENT=1` намеренно заблокирован до полного аппаратного
RBPROBE-журнала и отдельного review write/rollback-пути.

Экспериментальный Quadro feature-tier override (`FX_QUADRO_OVR=1`, PR #372)
по умолчанию выключен (`0`) и не меняет release-бинарник; при включении
добавляет маркер `QDRV` в журнал (`docs/LOGGING.md`).

Комбинированная исследовательская цель (не релиз):

```bash
FULL_PROBE=1 BLOBS=/path/to/blobs bash build.sh
```

Она собирает `unlock_fullprobe.efi` с `MEDIA_PROBE=1` + `FX_QUADRO_OVR=1` +
`REBAR_PROBE=1` + read-only GR census; release-бинарник при этом не меняется.
Назначение и результаты измерения — в
[`docs/FULL-UNLOCK-RESEARCH-2026-12-31.md`](docs/FULL-UNLOCK-RESEARCH-2026-12-31.md).

### PE-секции

Финальный `objcopy` обязан явно сохранять:

```text
.text .sdata .data .rodata .dynamic .dynsym .reloc .rela
```

`.rodata` содержит UTF-16 строки диагностики. Шаблон `.rel*` захватывает
`.rela.plt` и создаёт некорректную PE-секцию. Используйте `-I elf64-x86-64` и
`-O pei-x86-64` ровно как в скрипте.

## 4. Идентификация результата

Аппаратно доказанный ESP-бинарник этого дерева:

```text
MD5   38E954E1FE9665FF16A1CC9CCB8889A6
size  705536 bytes
log   esp-log-bootnext-r4.txt (PASS, 4774 мс, verify-log код 0)
```

История других checkout находится в [`out/BUILDS.md`](out/BUILDS.md). Никогда
не сравнивайте бинарник с MD5 другого коммита или compiler toolchain.

Проверьте профиль и ключевые маркеры как UTF-16LE:

```powershell
$p = 'src\unlock_v3r.efi'
$d = [IO.File]::ReadAllBytes($p)
$md5 = (Get-FileHash $p -Algorithm MD5).Hash
"$md5 $($d.Length)"
foreach ($s in 'CMP 70HX (GA104)','FBP    SKIPPED','CMPUNLOG v1 ',
                 'GFX_SPEED_SELECT','G2RMS','G2RCC','ESPLOG','70HXLOG.DAT') {
    $needle = [Text.Encoding]::Unicode.GetBytes($s)
    $found = $false
    for ($i=0; $i -le $d.Length-$needle.Length; $i++) {
        $ok = $true
        for ($j=0; $j -lt $needle.Length; $j++) {
            if ($d[$i+$j] -ne $needle[$j]) { $ok=$false; break }
        }
        if ($ok) { $found=$true; break }
    }
    "{0}: {1}" -f $s, $(if ($found) {'PRESENT'} else {'MISSING'})
}
```

Профиль `CMP 90HX (GA102)` должен отсутствовать. Маркеры `ESPLOG` и
`70HXLOG.DAT` обязательны для установки на ESP — их проверяет `Test-Blob`
в `out\install-esp.ps1`. Эталон в скриптах (`3C076AF7…`, 680960 байт, выпущен
до ESP-sink) этих маркеров не содержит, поэтому текущая сборка из исходников
устанавливается с `-AllowNewBuild` до отдельного решения владельца о смене REF.

## 5. Установка на ESP

Деплой выполняет только `out\install-esp.ps1` из локальной Windows-копии
репозитория (не по UNC-пути), с правами администратора и по явной задаче
владельца. Скрипт ставит:

- `\EFI\70HX\70HXUNLK.EFI` — сам загрузчик;
- `\EFI\70HX\70HXLOG.DAT` — предвыделенный 4 МиБ файл журнала;
- `\EFI\Boot\bootx64.efi` — firmware fallback (оригинал в `bootx64.efi.70hx.bak`);
- firmware-запись «CMP 70HX Unlock» в BCD (`bootmgfw.efi` не трогается).

```powershell
powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -DryRun
# первый запуск на непроверенной плате — только одна загрузка:
powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -BootNextOnly -AllowNewBuild
# после PASS-результата промоушен в первую позицию BootOrder:
powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -AllowNewBuild
# откат:
powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -Remove
```

`-AllowNewBuild` для намеренно нового бинарника допустим только как осознанное
решение в рамках эксперимента; не используйте его автоматически для обхода
проверки. До записей делаются `bcdedit /export` и манифест в `out\`.
Запись raw-лога на GPT-диск запрещена: журнал пишется только в
`70HXLOG.DAT` своим BlockIo/FAT-писателем.

### VBIOS override — отдельный установочный комплект

EFI-релиз частоту GPU не поднимает. Registry VBIOS override (`+350` МГц
по умолчанию, `+300` допустим; `+400` запрещён — FAIL) устанавливается
отдельным комплектом `tools/vbios-override/` из той же локальной
Windows-копии проекта: `install-vbios-override.ps1 -DryRun`, затем без
`-DryRun`, одна перезагрузка владельца, проверка агентом
(`vbios-loader verify`, Max Clocks, ESP-лог). Payload и `vbios-loader.exe`
лежат в рабочем дереве проекта локально и в git не попадают; состав,
SHA-256, откат `-Unload` и запреты — [`docs/VBIOS-OVERRIDE.md`](docs/VBIOS-OVERRIDE.md).

## 6. Журнал после загрузки

Пользователь сам перезагружает машину; запись «CMP 70HX Unlock» запускается
сама (первая в BootOrder) либо выбирается из Boot Menu BIOS (F8 на целевой
плате, F12 на AMI). **Снятие и проверку журнала выполняет только агент**
(пользователь только перезагружает машину):

```powershell
powershell -ExecutionPolicy Bypass -File out\pull-log.ps1 -EspFile -Tag <метка>
powershell -ExecutionPolicy Bypass -File out\verify-log.ps1 out\esp-log-<метка>.txt
```

Предвыделенный `70HXLOG.DAT` обнуляет само EFI-приложение при старте записи,
поэтому предварительная очистка не нужна. Но если EFI в этом включении не
запускалось (запись сдвинута/удалена), в файле останется прошлый лог —
признаком свежего прогона служит только финальный
`END   ---- end of log ----` при фактически выполненной записи.
Не используйте `-NoSave` для доказательного прогона. `pull-log.ps1` сохраняет
транскрипт с повторной сводкой; счётные проверки должны работать только с телом
между баннерами, как делает `verify-log.ps1`.

Порядок приёмки:

1. есть `END   ---- end of log ----`;
2. профиль равен CMP 70HX и геометрия совпадает;
3. render-маски открыты 2 из 2;
4. `GFX_SPEED_SELECT=0x4` подтверждён readback;
5. SS0/SS1/PLM имеют ожидаемые значения;
6. `verify-log.ps1` завершился кодом 0.

Статусы «собрано», «записано и сверено», «загружено на железе» и
«журнал прошёл `verify-log.ps1`» различаются. Без свежего завершённого лога
изменение не проверено на железе. Практические детали:
[`docs/FLASH-AND-LOG.md`](docs/FLASH-AND-LOG.md), формат —
[`docs/LOGGING.md`](docs/LOGGING.md).

## 7. Публикация

Единственный носитель релиза — сам `unlock_v3r.efi` (устанавливаемый на ESP
как «CMP 70HX Unlock»). Критерии публикации тега/GitHub Release:

1. чистая release-сборка GCC 12 с зафиксированным отпечатком;
2. установка на ESP через `out\install-esp.ps1` с сохранением бэкапа BCD;
3. перезагрузка на целевой CMP 70HX (запись «CMP 70HX Unlock» первая в
   BootOrder или выбрана из Boot Menu BIOS);
4. сохранённый завершённый ESP-лог и `verify-log.ps1` с кодом 0;
5. в `out/BUILDS.md` записаны коммит, MD5, размер, имя лога, итог и время.

PASS ESP-цикла по сборке `38E954E1…` доказывает её для ESP-пути, но не
заменяет приёмку новой сборки и не меняет скриптовый REF автоматически.

## 8. Что не входит в автоматизацию

- перезагрузка и выбор записи в Boot Menu BIOS (F8/F12), когда он нужен;
- публикация GitHub Release;
- добавление закрытых firmware/payload blobs;
- признание экспериментального MD5 эталоном без аппаратного PASS.
