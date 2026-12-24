# Установка загрузчика и снятие журнала

Один и тот же `unlock_v3r.efi` ставится двумя способами. Основной путь —
boot-запись на ESP системного диска: анлок выполняется сам при каждом
включении, флешка не нужна. USB — fallback, путь релизного образа и носитель
экспериментальных проб.

## Основной путь: установка на ESP (без флешки)

`out\install-esp.ps1` ставит загрузчик на ESP системного диска:
`\EFI\70HX\70HXUNLK.EFI`, предвыделенный `\EFI\70HX\70HXLOG.DAT`
(по умолчанию 4 МиБ), fallback `\EFI\Boot\bootx64.efi`
(оригинал — в `bootx64.efi.70hx.bak`) и firmware-запись «CMP 70HX Unlock»
в BCD. Это обычная boot-запись на ESP, а не перепрошивка BIOS.
`bootmgfw.efi` не трогается (хэш до/после, изменение — аборт); до записей
делаются `bcdedit /export` и манифест в `out\`.

```powershell
powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -DryRun
# первый прогон на новой плате — только одна загрузка:
powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -BootNextOnly -AllowNewBuild
out\pull-log.ps1 -EspFile -Tag <метка>
out\verify-log.ps1 out\esp-log-<метка>.txt
# после PASS-результата тот же запуск без -BootNextOnly ставит запись
# первой в BootOrder: анлок на каждой загрузке без выбора в меню:
powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -AllowNewBuild
# откат:
powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -Remove
```

`-AllowNewBuild` при установке текущей сборки — осознанное следствие
неизменённого REF: в скриптах эталоном остаётся USB-сборка `3C076AF7…`
(680960 байт, выпущена до ESP-sink), а сборка из HEAD `38E954E1…`
(705536 байт) другая. Она становится доказанной для ESP-пути по PASS-логу,
снятому с ESP, но скриптовый REF не меняется до отдельного решения.

После перезагрузки в промоушен-режиме запись запускается сама; выбирать
ничего не нужно. Если запись по какой-то причине не первая в BootOrder
(Windows Update может её сдвинуть), её можно выбрать вручную в boot-меню
прошивки — на целевой плате это F8, как раньше выбирали флешку. После
первого BootNext-прогона проверяйте `bcdedit /enum firmware`: AMI-прошивка
наблюдалась поднимающей запись первой в BootOrder сама
(2026-12-16, см. [`GOTCHAS.md`](GOTCHAS.md)).

Лог снимается с ESP так:

```powershell
out\pull-log.ps1 -EspFile -Tag <метка>
out\verify-log.ps1 out\esp-log-<метка>.txt
```

`reset-stick-log.ps1` для ESP-цикла не нужен и не применим: предвыделенный
файл в начале записи обнуляет само EFI-приложение. Но если EFI в этом
включении не запускалось, в файле останется прошлый лог — свежесть прогона
доказывает только финальный `END` при фактически выполненной записи.

Требования те же (Secure Boot/CSM/Fast Boot выкл., Above 4G вкл.) плюс
свободное место на ESP под EFI, fallback-копию и журнал; почти полный ESP
установщик отклоняет до записи. Если машина не загружается после установки —
восстановление Windows Recovery описано в заголовке `install-esp.ps1`.

Хронология доводки ESP-пути: первый BootNext-прогон 2026-12-16 дал пустой
ESP-лог, затем наблюдался двойной прогон; дефекты sink'а (медиаблок 4096,
BPB) и двойного входа (ранний REENTRY-passthrough, прямой chainload)
закрыты тем же вечером.
Запуск без флешки дал одиночный ESP-лог `esp-log-bootnext-r4.txt`
(4774 мс, `verify-log.ps1` код 0) — см. `KNOWN-ISSUES.md` §52 и
[`../out/BUILDS.md`](../out/BUILDS.md).

## Fallback: development-бинарник на USB

Подключите только нужный USB-носитель и из корня проекта запустите:

```powershell
powershell -ExecutionPolicy Bypass -File out\flash-build.ps1
```

Для отдельного read-only опыта топологии сначала соберите
`GR_TOPOLOGY=1`, затем используйте явный режим:

```powershell
powershell -ExecutionPolicy Bypass -File out\flash-build.ps1 -TopologyProbe
```

Этот режим требует маркеры `GRTOPO` внутри EFI, но не меняет release-эталон
и не требует `-AllowNewBuild`. Обычный запуск без `-TopologyProbe` по-прежнему
записывает только проверенный `unlock_v3r.efi`.

Для read-only ReBAR/XVE probe сначала соберите `REBAR_PROBE=1`, затем
используйте отдельный режим:

```powershell
powershell -ExecutionPolicy Bypass -File out\flash-build.ps1 -RebarProbe
```

Он требует полный набор строк `RBPROBE` внутри EFI, не принимает
`-TopologyProbe` одновременно, не требует `-AllowNewBuild` и не меняет
release-эталон.

Скрипт проверяет MD5, размер, профиль CMP 70HX и обязательные UTF-16-маркеры,
удаляет старый `EFI\BOOT\BOOTX64.EFI`, записывает новый и сверяет содержимое.
При неоднозначном поиске укажите `-Stick X:`. `-AllowNewBuild` допустим только
для заранее запланированного экспериментального MD5.

Текущий USB-эталон (rollback): `3C076AF7CF7C2BDA65FDA01F7678982C`, 680960 байт.
ESP-сборка из HEAD — `38E954E1…`, 705536 байт; это разные бинарники для разных
путей деплоя, не смешивайте их MD5.

## Fallback: релизный образ

```powershell
powershell -ExecutionPolicy Bypass -File out\make-image.ps1 -Version 1.0.1
powershell -ExecutionPolicy Bypass -File out\verify-image.ps1
```

Готовый `.img` записывает человек через Rufus DD/Etcher. Скрипты проекта не
перезаписывают целый реальный диск автоматически.

## USB-цикл: перед загрузкой и после

Обязательно очистите старую область raw-журнала (только для USB-пути):

```powershell
out\reset-stick-log.ps1
```

Образ заканчивается раньше LBA 4 000 000, поэтому повторная запись `.img` не
удаляет журнал прошлого запуска. Без очистки можно получить ложный PASS.

Затем человек перезагружает машину, выбирает USB в boot-меню прошивки
(на целевой плате — F8) и не прерывает прогон. Агент не выполняет
reboot/F8/F12, не меняет BCD/BootOrder установщиком ESP и не обесточивает
стенд: установку на ESP, перезагрузку и выбор в меню выполняет человек.

После загрузки:

```powershell
out\pull-log.ps1 -Tag <короткая-метка>
out\verify-log.ps1 out\usb-log-<метка>.txt
out\verify-image.ps1 -CompareOnly
```

Не используйте `-NoSave` для доказательного прогона. Сохраните лог даже при
FAIL: отрицательный результат нужен для истории.

Проверяйте в таком порядке (одинаково для ESP- и USB-лога):

1. последний маркер `END   ---- end of log ----` присутствует;
2. профиль — CMP 70HX GA104, `10de:248a`, 8 ГБ;
3. две render-маски открыты последовательно;
4. `GFX_SPEED_SELECT=0x4` подтверждён readback;
5. SS0=`0x88888888`, SS1=`0x00000008`, PLM=`0xFFFFFFFF`;
6. `verify-log.ps1` вернул код 0;
7. для USB-цикла — загруженный носитель совпал с образом/EFI через
   `-CompareOnly`; для ESP-цикла этот пункт неприменим.

Полный формат: [`LOGGING.md`](LOGGING.md). Историческая расширенная процедура:
[`history/FLASH-AND-LOG.md`](history/FLASH-AND-LOG.md).
