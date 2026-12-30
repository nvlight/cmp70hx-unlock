# Установка EFI на ESP и снятие журнала

Единственный путь запуска — firmware-запись «CMP 70HX Unlock» на ESP
системного диска. Загрузчик можно выбрать из Boot Menu BIOS (F8 на целевой
плате, F12 на AMI) либо поставить первым в BootOrder, чтобы анлок выполнялся
автоматически на каждом включении.

## Установка на ESP

`out\install-esp.ps1` ставит загрузчик на ESP системного диска:

- `\EFI\70HX\70HXUNLK.EFI` — загрузчик;
- `\EFI\70HX\70HXLOG.DAT` — предвыделенный файл журнала
  (по умолчанию 4 МиБ, допустимо 1–16 МиБ);
- `\EFI\Boot\bootx64.efi` — firmware fallback (оригинал — в
  `bootx64.efi.70hx.bak`);
- firmware-запись «CMP 70HX Unlock» в BCD.

Это обычная boot-запись на ESP, а не перепрошивка BIOS. `bootmgfw.efi` не
трогается (хэш до/после, изменение — аборт); до записей делаются
`bcdedit /export` и манифест в `out\`. Скрипт запускается из локальной
Windows-копии репозитория (не по UNC-пути), с правами администратора.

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
неизменённого REF: в скрипте эталоном остаётся сборка `3C076AF7…`
(680960 байт, выпущена до ESP-sink), а сборка из HEAD `38E954E1…`
(705536 байт) другая. Она становится доказанной для ESP-пути по PASS-логу,
снятому с ESP, но скриптовый REF не меняется до отдельного решения владельца.

Требования: Secure Boot/CSM/Fast Boot выкл., Above 4G вкл., свободное место
на ESP под EFI, fallback-копию и журнал; почти полный ESP установщик
отклоняет до записи. Если машина не загружается после установки —
восстановление Windows Recovery описано в заголовке `install-esp.ps1`.

## Загрузка и снятие журнала

Пользователь сам перезагружает машину. В промоушен-режиме запись
запускается сама; если она не первая в BootOrder, её выбирают вручную в
Boot Menu прошивки — на целевой плате F8, на AMI обычно F12. Агент не
перезагружает/обесточивает машину и не нажимает F8/F12.

**Снятие и проверку журнала выполняет только агент:**

```powershell
out\pull-log.ps1 -EspFile -Tag <метка>
out\verify-log.ps1 out\esp-log-<метка>.txt
```

Для просмотра тела журнала без сохранения транскрипта: `out\read-log.ps1 -EspFile`.
Предварительной очистки не требуется: предвыделенный `70HXLOG.DAT` обнуляет
в начале записи само EFI-приложение. Но если EFI в этом включении не
запускалось, в файле останется прошлый лог — свежесть прогона доказывает
только финальный `END` при фактически выполненной записи. Не используйте
`-NoSave` для доказательного прогона; сохраняйте лог даже при FAIL.

Проверяйте в таком порядке:

1. последний маркер `END   ---- end of log ----` присутствует;
2. профиль — CMP 70HX GA104, `10de:248a`, 8 ГБ;
3. две render-маски открыты последовательно;
4. `GFX_SPEED_SELECT=0x4` подтверждён readback;
5. SS0=`0x88888888`, SS1=`0x00000008`, PLM=`0xFFFFFFFF`;
6. `verify-log.ps1` вернул код 0.

Полный формат: [`LOGGING.md`](LOGGING.md).

## Примечания по отладке ESP-пути

После первого BootNext-прогона проверяйте `bcdedit /enum firmware`: AMI-прошивка
наблюдалась поднимающей запись Unlock на первую позицию BootOrder сама
(2026-12-16, см. [`GOTCHAS.md`](GOTCHAS.md)).

Хронология доводки ESP-пути: первый BootNext-прогон 2026-12-16 дал пустой
ESP-лог, затем наблюдался двойной прогон; дефекты sink'а (медиаблок 4096,
BPB) и двойного входа (ранний REENTRY-passthrough, прямой chainload)
закрыты тем же вечером. Запуск без дополнительного носителя дал одиночный
ESP-лог `esp-log-bootnext-r4.txt` (4774 мс, `verify-log.ps1` код 0) —
см. `KNOWN-ISSUES.md` §52 и [`../out/BUILDS.md`](../out/BUILDS.md).

Историческая расширенная процедура: [`history/FLASH-AND-LOG.md`](history/FLASH-AND-LOG.md).
