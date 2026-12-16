# Запись загрузчика и снятие журнала

## Development-бинарник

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

Текущий release-эталон: `3C076AF7CF7C2BDA65FDA01F7678982C`, 680960 байт.

## Релизный образ

```powershell
powershell -ExecutionPolicy Bypass -File out\make-image.ps1 -Version 1.0.1
powershell -ExecutionPolicy Bypass -File out\verify-image.ps1
```

Готовый `.img` записывает человек через Rufus DD/Etcher. Скрипты проекта не
перезаписывают целый реальный диск автоматически.

## Перед загрузкой

Обязательно очистите старую область raw-журнала:

```powershell
out\reset-stick-log.ps1
```

Образ заканчивается раньше LBA 4 000 000, поэтому повторная запись `.img` не
удаляет журнал прошлого запуска. Без очистки можно получить ложный PASS.

Затем человек перезагружает машину, выбирает USB в UEFI boot-меню и не
прерывает прогон. Агент не выполняет reboot/F12 и не обесточивает стенд.

## После загрузки

```powershell
out\pull-log.ps1 -Tag <короткая-метка>
out\verify-log.ps1 out\usb-log-<метка>.txt
out\verify-image.ps1 -CompareOnly
```

Не используйте `-NoSave` для доказательного прогона. Сохраните лог даже при
FAIL: отрицательный результат нужен для истории.

Проверяйте в таком порядке:

1. последний маркер `END   ---- end of log ----` присутствует;
2. профиль — CMP 70HX GA104, `10de:248a`, 8 ГБ;
3. две render-маски открыты последовательно;
4. `GFX_SPEED_SELECT=0x4` подтверждён readback;
5. SS0=`0x88888888`, SS1=`0x00000008`, PLM=`0xFFFFFFFF`;
6. `verify-log.ps1` вернул код 0;
7. загруженный USB совпал с образом/EFI через `-CompareOnly`.

## Установка на ESP (без флешки)

`out\install-esp.ps1` ставит тот же `unlock_v3r.efi` на ESP системного
диска: `\EFI\70HX\70HXUNLK.EFI`, предвыделенный `\EFI\70HX\70HXLOG.DAT`,
fallback `\EFI\Boot\bootx64.efi` (оригинал — в `bootx64.efi.70hx.bak`),
запись «CMP 70HX Unlock» в BCD. `bootmgfw.efi` не трогается; до записей
делается `bcdedit /export` и манифест в `out\`.

```powershell
powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -DryRun
# первый прогон на новой плате — только одна загрузка:
powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -BootNextOnly -AllowNewBuild
# после PASS-результата:
powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -AllowNewBuild
# откат:
powershell -ExecutionPolicy Bypass -File out\install-esp.ps1 -Remove
```

Лог снимается с ESP тем же путём, что с флешки, только с ключом `-EspFile`:

```powershell
out\pull-log.ps1 -EspFile -Tag <метка>
out\verify-log.ps1 out\esp-log-<метка>.txt
```

Требования те же (Secure Boot/CSM/Fast Boot выкл., Above 4G вкл.) плюс
свободное место на ESP. Если машина не загружается после установки —
восстановление Windows Recovery описано в заголовке `install-esp.ps1`.

Первый BootNext-прогон (2026-12-16, загрузка 19:22:33): анлок сработал,
но ESP-лог пуст — `pull-log -EspFile` код 2, PASS нет (см.
`KNOWN-ISSUES.md` §52 и запись в `out/BUILDS.md`). Прошивка после
успешного BootNext сама подняла `CMP 70HX Unlock` первой в BootOrder:
проверяйте `bcdedit /enum firmware` после первого включения.
Дефекты sink'а и двойного прогона закрыты тем же вечером: запуск без
флешки дал ESP-лог `esp-log-bootnext-r4.txt` (4774 мс, `verify-log`
код 0).

Полный формат: [`LOGGING.md`](LOGGING.md). Историческая расширенная процедура:
[`history/FLASH-AND-LOG.md`](history/FLASH-AND-LOG.md).
