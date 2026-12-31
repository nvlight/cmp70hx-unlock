# SPDX-License-Identifier: GPL-2.0-only
#Requires -Version 5.1
<#
    verify-log.ps1 - ПРИЁМКА ПРОГОНА НА ЖЕЛЕЗЕ ПО ФАЙЛУ ЛОГА.

    ЗАЧЕМ ОТДЕЛЬНЫЙ СКРИПТ, ЕСЛИ ЕСТЬ verify_v316.sh.

    verify_v316.sh проверяет СБОРКУ: что строки-маркеры не вырезаны
    оптимизатором. Он ничего не проверяет из того, что важно пользователю,
    а именно: открылись ли маски, встал ли GFX_SPEED_SELECT, работал ли
    FWSEC. Этап 8 (md5 5A1165367234A09EAD2A42334A90C97A) прошёл приёмку
    сборки 52/52, уехал на флешку, был закоммитан как "ожидаем 16,6 с" -
    и сломал рендер: 0 из 8 масок, dbg=0x007E0009 в 86 строках.

    Обнаружить это можно было за секунду, если бы скрипт смотрел на лог.
    Теперь он есть, и он ОБЯЗАТЕЛЕН до записи прогона как VERIFIED.

    ПРАВИЛО: сначала pull-log.ps1 БЕЗ -NoSave, потом verify-log.ps1,
    и только при PASS прогон записывается в out/BUILDS.md как VERIFIED.
    При FAIL прогон всё равно коммитится - как отвергнутый, с разбором.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$LogPath,
    # 0 = derive the expectation from the log's own mask count (2*N+2).
    # Pass a positive value only to override that, e.g. when checking a log
    # whose render section is not present at all.
    [int]$ExpectWpr2 = 0
)

$ErrorActionPreference = 'Stop'
$fails = @()
function Ok  ($m) { Write-Host ("  OK   " + $m) -ForegroundColor Green }
function Bad ($m) { Write-Host ("  FAIL " + $m) -ForegroundColor Red; $script:fails += $m }
function Note ($m) { Write-Host ("  --   " + $m) -ForegroundColor DarkGray }

if (-not (Test-Path $LogPath)) { throw "log not found: $LogPath" }
$raw = [IO.File]::ReadAllText($LogPath)

# --- v3.48: СОХРАНЁННЫЙ ФАЙЛ - ЭТО ТРАНСКРИПТ, А НЕ ЛОГ. ---------------
# pull-log.ps1 сохраняет stdout read-log.ps1, а туда попадают и подсказки
# Write-Host, и сводка '--- ключевые строки ---', которая перепечатывает
# каждую строку по списку префиксов (TIME и END входят в список). Поэтому лог
# в файле лежит ДВАЖДЫ.
#
# На этом уже была построена неверная выводка: два 'TIME I/O' и две пары 'END'
# читались как «два прогона в области лога», хотя второй экземпляр - из сводки.
# Любая счётная проверка на таком файле считает дважды.
#
# Режем по баннерам read-log.ps1, которые он печатает вокруг тела лога.
$bFrom = '================ ЛОГ С ФЛЕШКИ'
$bTo   = '=================== КОНЕЦ ЛОГА ==================='
$iFrom = $raw.IndexOf($bFrom)
$iTo   = $raw.IndexOf($bTo)
if ($iFrom -ge 0 -and $iTo -gt $iFrom) {
    $text = $raw.Substring($iFrom, $iTo - $iFrom)
    Write-Host "  (лог вырезан из транскрипта; сводка и подсказки отброшены)"
} else {
    $text = $raw
    Write-Host "  (баннеров тела лога нет - проверяю файл как есть)"
}
Write-Host ("=== " + (Split-Path $LogPath -Leaf) + " (" + $text.Length + " байт тела) ===")

# --- 1. главный признак: все гейты открылись -------------------------------
# Именно это сломалось в v3.23, и именно это пользователь видит.
# v3.40 переименовал строку: 'XVE window open' -> 'GFX gates open', потому что
# окно XVE вышло из списка целей. Регулярка берёт ОБА имени, иначе новая
# сборка объявила бы свой лог оборванным. Старые логи v3.3x проверяются как есть.
$m = [regex]::Match($text, '(?:XVE window open|GFX gates open) (\d+) of (\d+)')
if (-not $m.Success) {
    Bad "нет строки 'GFX gates open' (ранее 'XVE window open') - лог оборван или прогона не было"
} elseif ($m.Groups[1].Value -ne $m.Groups[2].Value) {
    Bad ("гейты открыты " + $m.Groups[1].Value + " из " + $m.Groups[2].Value + " - рендер сломан")
} else {
    Ok ("гейты открыты " + $m.Groups[1].Value + " из " + $m.Groups[2].Value)
}

# --- 2. главный признак рендера: 50 fps / 135 W --------------------------
if ($text -match 'GFX_SPEED_SELECT=0x00000004 SET') { Ok "GFX_SPEED_SELECT=0x00000004 SET (50 fps / 135 W)" }
else { Bad "GFX_SPEED_SELECT не встал в 0x4 - рендер не включён" }

# --- 2a. ВЕРДИКТ (v3.45) -------------------------------------------------
# Одна строка, которая говорит, что ИТОГ получилось: compute, render или оба.
# Проверяется отдельно от маркеров выше, потому что это единственное место,
# где вывод сведён к одному решению, и именно на него смотрит человек,
# когда загрузка идёт не так.
#
# Требуем полный набор подряд: 'VRC  <имя> : <вердикт>' и следом строка со
# значениями. Если значения нет, вердикт на экране был бы голословным.
$vm = [regex]::Match($text, 'VRC\s+(.+?)\s*:\s*(UNLOCKED \(compute \+ render\)|COMPUTE ONLY \(render not unlocked\)|RENDER ONLY \(compute not unlocked\)|NOT UNLOCKED)\s*\r?\nVRC\s+SS0/SS1 = (0x[0-9A-Fa-f]+) / (0x[0-9A-Fa-f]+)\s+GFX_SPEED_SELECT = (0x[0-9A-Fa-f]+)')
$vfmt = [regex]::Match($text, 'VRCFMT\s+1')
if (-not $vfmt.Success) {
    # Лог старой сборки: баннера вердикта в ней ещё не было. Это не отказ -
    # это отсутствие проверки. Именно поэтому проверка обязана быть
    # необязательной для старых логов: будь она строгой, её отключили бы
    # после первого же historic прогона, и она бы ничего не проверяла.
    Note "лог без VRCFMT - вердикт в этой сборке не печатался, проверка пропущена"
} elseif (-not $vm.Success) {
    Bad "VRCFMT есть, но строки вердикта VRC нет - баннер не напечатался"
} else {
    $vv = $vm.Groups[2].Value
    $vss0 = $vm.Groups[3].Value
    $vss1 = $vm.Groups[4].Value
    $vgfx = $vm.Groups[5].Value
    $comp = (($vss0 -eq '0x88888888') -and ($vss1 -eq '0x00000008'))
    $rend = ($vgfx -eq '0x00000004')

    # Вердикт обязан СООТВЕТСТВОВАТЬ значениям в той же строке. Расхождение
    # означает, что логика печати и логика решения разошлись, - а это хуже
    # любого из двух вариантов по отдельности, потому что оба выглядят
    # осмысленно.
    $want = if ($comp -and $rend) { 'UNLOCKED (compute + render)' }
            elseif ($comp)        { 'COMPUTE ONLY (render not unlocked)' }
            elseif ($rend)        { 'RENDER ONLY (compute not unlocked)' }
            else                  { 'NOT UNLOCKED' }
    if ($vv -eq $want) {
        Ok ("вердикт: " + $vv)
        Note ("  по значениям: compute=" + $comp + " render=" + $rend)
    } else {
        Bad ("вердикт '" + $vv + "' противоречит значениям SS0/SS1=" + $vss0 + "/" + $vss1 + " GFX=" + $vgfx + " - должно быть '" + $want + "'")
    }
}

# --- 2b. ВЕРДИКТ ПРОТИВ ФАКТА ЗАПИСИ СЕЛЕКТОРА (v3.46) -----------------
# Проверка 2a сверяет вердикт с напечатанными значениями, то есть с ним самим.
# Эта сверяет вердикт с НЕЗАВИСИМЫМ свидетельством того, что запись селектора
# состоялась, - со строкой 'G2GFX ... ORDER A ... SET'.
#
# Зачем: на прогоне usb-log-1004-135604 вердикт напечатал
# 'COMPUTE ONLY' при 'G2GFX ... GFX_SPEED_SELECT=0x00000004 SET' в этом же
# логе. Проверка 2a такого не видит по построению - устаревшее значение
# внутренне согласовано само с собой. Единственное, что это поймало бы, -
# сверка с фактом записи.
$gfxSet = $text -match 'ORDER A \(GFX after SS\): GFX_SPEED_SELECT=0x00000004 SET'
if ($vfmt.Success -and $vm.Success -and $gfxSet) {
    if ($vv -eq 'UNLOCKED (compute + render)') {
        Ok "вердикт согласован с фактом записи GFX_SPEED_SELECT"
    } else {
        Bad ("вердикт '" + $vv + "', но в логе есть 'ORDER A ... 0x00000004 SET' - селектор записался, вердикт врёт (значение в VRC устарело?)")
    }
}

# --- 2c. ЧИСЛО ПРЯМЫХ ВЫВОДОВ НА КОНСОЛЬ (v3.47) -------------------------
# Прямой вывод мимо кольца не оставляет следа НИГДЕ: не в кольце, не в
# файловом логе. Поэтому по логу нельзя доказать, что рамка вердикта дошла до
# экрана, - а это единственное, ради чего баннер и делался.
# Приложение считает вызовы fx_console_raw и пишет их число сюда.
#
# Ожидается ровно 7: 2 верхние строки (карта + 'Unlocking') + 5 строк рамки.
# Больше на экране быть не должно: 20 пробных строк, пульс, заголовки
# 'unlock done' и 'last N lines' и версионные баннеры выключены в
# RELEASE_BUILD.
#
# v3.48: берётся строка FINAL, а не первая попавшаяся. Промежуточная строка
# (BEFORE) снимается в fx_io_report(), который вызывается ВЫШЕ по потоку, чем
# печать рамки, и поэтому по построению не может её учитывать. На прогоне
# 1004-161017 она дала 2 вместо 7 - и была права: измерялось не то, что
# объявлялось проверенным.
# Считается в ЛЮБОЙ форме: и старая 'SCREEN raw console lines=N
# (frame+card+unlocking)' из v3.47, и новая '... N FINAL' из v3.48.
$smA = [regex]::Match($text, 'SCREEN raw console lines=(\d+)')
$smF = [regex]::Match($text, 'SCREEN raw console lines=(\d+) FINAL')
# v3.48: СТРОГОСТЬ ПО СБОРКЕ, А НЕ ПО ФОРМАТЕ СТРОКИ.
#
# Число требуется ВСЕГДА, где счётчик есть, - иначе прогоны v3.47 с 18
# прямыми строками снова начали бы проходить, а это ровно тот дефект, который
# приёмка поймала.
#
# Отдельно проверяется FINAL, и только для v3.48+: строка 'RET   returning to
# firmware' печатается начиная с v3.48, и наличие FINAL после неё обязательно.
# Раньше отсутствие SCREEN было всегда Note - «старый формат». На прогонах
# 1004-151011, -161157, -163842 и -171751 FINAL действительно отсутствовал, но
# НЕ потому, что лог рвался на записи: данные были на флешке, а читалка
# read-log.ps1 обрезала текст по маркеру 'END ---- end of log ----', который
# печатается ДО выгрузки кольца. То есть приёмка молча соглашалась с потерей
# данных, причина потери была не в приложении, а в скрипте на стороне ПК.
# Отчёт «не знаю» на повреждённом входе снаружи неотличим от согласия - это
# худший вид проверки, и он был именно таким.
# v3.50: БРАТЬ FINAL, А НЕ ПЕРВУЮ ПОПАВШУЮСЯ СТРОКУ.
#
# Строк два вида, и их нельзя путать: BEFORE снимается в fx_io_report(), который
# вызывается ВЫШЕ по потоку, чем печать рамки вердикта, и по построению не
# может её учитывать - он всегда ровно на 5 меньше. Проверка брала первую
# найденную, то есть BEFORE, и на прогоне 1004-171751 ругалась «2 вместо 7» на
# экране, где было ровно 7 строк и рядом в логе лежало 'FINAL ... = 7'.
# Это тот же класс ошибки, что и с формулой 2*маски+2: проверка оценивает не
# то, что объявляет проверенным.
$isNew = ($text -match 'RET   returning to firmware')
$sm   = if ($smF.Success) { $smF } else { $smA }
if (-not $sm.Success) {
    if (-not $isNew) {
        Note "лог без счётчика SCREEN - в этой сборке он ещё не печатался (старый формат)"
    } else {
        Bad "сборка v3.48+ (есть RET), а счётчика SCREEN нет - лог оборвался раньше отчёта"
    }
} else {
    $sc = [int]$sm.Groups[1].Value
    $which = if ($smF.Success) { "FINAL" } else { "единственный доступный" }
    if ($sc -eq 7) { Ok ("на консоль ушло 7 прямых строк (карта, Unlocking, рамка из 5) - счётчик " + $which) }
    else { Bad ("на консоль ушло " + $sc + " прямых строк вместо 7 (счётчик " + $which + ") - на экране либо лишний шум, либо не напечаталась часть рамки") }

    if ($isNew -and -not $smF.Success) {
        Bad "сборка v3.48+, есть счётчик SCREEN, но нет FINAL - лог потерян между рамкой вердикта и её счётчиком"
    }
}

# --- 2d. ВЫГРУЗКА КОЛЬЦА КОНСОЛИ В ЛОГ (v3.47, закрыт в v3.50) -------------
# «Незакрытый дефект с v3.19»: fx_pr_dump() не даёт в лог ни байта ни в одном
# прогоне. НА САМОМ ДЕЛЕ ДАВАЛ, и всегда - обрезала читалка
# read-log.ps1 по маркеру 'END ---- end of log ----', который печатается ДО
# выгрузки кольца. Доказано прямым чтением флешки на прогоне 1004-171751:
#     150  END   ---- end of log ----
#     151  TIME  SCREEN raw console lines=7 FINAL ... logOn=1 flush_fails=0
#     152  PRN   ==== console ring: 720 calls, 25836 chars ...
#     203  PRND  AFTER  ring dump: entered=1 ... flush_fails=0
#     204  RET   returning to firmware WITHOUT reboot ...
#     205  не записан  <- вот здесь останавливалась чтение, и это было верно
# Отсутствие flush_fails=0-сообщения об отказе WriteBlocks было самым
# убедительным доводом против гипотезы «запись отказывалась»: отказов не было
# ни разу. Но и этой строки не было видно - по той же причине, что и всего
# остального.
#
# Именно поэтому счётчик входов и маркеры вокруг fx_pr_dump были поставлены в
# v3.47 ДО того, как причина стала известна: без них отличить «не вызвали» от
# «вызвали и потеряли» было нечем, и любая гипотеза оставалась бы такой же
# правдоподобной, как и неверная.
#
# v3.47 поставил два маркера вокруг вызова и счётчик ВХОДОВ (раньше счётчик
# стоял после трёх ранних выходов и показывал «прошло», а не «вызвали»).
# Теперь исход читается однозначно, и эти проверки фиксируют его как
# отслеживаемый факт, а не как неизвестность.
#
# Старые логи маркеров не содержат: для них это Note, а не Fail - иначе
# проверку отключили бы после первого же historic прогона, и она бы ничего
# не проверяла (ровно тот аргумент, что у проверки 2a).
$prB = [regex]::Match($text, 'PRND  BEFORE ring dump: entered=(\d+)')
$prA = [regex]::Match($text, 'PRND  AFTER  ring dump: entered=(\d+)')
$prH = [regex]::Match($text, 'PRN   ==== console ring:')
if (-not $prB.Success -and -not $prA.Success) {
    if (-not $isNew) {
        Note "лог без маркеров PRND - выгрузка кольца не измерялась (старый формат)"
    } else {
        Bad "сборка v3.48+ (есть RET), но маркеров PRND нет - лог оборвался на выгрузке кольца"
    }
} elseif (-not $prB.Success) {
    Bad "есть AFTER, но нет BEFORE - код вызова fx_pr_dump не выполняется вовсе"
} elseif (-not $prA.Success) {
    Bad "есть BEFORE, но нет AFTER - запись лога рвётся внутри fx_pr_dump"
} elseif ([int]$prA.Groups[1].Value -lt [int]$prB.Groups[1].Value + 1) {
    Bad ("входов в fx_pr_dump: " + $prB.Groups[1].Value + " -> " + $prA.Groups[1].Value +
         " - счётчик входов не растёт, выгрузка не вызывается")
} elseif (-not $prH.Success) {
    Bad ("fx_pr_dump вызван " + $prA.Groups[1].Value +
         " раз, но заголовка 'PRN ==== console ring:' в логе нет - кольцо теряется")
} else {
    Ok ("кольцо выгружено в лог (входов в fx_pr_dump: " + $prA.Groups[1].Value + ")")
}

# --- 2e. ВЫВОД ДО КОЛЬЦА НЕ ПОТЕРЯН (v3.47) --------------------------------
# До v3.47 строки, напечатанные до выделения кольца (баннер профиля и весь
# разбор device path из log_init), уходили ПРЯМО НА КОНСОЛЬ и в файловый
# лог не попадали вообще: единственная копия жила на экране и исчезала через
# полсекунды. Теперь они копятся в буфере и выгружаются в файл.
#
# Проверяем, что буфер не переполнился молча: DROPPED обязан быть 0.
$pre = [regex]::Match($text, 'PRE   pre-ring buffer: (\d+) chars, capacity (\d+), DROPPED (\d+)')
if (-not $pre.Success) {
    Note "лог без строки PRE - вывод до кольца не сохранялся (старый формат)"
} elseif ([int]$pre.Groups[3].Value -ne 0) {
    Bad ("буфер вывода до кольца переполнился: отброшено " + $pre.Groups[3].Value +
         " символов из " + $pre.Groups[1].Value)
} else {
    Ok ("вывод до кольца сохранён в лог (" + $pre.Groups[1].Value + " символов, потерь нет)")
}

# --- 3. dbg=0x007E0009 -----------------------------------------------------
# Известное значение из ПРОШЛОЙ регрессии (KNOWN-ISSUES). Именно оно
# заполнило 86 строк в v3.23 и поймало бы тот прогон мгновенно.
$bad9 = ([regex]::Matches($text, 'dbg=0x007E0009')).Count
if ($bad9 -eq 0) { Ok "нет ни одного dbg=0x007E0009" }
else { Bad ("dbg=0x007E0009 встречается " + $bad9 + " раз - ботер не выполняется") }

# --- 4. FWSEC --------------------------------------------------------------
# Mini-replay SWIFF2 runs an intentionally stock-less IFF window through
# FLR cycles; fwsec fails there are the expected signature (measured r5),
# not a release-path regression.  Only downgrade when that marker exists.
$fails4 = ([regex]::Matches($text, 'FWSEC ours FAIL')).Count
$sw2Replay = (([regex]::Matches($text, '(?m)^SWIFF2 REPLAY window=514-515')).Count -ge 1)
if ($fails4 -eq 0) { Ok "нет ни одного 'FWSEC ours FAIL'" }
elseif ($sw2Replay) { Note ("'FWSEC ours FAIL' x" + $fails4 + " - ожидаемо для SWIFF2 mini-replay (окно без стоковых записей)") }
else { Bad ("'FWSEC ours FAIL' " + $fails4 + " раз - путь открытия масок не проходит") }

# --- 5. WPR2 ---------------------------------------------------------------
# Ожидание ВЫВОДИТСЯ ИЗ САМОГО ЛОГА, а не задано константой.
#
#     WPR2 ESTABLISHED = <число масок> + 1
#
# Проверено на 20 прогонах, ноль исключений:
#     2 маски -> 3   (14 прогонов)
#     8 масок -> 9   (usb-log-v337, -v338, -v339, -v340)
# То есть ровно один проход установки WPR2 на маску плюс один фиксированный.
#
# ============ v3.48: ЭТА ФОРМУЛА БЫЛА ПОДОБРАНА ПОД ИСПОРЧЕННЫЙ ВХОД ======
#
# До v3.48 стояло '2 * маски + 2', и комментарий объяснял это так: «рендер-цикл
# делает по FLR-минициклу на маску, и каждый миницикл прогоняет путь установки
# WPR2 дважды, плюс два фиксированных». И то и другое оказалось неверным.
#
# Причина: сохранённый usb-log-*.txt - это stdout read-log.ps1, а не сам лог, и
# лог в нём лежит ДВАЖДЫ (тело + сводка '--- ключевые строки ---', где
# перепечатываются все строки по списку префиксов, и TIME/END в списке есть).
# Проверка считала по всему файлу и получала удвоенное число: 6 вместо 3 и
# 18 вместо 9. Ожидание '2*маски+2' было подогнано под эти удвоенные числа.
#
# Что из этого следует и почему это важно. Проверка проходила не потому, что
# формула была верной, а потому что обе её стороны - и счётчик, и ожидание -
# были испорчены одинаково. Она подтверждала согласие двух одинаково
# искажённых величин, а не соответствие модели действительности. Стоило убрать
# удвоение - и проверка немедленно заявила о расхождении. То есть она
# оказалась права, а не сломалась.
#
# Та же ошибка была и в объяснении механизма ('дважды на миницикл'): реально
# проход один на маску. Механизм здесь не восстанавливаем из логов, поэтому
# ниже стоит только измеренное число, без выдуманного обоснования.
#
# Более широкая мысль, из которой это выросло: проверка, откалиброванная по
# испорченному входу, опаснее отсутствующей - она даёт уверенность ровно там,
# где её нет. Правило на будущее: любая константа в приёмке должна быть
# выведена из числа, посчитанного по телу лога, и её источник должен быть
# назван.
$w = ([regex]::Matches($text, 'WPR2 ESTABLISHED')).Count
$maskCount = 0
$mg = [regex]::Match($text, '(?:XVE window open|GFX gates open) \d+ of (\d+)')
if ($mg.Success) { $maskCount = [int]$mg.Groups[1].Value }

if ($ExpectWpr2 -gt 0) {
    $want = $ExpectWpr2
    $why = "задано -ExpectWpr2"
} elseif ($maskCount -gt 0) {
    $want = $maskCount + 1
    $why = ("маски+1 (" + $maskCount + "+1), маски взяты из тела лога")
    # SM48 V67-arm runs one extra early_unlock_path (own FLR cycle),
    # which establishes WPR2 exactly once more (measured: probe-r1).
    if ([regex]::Matches($text, '(?m)^SM48PROBE V67WR ').Count -eq 1) {
        $want += 1
        $why += " +1 SM48 V67-проба (свой early_unlock_path)"
    }
    # MEDIA_PROBE runs one fresh FLR + early_unlock_path per media field
    # (NVENC, NVDEC); each establishes WPR2 once (measured: fullprobe-r0,
    # 2 masks -> 3 base + 2 shots = 5).
    $mpShots = [regex]::Matches($text, '(?m)^MEDIAPROBE V67WR ').Count
    if ($mpShots -gt 0) {
        $want += $mpShots
        $why += (" +" + $mpShots + " MEDIAPROBE-выстрела (свой early_unlock_path)")
    }
    # SWIFFARM interleaved: one early_unlock_path per prepatched slot
    # cycle (+ witness/ext/restore cycles).  Old falcgen r0 log: ABORTED
    # slot= with no WITNESS/EXT lines counts as its single shot.
    $saShots = [regex]::Matches($text, '(?m)^SWIFFARM SLOT ').Count +
               [regex]::Matches($text, '(?m)^SWIFFARM WITNESS ').Count +
               [regex]::Matches($text, '(?m)^SWIFFARM EXT ').Count +
               [regex]::Matches($text, '(?m)^SWIFFARM ABORTED slot=').Count +
               [regex]::Matches($text, '(?m)^SWIFFARM SWITCH ').Count
    if ([regex]::Matches($text, '(?m)^SWIFFARM EXT .*res=ARMED').Count -eq 1 -and
        [regex]::Matches($text, '(?m)^SWIFFARM ABORTED ').Count -eq 1) {
        $saShots += 1   # restore shot after an armed-window abort
    }
    if ($saShots -gt 0) {
        $want += $saShots
        $why += (" +" + $saShots + " SWIFFARM-выстрелов")
    }
    if ([regex]::Matches($text, '(?m)^SWIFF2 SLOT ').Count -eq 1) {
        $want += 3
        $why += " +3 SWIFF2-выстрела с early_unlock_path (коммит без FLR)"
    }
} else {
    Bad ("не найдено число масок в логе и -ExpectWpr2 не задан: строка 'GFX gates open N of N' отсутствует, проверить WPR2 нечем")
    $want = 0
    $why = "нечем проверить"
}

if ($want -gt 0) {
    if ($w -eq $want) { Ok ("WPR2 ESTABLISHED " + $w + " раз (ровно как предсказано: " + $why + ")") }
    elseif ($sw2Replay) { Note ("WPR2 ESTABLISHED " + $w + " раз при ожидаемых " + $want + " - циклы mini-replay с битым окном fwsec не проходят (ожидаемо, r5)") }
    else { Bad ("WPR2 ESTABLISHED " + $w + " раз, ожидалось ровно " + $want + " (" + $why + ") - число минициклов не совпало с числом масок") }
}

# --- 6. маски открылись поимённо ------------------------------------------
$opened = ([regex]::Matches($text, 'became 0xFFFFFFFF OPEN')).Count
$locked = ([regex]::Matches($text, 'remained locked')).Count
if ($locked -eq 0) { Ok ("ни одна маска не осталась закрытой (" + $opened + " открыто)") }
else { Bad ($locked.ToString() + " масок остались закрытыми (открыто " + $opened + ")") }

# --- 7. лог дописан полностью ---------------------------------------------
if ($text -match 'END\s+---- end of log ----') { Ok "маркер END на месте - приложение дописало лог" }
else { Bad "нет маркера END - лог оборван, результат непригоден" }

# --- 8. финальный dbg в END-строке ----------------------------------------
# ВНИМАНИЕ, ИСТОРИЯ ОШИБКИ. Этот пункт раньше требовал dbg=0x00000000 и
# сработал ложной тревогой на прогоне v3.25 - полностью рабочем, 8 из 8,
# GFX_SPEED_SELECT встал, пользователь проверил игру и LLM.
#
# Требование было НЕВЕРНЫМ, и вот почему. dbg = mmio_read32(GSP_BASE+0x94) -
# регистр DEBUGINFO ядра GSP. Код в него НИ РАЗУ НЕ ПИШЕТ: mmio_write32 на
# этот адрес в проекте отсутствует. Это регистр-симптом, значение задаёт сам
# движок.
#
# dbg НЕ является критерием приёмки:
#   - собственный лог проекта пишет 'dbg not checked by driver', то есть
#     драйвер NVIDIA его не проверяет;
#   - значение 0xDA550000 наблюдается в РАБОЧИХ прогонах (18-24 раза в каждом
#     из v321/v322/v324), и docs/70HX-NEXT-STEPS.md §3g фиксирует его рядом с
#     'WPR2 ESTABLISHED' и 'BOOTER iters=5 ... PLM-OPEN';
#   - по прогонам: 0x00000000 x6, 0x00000001 x16-18, 0xDA550000 x18-24 -
#     все в рабочих; 0x007E0009 x86 - ТОЛЬКО в сломанном v3.23.
#
# Единственная полезная роль dbg - отпечаток 'наш ucode выполнялся'.
# 0x007E0009 означает 'ядро стартует и гибнет'; именно он поймал отказ
# v3.23 за секунды. Поэтому проверка живёт выше, в пункте 3, и только она.
#
# Здесь значение печатается для сведения и для сравнения с прошлыми
# прогонами, но PASS/FAIL от него НЕ зависит.
$e = [regex]::Match($text, 'END\s+ss0=.*')
if (-not $e.Success) { Bad "нет END-строки со снимком состояния" }
else {
    $dbgv = [regex]::Match($e.Value, 'dbg=0x[0-9A-Fa-f]+')
    if ($dbgv.Success) {
        if ($dbgv.Value -eq 'dbg=0x007E0009') {
            Bad "END: dbg=0x007E0009 - ядро стартует и гибнет"
        } else {
            Note ("END: " + $dbgv.Value + " - диагностическое значение движка, критерием НЕ является (см. комментарий в скрипте)")
        }
    }
    if ($e.Value -match 'PLM=0xFFFFFFFF') { Ok "END: PLM=0xFFFFFFFF" }
    else { Note ("END: " + [regex]::Match($e.Value, 'PLM=0x[0-9A-Fa-f]+').Value + " - не 0xFFFFFFFF") }
}

# --- 9. счётчики этапа 9: механизм и время --------------------------------
# Отсутствие QUIESCE - это НЕ отказ железа, а признак того, что сборка
# старше этапа 9 (строка появилась только в нём). Поэтому Note, а не Bad:
# аппаратные критерии 1-8 выше всё равно решают исход. Наличие самой строки
# в бинаре проверяет verify_v316.sh, так что дырки тут не остаётся.
$q = [regex]::Match($text, 'QUIESCE calls=(\d+) fast=(\d+) slow=(\d+) total=(\d+)us max=(\d+)us')
if (-not $q.Success) {
    Note "нет строки QUIESCE - сборка старше этапа 9, измерение покоя в ней не было"
} else {
    Ok ("QUIESCE calls=" + $q.Groups[1].Value + " fast=" + $q.Groups[2].Value +
        " slow=" + $q.Groups[3].Value + " max=" + $q.Groups[5].Value + "us")
    if ($q.Groups[3].Value -eq '0') { Ok "движок усёкся по событию в 100% случаев - версия механизма работает" }
    else { Note ("бюджет исчерпан " + $q.Groups[3].Value + " раз из " + $q.Groups[1].Value + " - см. max=" + $q.Groups[5].Value + "us") }
}

# --- 9a. поимённый список медленных мест ---------------------------------
# Добавлен в сборке этапа 11. Без него известно только ЧТО десять мест
# медленные, но не ГДЕ ИМЕННО, а это ровно то, что нужно, чтобы не гадать
# с очередной правкой.
$qs = [regex]::Matches($text, 'QSLOW\s+(\S.*?)\s+cpuctl=0x([0-9A-Fa-f]+)\s+waited=(\d+)us')
if ($qs.Count -eq 0) {
    Note "нет строк QSLOW - сборка старше этапа 11, поимённого списка в ней не было"
} else {
    Ok ("QSLOW: " + $qs.Count + " поимённых медленных мест (это крупнейшая статья бюджета)")
    $g = $qs | ForEach-Object { [pscustomobject]@{ site = $_.Groups[1].Value; cc = $_.Groups[2].Value; us = [int]$_.Groups[3].Value } }
    $g | Group-Object site | Sort-Object Count -Descending | ForEach-Object {
        Note ("  " + $_.Name + "  x" + $_.Count + "  cpuctl=0x" + $_.Group[0].cc +
              "  " + [Math]::Round((($_.Group | Measure-Object us -Sum).Sum) / 1000, 1) + " ms всего")
    }
}
$r = [regex]::Match($text, 'RESETREADY calls=(\d+) skipped=(\d+) early=(\d+) budgetout=(\d+) total=(\d+)us')
if ($r.Success) {
    Note ("RESETREADY calls=" + $r.Groups[1].Value + " skipped=" + $r.Groups[2].Value +
          " early=" + $r.Groups[3].Value + " total=" + $r.Groups[5].Value + "us")
    if ([int]$r.Groups[2].Value -eq 0) {
        Note "skipped=0 - правка этапа 10 не сработала, время не упадёт"
    }
} else {
    Note "нет строки RESETREADY в формате этапа 10 (skipped=) - сборка старше"
}

# --- 9c. встал ли BAR0 - функциональный сигнал после FLR ------------------
# Этап 13r. Живость конфигурационного пространства бесполезна (этап 13:
# ответ за 8-9 мкс, значение не меняется). А вот встал ли BAR0 после
# перезаписи - признак функциональный.
#
# ВНИМАНИЕ, ИСТОРИЯ ОШИБКИ. Первая версия этого пункта искала подстроку
# 'NOT STUCK' ПО ВСЕМУ ЛОГУ и на прогоне v3.30 объявила ложную тревогу:
# 'BAR0 НЕ встал в 2 случаях из 8'. На деле все 8 строк читались
#     BARR  bar0 write: want=0xF6000000 got=0xF6000000 STUCK
# а зацепил поиск чужую строку из давней диагностики wpr2_probe, где слова
# 'NOT STUCK' просто стоят в СОБСТВЕННОМ сообщении:
#     PROBE  readback 0x0082380C = 0x00888888 NOT STUCK (probably just reporting)
#
# Это ТРЕТЬЯ ложная тревога от чекера и ВТОРАЯ по той же причине: подстрока
# ищется по всему логу вместо привязки к нужной строке. Первая была с
# dbg=0x00000000. Обе виноваты не железо, а инструмент проверки.
#
# Теперь разбор идёт ТОЛЬКО по строкам, начинающимся с 'BARR'.
$barLines = $text -split "`n" | Where-Object { $_ -match '^\s*BARR\s+bar0 write:' }
$bstuck = 0; $bno = 0
foreach ($bl in $barLines) {
    if ($bl -match 'NOT\s+STUCK') { $bno++ } elseif ($bl -match '\bSTUCK\b') { $bstuck++ }
}
if ($barLines.Count -eq 0) {
    Note "нет строк BARR - сборка старше этапа 13r"
} elseif ($bno -eq 0) {
    Ok ("BARR: BAR0 встал во всех " + $barLines.Count + " случаях (строки разобраны только из BARR)")
} else {
    Bad ("BARR: BAR0 НЕ встал в " + $bno + " случаях из " + $barLines.Count + " - после FLR ждать недостаточно")
}

# --- 9b. готовность устройства после FLR ----------------------------------
# Этап 13. Секция FLR стоит 499,3 мс при бюджете 500 мс, то есть почти
# целиком из двух слепых пауз. Здесь заменена одна из них - та, что стоит
# сразу после инициирования FLR - на ожидание ответа конфигурационного
# пространства. Бюджет остался 200 мс, поэтому худший случай равен прежнему.
$f = [regex]::Match($text, 'FLRREADY calls=(\d+) fast=(\d+) waited=(\d+) never=(\d+) total=(\d+)us max=(\d+)us last_id=0x([0-9A-Fa-f]+) last_raw=0x([0-9A-Fa-f]+)')
if (-not $f.Success) {
    Note "нет строки FLRREADY - сборка старше этапа 13, замер готовности после FLR в ней не было"
} else {
    Ok ("FLRREADY calls=" + $f.Groups[1].Value + " fast=" + $f.Groups[2].Value +
        " waited=" + $f.Groups[3].Value + " never=" + $f.Groups[4].Value +
        " max=" + $f.Groups[6].Value + "us  last_id=0x" + $f.Groups[7].Value)
    if ($f.Groups[4].Value -eq '0') {
        Note ("устройство ответило всегда; max=" + $f.Groups[6].Value + " мкс - это и есть измеренная величина для этапа 14 (пауза 300 мс)")
    } else {
        Note ("устройство НЕ ответило " + $f.Groups[4].Value + " раз из " + $f.Groups[1].Value + " - значит бюджет 200 мс выжигается целиком, замены нет")
    }
}

# --- 9d. read-only GR topology census ------------------------------------
# Optional for release/old logs, strict when GRTOPOFMT announces the format.
# Every stage must be complete; a partial PRE/POST pair cannot distinguish a
# firmware-time change from a truncated raw log.
$gtFmt = [regex]::Matches($text, '(?m)^GRTOPOFMT\s+([12])\s*$')
if ($gtFmt.Count -eq 0) {
    Note "нет GRTOPOFMT - read-only topology census в этой сборке выключен"
} else {
    foreach ($stage in @('PRE', 'POST')) {
        $begin = [regex]::Matches($text, "(?m)^GRTOPO BEGIN $stage read-only\s*$")
        $end = [regex]::Matches($text, "(?m)^GRTOPO END $stage\s*$")
        $fuse = [regex]::Matches($text, "(?m)^GRTOPO $stage FUSE ")
        $effective = [regex]::Matches($text, "(?m)^GRTOPO $stage EFFECTIVE ")
        $ptop = [regex]::Matches($text, "(?m)^GRTOPO $stage PTOP ")
        $corr = [regex]::Matches($text, "(?m)^GRTOPO $stage CORR ")
        $gpcs = [regex]::Matches($text, "(?m)^GRTOPO $stage GPC([0-5]) ")
        $ids = @($gpcs | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)

        # fmt 2 (SM48 Phase 1) обязывает также полные GRTOPO2-строки.
        $need2 = ($gtFmt[0].Groups[1].Value -eq '2')
        $v2ok = $true
        if ($need2) {
            $v2want = @('FUSECTL', 'GATES', 'BANKS ', 'BANKSB ', 'MEDIA ', 'MEMFLR ', 'MEMFLR2 ')
            foreach ($w in $v2want) {
                if ([regex]::Matches($text, "(?m)^GRTOPO2 $stage $w").Count -ne 1) { $v2ok = $false }
            }
            $v2gpc = [regex]::Matches($text, "(?m)^GRTOPO2 $stage GPC([0-5]) ")
            $v2ids = @($v2gpc | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
            if ($v2gpc.Count -ne 6 -or $v2ids.Count -ne 6) { $v2ok = $false }
        }
        if ($begin.Count -eq 1 -and $end.Count -eq 1 -and
            $fuse.Count -eq 1 -and $effective.Count -eq 1 -and
            $ptop.Count -eq 1 -and $corr.Count -eq 1 -and
            $gpcs.Count -eq 6 -and $ids.Count -eq 6 -and $v2ok) {
            Ok ("GRTOPO " + $stage + ": полный read-only снимок, GPC0..5")
        } else {
            Bad ("GRTOPO " + $stage + ": неполный снимок (begin=" + $begin.Count +
                 " end=" + $end.Count + " fuse=" + $fuse.Count +
                 " effective=" + $effective.Count + " ptop=" + $ptop.Count +
                 " gpc=" + $gpcs.Count + " unique=" + $ids.Count +
                 " corr=" + $corr.Count + " v2ok=" + $v2ok + ")")
        }
    }
}

# --- 9d2. SM48 volatile probe (Phase 2) -------------------------------------
# Optional; strict when SM48PROBE BEGIN is present: exactly one outcome line
# (HOSTWR/V67WR with res=, or REFUSED).  Post-FLR persistence is NOT decidable
# from this log alone (SM count in Windows is the verdict) -- here we only
# prove the write attempt happened exactly once with its pre-FLR readback.
$smBeg = [regex]::Matches($text, '(?m)^SM48PROBE BEGIN (host|v67)-write gpc2_tpc0 ')
if ($smBeg.Count -eq 0) {
    Note "нет SM48PROBE - SM48 volatile probe в этой сборке выключен"
} else {
    $smWr  = [regex]::Matches($text, '(?m)^SM48PROBE (HOSTWR|V67WR) raw_rb=0x([0-9a-fA-F]{8}) status=0x([0-9a-fA-F]{8}) res=(CLEARED|UNCHANGED)\s*$')
    $smRef = [regex]::Matches($text, '(?m)^SM48PROBE REFUSED precondition ')
    if ($smBeg.Count -eq 1 -and (($smWr.Count -eq 1 -and $smRef.Count -eq 0) -or ($smWr.Count -eq 0 -and $smRef.Count -eq 1))) {
        if ($smRef.Count -eq 1) {
            Ok "SM48PROBE: interlock отказал в записи (REFUSED), запись не выполнялась"
        } else {
            Ok ("SM48PROBE: " + $smWr[0].Groups[1].Value + " выполнена один раз, raw_rb=0x" + $smWr[0].Groups[2].Value +
                " status=0x" + $smWr[0].Groups[3].Value + " res=" + $smWr[0].Groups[4].Value +
                " (pre-FLR; post-FLR вердикт - SM count в Windows)")
        }
    } else {
        Bad ("SM48PROBE: неоднозначный исход (begin=" + $smBeg.Count +
             " wr=" + $smWr.Count + " refused=" + $smRef.Count + ")")
    }
}

# --- 9d3. read-only fuse-row dump (SM48 Phase 4 prep) -----------------------
# Optional; strict when FUSEROWS1 BEGIN is present: exactly one BEGIN/END,
# 768 unique row lines, verify_mismatch=0 and restore_ok=1.  An ABORT line
# instead of END is a failed dump, not a pass.
$frBeg = [regex]::Matches($text, '(?m)^FUSEROWS1 BEGIN rows=768 ')
if ($frBeg.Count -eq 0) {
    Note "нет FUSEROWS1 - fuse-row dump в этой сборке выключен"
} else {
    $frEnd  = [regex]::Matches($text, '(?m)^FUSEROWS1 END verify_mismatch=0 restore_ok=1\s*$')
    $frRows = [regex]::Matches($text, '(?m)^FUSEROWS1 row=0x([0-9a-fA-F]{3}) val=0x[0-9a-fA-F]{8}\s*$')
    $frIds  = @($frRows | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
    $frAbort = [regex]::Matches($text, '(?m)^FUSEROWS1 ABORT ')
    if ($frBeg.Count -eq 1 -and $frEnd.Count -eq 1 -and $frRows.Count -eq 768 -and $frIds.Count -eq 768 -and $frAbort.Count -eq 0) {
        Ok "FUSEROWS1: полный дамп 768 строк, verify_mismatch=0, restore_ok=1"
    } else {
        Bad ("FUSEROWS1: неполный дамп (begin=" + $frBeg.Count + " end=" + $frEnd.Count +
             " rows=" + $frRows.Count + " unique=" + $frIds.Count + " abort=" + $frAbort.Count + ")")
    }
}

# --- 9d4. SW-IFF host-path test (SM48 Phase 4 prep) ------------------------
# Optional; strict when SWIFF1 BEGIN is present: exactly one HOST outcome
# and one RESTORE with ok=1.  res=LANDED/DROPPED is data, not pass/fail here.
$swBeg = [regex]::Matches($text, '(?m)^SWIFF1 BEGIN host-slot518m4 ')
if ($swBeg.Count -eq 0) {
    Note "нет SWIFF1 - SW-IFF host-тест в этой сборке выключен"
} else {
    $swHost = [regex]::Matches($text, '(?m)^SWIFF1 HOST slot=514 want=0x([0-9a-fA-F]{8}) got=0x([0-9a-fA-F]{8}) iff_rb=0x[0-9a-fA-F]{8} idle=\d res=(LANDED|DROPPED)\s*$')
    $swRes  = [regex]::Matches($text, '(?m)^SWIFF1 RESTORE iff_rb=0x[0-9a-fA-F]{8} addr_rb=0x[0-9a-fA-F]{8} ok=1\s*$')
    $swRef  = [regex]::Matches($text, '(?m)^SWIFF1 REFUSED precondition ')
    if ($swBeg.Count -eq 1 -and $swRes.Count -eq 1 -and (($swHost.Count -eq 1 -and $swRef.Count -eq 0) -or ($swHost.Count -eq 0 -and $swRef.Count -eq 1))) {
        if ($swRef.Count -eq 1) {
            Ok "SWIFF1: interlock отказал (REFUSED), окно не трогалось"
        } else {
            Ok ("SWIFF1: host overlay-slot тест выполнен, got=0x" + $swHost[0].Groups[2].Value +
                " res=" + $swHost[0].Groups[3].Value + ", окно восстановлено (RESTORE ok=1)")
        }
    } else {
        Bad ("SWIFF1: неоднозначный исход (begin=" + $swBeg.Count + " host=" + $swHost.Count +
             " restore=" + $swRes.Count + " refused=" + $swRef.Count + ")")
    }
}

# --- 9d5. SW-IFF arm (SM48 Phase 4) -----------------------------------------
# Optional; strict when SWIFFARM BEGIN is present.  Interleaved form:
# ARMED requires WITNESS LANDED, EXT res=ARMED, 62 SLOT ok and no ABORTED.
# Legacy falcgen form (SWITCH + wit= fields) is recognised for old logs.
# An ABORTED run is a completed (negative) experiment, not a pass of the arm.
$saBeg = [regex]::Matches($text, '(?m)^SWIFFARM BEGIN arm6[23] ')
if ($saBeg.Count -eq 0) {
    Note "нет SWIFFARM - SW-IFF arm в этой сборке выключен"
} else {
    $saSlot   = [regex]::Matches($text, '(?m)^SWIFFARM SLOT i=\d+ slot=\d+ ok=1 (wit|swf)=0x[0-9a-fA-F]{8}')
    $saWit    = [regex]::Matches($text, '(?m)^SWIFFARM WITNESS wit=0x[0-9a-fA-F]{8} res=LANDED\s*$')
    $saExt    = [regex]::Matches($text, '(?m)^SWIFFARM EXT iff_rb=0x023F01C[78] res=ARMED\s*$')
    $saSwitch = [regex]::Matches($text, '(?m)^SWIFFARM SWITCH iff_rb=0x023F01C8 wit=0x[0-9a-fA-F]{8} res=ARMED\s*$')
    $saArmed  = [regex]::Matches($text, '(?m)^SWIFFARM ARMED slots=(62|63)\s*$')
    $saAbort  = [regex]::Matches($text, '(?m)^SWIFFARM ABORTED ')
    $saWitAny = [regex]::Matches($text, '(?m)^SWIFFARM WITNESS wit=0x[0-9a-fA-F]{8} res=(LANDED|DROPPED)\s*$')
    $saNewOk  = ($saArmed.Count -eq 1 -and $saWitAny.Count -eq 1 -and $saExt.Count -eq 1 -and ($saSlot.Count -eq 62 -or $saSlot.Count -eq 63) -and $saAbort.Count -eq 0)
    $saOldOk  = ($saArmed.Count -eq 1 -and $saSwitch.Count -eq 1 -and $saSlot.Count -eq 62 -and $saAbort.Count -eq 0)
    if ($saBeg.Count -eq 1 -and ($saNewOk -or $saOldOk)) {
        Ok ("SWIFFARM: " + $saSlot.Count + " слотов записано, окно расширено (ARMED); replay - на финальном FLR")
    } elseif ($saAbort.Count -eq 1 -and $saArmed.Count -eq 0) {
        Ok ("SWIFFARM: arm прерван штатно (ABORTED после " + $saSlot.Count + " слотов)")
    } else {
        Bad ("SWIFFARM: неоднозначный исход (begin=" + $saBeg.Count + " slots=" + $saSlot.Count +
             " wit=" + $saWit.Count + " ext=" + $saExt.Count + " switch=" + $saSwitch.Count +
             " armed=" + $saArmed.Count + " aborted=" + $saAbort.Count + ")")
    }
}

# --- 9d6. SW-IFF interleaved test v2 (SM48 Phase 4) -------------------------
$sw2Beg = [regex]::Matches($text, '(?m)^SWIFF2 BEGIN interleave ')
if ($sw2Beg.Count -eq 0) {
    Note "нет SWIFF2 - SW-IFF interleaved тест в этой сборке выключен"
} else {
    $sw2SlotOld = [regex]::Matches($text, '(?m)^SWIFF2 SLOT slot=514 want=0x([0-9a-fA-F]{8}) got=0x([0-9a-fA-F]{8}) got575=0x[0-9a-fA-F]{8} iff_rb=0x[0-9a-fA-F]{8} addr_rb=0x[0-9a-fA-F]{8}/0x[0-9a-fA-F]{8} swf_rb=0x[0-9a-fA-F]{8} res=(LANDED|DROPPED)\s*$')
    $sw2SlotNew = [regex]::Matches($text, '(?m)^SWIFF2 SLOT slot=514 want=0x0820043d got=0x([0-9a-fA-F]{8}) iff_rb=0x[0-9a-fA-F]{8} swf_rb=0x[0-9a-fA-F]{8} res=REPLAY\s*$')
    $sw2Res  = [regex]::Matches($text, '(?m)^SWIFF2 RESTORE iff_rb=0x[0-9a-fA-F]{8} ok=1\s*$')
    $sw2Rep  = [regex]::Matches($text, '(?m)^SWIFF2 REPLAY window=514-515 final-flr\s*$')
    $sw2Ref  = [regex]::Matches($text, '(?m)^SWIFF2 REFUSED precondition ')
    $sw2Done = ($sw2SlotOld.Count -eq 1 -and $sw2Res.Count -eq 1) -or ($sw2SlotNew.Count -eq 1 -and $sw2Rep.Count -eq 1)
    if ($sw2Beg.Count -eq 1 -and $sw2Done -and $sw2Ref.Count -eq 0) {
        Ok "SWIFF2: interleaved swwr выполнен (см. тело лога; replay-вердикт - EN_SW в Windows)"
    } elseif ($sw2Beg.Count -eq 1 -and $sw2Ref.Count -eq 1 -and $sw2SlotOld.Count -eq 0 -and $sw2SlotNew.Count -eq 0) {
        Ok "SWIFF2: interlock отказал (REFUSED)"
    } else {
        Bad ("SWIFF2: неоднозначный исход (begin=" + $sw2Beg.Count + " slotOld=" + $sw2SlotOld.Count +
             " slotNew=" + $sw2SlotNew.Count + " restore=" + $sw2Res.Count + " replay=" + $sw2Rep.Count + " refused=" + $sw2Ref.Count + ")")
    }
}

# --- 9e. read-only ReBAR/XVE/bridge census --------------------------------
$rbBegin = [regex]::Matches($text, '(?m)^RBPROBE BEGIN format=1 read-only ')
if ($rbBegin.Count -eq 0) {
    Note "нет RBPROBE - read-only ReBAR probe в этой сборке выключен"
} else {
    $rbEnd = [regex]::Matches($text, '(?m)^RBPROBE END read-only\s*$')
    $rbState = [regex]::Matches($text, '(?m)^RBPROBE STATE ')
    $rbBridge = [regex]::Matches($text, '(?m)^RBPROBE BRIDGE ')
    $rbAperture = [regex]::Matches($text, '(?m)^RBPROBE APERTURE ')
    $rbVerdict = [regex]::Matches($text, '(?m)^RBPROBE VERDICT [^\r\n]+\r?$')
    if ($rbBegin.Count -eq 1 -and $rbEnd.Count -eq 1 -and
        $rbState.Count -ge 3 -and $rbBridge.Count -eq 1 -and
        $rbAperture.Count -ge 2 -and $rbVerdict.Count -eq 1) {
        Ok ("RBPROBE: полный read-only снимок, verdict='" + $rbVerdict[0].Value.TrimEnd() + "'")
    } else {
        Bad ("RBPROBE: неполный снимок (begin=" + $rbBegin.Count +
             " end=" + $rbEnd.Count + " state=" + $rbState.Count +
             " bridge=" + $rbBridge.Count + " aperture=" + $rbAperture.Count +
             " verdict=" + $rbVerdict.Count + ")")
    }
}

# --- 9f. media-disable shadow probe (MEDIA_PROBE) -------------------------
$mpBeg = [regex]::Matches($text, '(?m)^MEDIAPROBE BEGIN v67-write ')
if ($mpBeg.Count -eq 0) {
    Note "нет MEDIAPROBE - media-disable shadow probe в этой сборке выключен"
} else {
    $mpGates = [regex]::Matches($text, '(?m)^MEDIAPROBE GATES ')
    $mpV67 = [regex]::Matches($text, '(?m)^MEDIAPROBE V67WR (NVENC|NVDEC) addr=0x[0-9a-fA-F]{8} rb=0x[0-9a-fA-F]{8} status=0x[0-9a-fA-F]{8} res=(CLEARED|UNCHANGED)\s*$')
    $mpRef = [regex]::Matches($text, '(?m)^MEDIAPROBE REFUSED precondition ')
    if ($mpBeg.Count -eq 1 -and $mpGates.Count -eq 1 -and
        ($mpV67.Count -eq 2 -or ($mpRef.Count -eq 1 -and $mpV67.Count -eq 0))) {
        if ($mpV67.Count -eq 2) {
            Ok ("MEDIAPROBE: оба поля записаны V67 (" + $mpV67.Count + " строк V67WR)")
        } else {
            Ok "MEDIAPROBE: interlock отказал (REFUSED)"
        }
    } else {
        Bad ("MEDIAPROBE: неоднозначный исход (begin=" + $mpBeg.Count +
             " gates=" + $mpGates.Count + " v67=" + $mpV67.Count +
             " refused=" + $mpRef.Count + ")")
    }
}

# --- 10. время прогона -----------------------------------------------------
$last = [regex]::Matches($text, 'TIME  t=(\d+)ms')
if ($last.Count -gt 0) { Note ("счётчик прогона: " + $last[$last.Count-1].Groups[1].Value + " мс") }

Write-Host ""
if ($fails.Count -eq 0) {
    Write-Host "ПРИЁМКА ПРОГОНА ПРОЙДЕНА. Рендер жив, compute жив." -ForegroundColor Green
    Write-Host "Теперь можно записывать прогон в out/BUILDS.md как VERIFIED." -ForegroundColor Green
    exit 0
} else {
    Write-Host ("ПРИЁМКА ПРОГОНА НЕ ПРОЙДЕНА: " + $fails.Count + " пунктов") -ForegroundColor Red
    foreach ($f in $fails) { Write-Host ("  - " + $f) -ForegroundColor Red }
    Write-Host ""
    Write-Host "Прогон всё равно коммитится - как ОТВЕРГНУТЫЙ, с разбором." -ForegroundColor Yellow
    Write-Host "Не прошивать и не помечать VERIFIED." -ForegroundColor Yellow
    exit 1
}
