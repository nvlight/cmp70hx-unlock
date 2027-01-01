# VBIOS override: установка отдельным комплектом в проекте

Нормативная процедура registry VBIOS override (`factory_gpc_offset_mhz`)
для CMP 70HX. Исследование, исходные этапы и доказательства:
[`PLAN-VBIOS-OVERRIDE-2026-12-31.md`](PLAN-VBIOS-OVERRIDE-2026-12-31.md);
ESP-установка EFI: [`FLASH-AND-LOG.md`](FLASH-AND-LOG.md), [`../BUILDING.md`](../BUILDING.md) §5.

**Релизный EFI частоту не поднимает.** Он выполняется до Windows и не пишет
реестр Windows. Частоту поднимает драйвер NVIDIA 616.92: при инициализации
GPU он читает значение `vbios` (473088 байта) из ключа драйвера. Поэтому
override — отдельный Windows-комплект запуска, независимый от ESP-EFI:
у каждого свой откат, перезагрузка после записи в реестр одна.

## 1. Состав комплекта в проекте

Весь установочный комплект лежит в одном каталоге рабочего дерева проекта —
`tools/vbios-override/`. Запуск — только из локальной Windows-копии проекта
(не по UNC/WSL-пути), как и `out\install-esp.ps1`.

| Файл | Назначение | В git |
|---|---|---|
| `install-vbios-override.ps1` | установщик: проверки, бэкап ключа, `vbios-loader load/unload` | да (текст) |
| `apply-vbios-override.cmd` | двойной запуск `.ps1` с пробросом аргументов | да (текст) |
| `vbios-loader.exe` | Panchovix `nvidia-windows-vbios-vix-loader` v0.5.1, 611328 байт | **нет**: локально, игнорируется как `*.exe` |
| `payload-stock.bin` | стоковый relocated payload, 473088 байта | **нет**: локально, `*.bin` |
| `payload-fgpc300.bin` | `factory_gpc_offset_mhz=300` → 1845 МГц | **нет** |
| `payload-fgpc350.bin` | `factory_gpc_offset_mhz=350` → 1890 МГц (по умолчанию) | **нет** |

Ожидаемые SHA-256 (установщик сверяет payload до любой записи реестра;
`payload-stock.bin` — справочный, для отката используется `unload`):

```text
vbios-loader.exe     716e374974963ab858ad2db32d2468ea85609da81df113aa26269aaef3e27a38
payload-stock.bin    7cfea3ba506a2a2487e9f80f1b9c4e736bd386a08d52e62706b1b3877dbd6be5
payload-fgpc300.bin  a75b78c75fe539516433ad46d449e2f2cb82c3685e4d9db06fdf5b84d1a96450
payload-fgpc350.bin  7fd6af705f335a7f82fa5b57b8198b37b3afac371d4b03e38d562dc6c03c9be9
```

Свежий `git clone` бинарники не получит (так задумано: `*.bin`/`*.exe` в
`.gitignore`, см. `AGENTS.md`). Перенос на другую машину — копирование
каталога `tools/vbios-override/` целиком из рабочего дерева; регенерация
с нуля (дамп VBIOS карты → `nvbios edit/normalize`) описана в
[`PLAN-VBIOS-OVERRIDE-2026-12-31.md`](PLAN-VBIOS-OVERRIDE-2026-12-31.md) §2.
Бэкапы ключа драйвера установщик пишет в `tools/vbios-override/backups/`
(тоже игнорируется git; каталог в репозиторий не входит).

## 2. Порядок полной переустановки

Требуется: патченый драйвер NVIDIA уже установлен, карта `10de:248a`
определяется (`nvidia-smi`), запуск от администратора, Secure Boot выкл.
(для EFI), Fast Startup выкл. или перезагрузка именно Restart.

1. **ESP-EFI** (если ещё не установлен): `out\install-esp.ps1 -DryRun` →
   `-BootNextOnly -AllowNewBuild` → пользователь перезагружается → агент
   снимает `out\pull-log.ps1 -EspFile` и проверяет `out\verify-log.ps1`
   (код 0) → promote без `-BootNextOnly`. Детали: `BUILDING.md` §5.
2. **VBIOS override** сухим прогоном:
   `tools\vbios-override\install-vbios-override.ps1 -DryRun`
   (по умолчанию `-Offset 350`; `-Offset 300` — консервативная ступень).
   Установщик проверяет карту и ключ драйвера через `vbios-loader status`,
   сверяет размер/SHA-256 payload и показывает план loader `--dry-run`;
   в реестр ничего не пишет.
3. **Реальная запись**: тот же запуск без `-DryRun`. До записи делается
   `reg export` ключа драйвера в `tools/vbios-override/backups/`, затем
   `vbios-loader load payload-fgpcNNN.bin --gpu 0`; `status` должен
   показать сохранённый `sha256` payload. Запись в SPI-флеш не делается.
4. **Пользователь перезагружает Windows** (перезагрузка обязательна:
   драйвер текущей загрузки уже поднял стоковый VBIOS; применённый
   override виден только после инициализации GPU заново).
5. **Агент проверяет после загрузки** (см. §3). ESP-запись при этом уже
   первая в BootOrder, поэтому тот же перезапуск даёт свежий ESP-лог.

## 3. Проверка после перезагрузки

Все условия PASS; агент запускает проверки сам:

```powershell
tools\vbios-override\vbios-loader.exe verify --gpu 0   # override-active, running VBIOS = payload
nvidia-smi --query-gpu=clocks.max.sm --format=csv       # 1890 (+350) / 1845 (+300) МГц, не 1545
out\pull-log.ps1 -EspFile -Tag <метка>                  # при двух ESP нужен временный монт ESP — см. read-log.ps1 -EspLetter
out\verify-log.ps1 out\esp-log-<метка>.txt              # код 0
```

Примечание: при двух GPT-ESP на машине `read-log.ps1 -EspFile` без `-EspLetter`
может отказаться выбирать ESP; тогда агент временно монтирует системный
ESP (тот же, что выбрал `install-esp.ps1`) и читает лог с явной буквой.

## 4. Откат

```powershell
powershell -ExecutionPolicy Bypass -File tools\vbios-override\install-vbios-override.ps1 -Unload
```

Бэкап ключа + `vbios-loader unload --gpu 0`, затем перезагрузка;
`verify` → `no-override`, running VBIOS стоковый SHA-256
`642ce08408e5a00a266dac7f39eb91881cb22b73010621440646240309381c81`,
Max Clocks 1545 МГц. ESP-EFI откат не затрагивает (обратная операция —
`out\install-esp.ps1 -Remove`).

## 5. Запреты и границы

- `-Offset 400` установщик не предлагает: на 616.92 все 3 прогона
  Cyberpunk 2077 упали во время бенчмарка. Максимум доказанной
  стабильности — **+350 (1890 МГц)**; +300 — ступень с бо́льшим запасом.
- Ни `nvflash`, ни записи в SPI, ни правок напряжения/OCP/power в этом
  комплекте нет и не добавляется без отдельного решения владельца.
- Несовпадение размера/SHA-256 payload или отсутствие карты/ключа —
  отказ до записи реестра (код 1); несовпадение `status` после записи —
  код 2 и ручная проверка.
- Это только частоты. Override не меняет SM/L2/media/RT/PCIe Gen2
  (fuse-стена, см. `STATUS.md`) и не заменяет ESP-анлок и патченый драйвер.

## 6. Доказанные результаты (2026-12-31, драйвер 616.92)

| Режим | Max Clocks | Cyberpunk медиана | Итог |
|---|---:|---:|---|
| сток | 1545 МГц | 51,195 fps | baseline |
| `+100` | 1635 МГц | 54,077 fps | PASS |
| `+200` | 1740 МГц | 56,670 fps | PASS |
| `+300` | 1845 МГц | 58,965 fps | PASS |
| **`+350`** | **1890 МГц** | **59,830 fps** | **PASS, максимум стабильного** |
| `+400` | 1935 МГц | 3/3 падения во время бенчмарка | FAIL, не использовать |

На 1890 МГц: ~141 Вт / 57 °C, троттлинг только idle `0x1`, напряжение ядра
862,5–875,0 мВ (потолок REL 925 мВ). Полные доказательства и телеметрия:
[`PLAN-VBIOS-OVERRIDE-2026-12-31.md`](PLAN-VBIOS-OVERRIDE-2026-12-31.md),
[`../out/vbios-override-2026-12-31/`](../out/vbios-override-2026-12-31/README.md).
