#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# build.sh — build the CMP 70HX unlock EFI loader from unlock_v2.c (gnu-efi)
#
# Usage:
#   BLOBS=/path/to/blobs bash build.sh
#
# ONE TARGET, ONE OUTPUT. The tree builds exactly one binary, unlock_v3r.efi,
# which is simultaneously the loader you flash and the rollback you flash to go
# back. There is deliberately no second variant.
#
# The compute-only release build (unlock_v3n, 3D disabled) was retired
# 2026-10-01. Reason: it sat in out/ next to the working build under a name that
# read like "the current release", and the flash instructions were followed
# literally once — which put the card back to zero in games while compute kept
# working, so nothing looked broken. A rollback that is a *degraded* build is
# worse than no rollback: do not reintroduce a parallel compute-only target.
#
# Reproducibility, which is what makes this binary the rollback:
#
#   ПРЕДЫДУЩИЙ отпечаток (состояние ДО v3.16, до сих пор действителен):
#     unlock_v3r.efi  md5 DEE0BAAB1B7C222399C091EAD15D071B  657408 bytes
#   Verified on hardware 2026-09-30, and again after a reboot run on 2026-10-01
#   (G2GFX ... GFX_SPEED_SELECT=0x00000004 ***ВСТАЛ***, END marker in the log).
#   That md5 is pinned by git tag rollback-2026-10-01. If a rebuild stops
#   matching it, a string or a helper leaked in outside an #ifdef — see
#   BUILDING.md §6.0.
#
#   НОВЫЙ отпечаток НЕ ВПИСАН СЮДА НАМЕРЕННО. Код тронут, значит md5
#   изменился. Вписать новое значение можно только ПОСЛЕ успешного
#   прогона на железе: отпечаток, который не совпадает с фактической
#   сборкой, хуже отсутствующего — он создаёт видимость проверки. До
#   этого момента out/flash-build.ps1 обязан ругаться (-AllowNewBuild).
#   Обновлено 2026-10-04: v3.40 (2 маски рендера) проверен на железе дважды,
#   8 470 и 8 451 мс, поэтому 2abf59a0 внесён в список проверенных выше.
#
#   ИСТОРИЯ v3.16, КОТОРУЮ НУЖНО ЗНАТЬ ПЕРЕД СЛЕДУЮЩЕЙ ПРАВКОЙ.
#   Первая версия оптимизации по скорости была основана на разборе,
#   где время делилось по статическому чтению кода: «74 % на
#   gsp_dma_wait_not_full, 15 % на слепые 2 с, 7 % на слепую паузу 1 с».
#   Прогон на реальной карте это опроверг: вышло 4:53 вместо обещанных
#   40-60 с, И разблокировка сломалась (маски 5 из 25 вместо 24 из 25,
#   WPR2 защёлкнулся 8 раз вместо 24, dbg=0x007E0009 вместо 0x00000000).
#
#   Причина одна: стоимость MMIO-чтения в том разборе была ПРИКИДКОЙ
#   (~8 мкс), а не измерением. Реально — единицы микросекунд. На этой
#   неверной оценке стояло всё решение, и из неё же выросли три правки,
#   которые и сломали результат:
#     * выход по «регистры не меняются» в ожидании скраба IMEM и
#       RESET_READY — там тишина означает «работа идёт», а не «готово»,
#       и DMA уходила в ещё затираемую память;
#     * ожидание HALT по «CPUCTL != STARTCPU» — запись posted, чтение
#       сразу после неё отдаёт старое значение, выход срабатывал через
#       0-2 мкс вместо 200 мс;
#     * признак «BAR0 отображён» никогда не становился истинным.
#   Все три откатаны. Подробно — PLAN-SPEED.md (часть II, ретроспектива v3.16).
#
#   ПРАВИЛО НА БУДУЩЕЕ: сначала измерить (строки CLOCK/SCRUB/FWL/TIME в
#   логе), потом решать. Не прикидывать стоимость доступа.
#
#   ЧТО ПРОВЕРИТЬ НА ЖЕЛЕЗЕ (одним прогоном; полные строки в
#   PLAN-SPEED.md (часть II, ретроспектива v3.16)). По убыванию важности:
#     1) результат разблокировки не изменился:
#          G2RMS ... TOTAL: XVE window open 24 of 25
#          END   ss0=0x88888888 ss1=0x00000008 PLM=0xFFFFFFFF
#        Ориентир — прогон 2026-10-01.
#     2) `WPR2 ESTABLISHED` — должно быть 24 раза (в сломанной сборке
#        было 8). И нигде не должно встречаться dbg=0x007E0009.
#     3) `SCRUB  ...` — сколько на самом деле стоит скраб после ресета.
#        Этих данных раньше не было, и они определяют, есть ли запас.
#     4) `CLOCK tsc=... BAR0 read=...ns` — строка обязана содержать цену
#        чтения. Если на ВТОРОМ вызове написано «BAR0 not mapped yet»,
#        измерение снова сломано.
#     5) `G2RMK ... became ... (polls=N)`: если хоть одна маска встала
#        с polls > 0, запись ROP асинхронна и сокращённых 100 попыток
#        ей мало — вернуть FX_MASK_POLL_TRIES = 400.
#     6) время прогона: ожидается около 1:50 (факт 2026-10-02). Если
#        выросло — смотреть `TIME   === phase accounting ===` в конце
#        лога: там разложение по фазам.
set -e

WORK="$(cd "$(dirname "$0")" && pwd)"
cd "$WORK"
BLOBS="${BLOBS:-$WORK/blobs}"

# ---- target profile: chip, FB size and the matching FWSEC blob -------------
# The FWSEC ucode is per-die (extracted from that die's VBIOS), so the profile
# and the blob go together. See the TARGET PROFILE block in unlock_v2.c.
# CMP 90HX / GA102 is no longer a build target. The port is 70HX-only, and the
# 10 GB card must never be driven with this 8 GB profile — the alt device ID
# still open to it is a known latent hazard, tracked in KNOWN-ISSUES.
DEF="-DTARGET_CMP70HX"
FWSEC="fwsec_ga104"          # extracted from a GA104 VBIOS
export DEF FWSEC

echo "=== NVIDIA CMP unlock EFI build — target: CMP 70HX / GA104 / 8 GB ==="

# ---- required firmware/payload blobs (NOT in git — see BUILDING.md) ----
for f in \
    v67_payload.bin \
    booter_ucode_dbg_patched.bin \
    booter_ucode_prod_patched.bin \
    gsp_rm_boot_dbg.bin \
    ${FWSEC}.bin ${FWSEC}_sig.bin \
    sec2_ucode_vbios_49_patched.bin sec2_ucode_vbios_89_patched.bin
do
    [ -f "$BLOBS/$f" ] || { echo "ERROR: $BLOBS/$f not found — see BUILDING.md"; exit 1; }
done
# objcopy encodes the input FILE PATH into generated symbol names, so blobs
# must be embedded under their bare names — copy them next to the script.
cp -f "$BLOBS"/*.bin .

EFI_INC=/usr/include/efi
EFI_LIB=/usr/lib

# objcopy embeds a blob as an object file; auto-generated symbols are named
# after the input FILE NAME (path included!), e.g. foo/bar.bin becomes
# _binary_foo_bar_bin_start. Embed under the BARE name and derive the symbol
# stem mechanically, then VERIFY the target symbol actually appeared —
# with -shared a silent mismatch would leave the reference unresolved and
# produce a broken .efi instead of a link error.
embed() { # embed <bare-file-name-in-cwd> <target-sym>
    local f="$1" tgt="$2"
    local base="${f//./_}"   # v67_payload.bin -> _binary_v67_payload_bin_*
    objcopy --input-target binary --output-target elf64-x86-64 \
        --binary-architecture i386:x86-64 \
        --redefine-sym "_binary_${base}_start=${tgt}" \
        --redefine-sym "_binary_${base}_end=${tgt}_end" \
        --redefine-sym "_binary_${base}_size=${tgt}_size" \
        "$f" "${tgt}.o"
    nm "${tgt}.o" | grep -q " ${tgt}$" || {
        echo "ERROR: symbol $tgt missing in ${tgt}.o"; exit 1;
    }
}
embed "v67_payload.bin"                  v67_payload_bin
embed "booter_ucode_dbg_patched.bin"     booter_ucode_dbg
embed "booter_ucode_prod_patched.bin"    booter_ucode_prod
embed "gsp_rm_boot_dbg.bin"              gsp_rm_boot_dbg
embed "${FWSEC}.bin"                     fwsec_ga104_bin
embed "${FWSEC}_sig.bin"                 fwsec_ga104_sig
# Три версии подписи FWSEC из VBIOS самой карты: подпись НЕ считается по
# образу (у GA102 и GA104 она байт-в-байт одинакова), а версионируется по
# fuse-ревизии. Приложение перебирает их по очереди (v2.106).
embed "fwsec_ga104_prod_sig0.bin"        fwsec_ga104_prod_sig0
embed "fwsec_ga104_prod_sig1.bin"        fwsec_ga104_prod_sig1
embed "fwsec_ga104_prod_sig2.bin"        fwsec_ga104_prod_sig2
embed "sec2_ucode_vbios_49_patched.bin"  sec2_ucode_vbios_49
embed "sec2_ucode_vbios_89_patched.bin"  sec2_ucode_vbios_89
OBJECTS="v67_payload_bin.o booter_ucode_dbg.o booter_ucode_prod.o \
gsp_rm_boot_dbg.o fwsec_ga104_bin.o fwsec_ga104_sig.o \
fwsec_ga104_prod_sig0.o fwsec_ga104_prod_sig1.o fwsec_ga104_prod_sig2.o \
sec2_ucode_vbios_49.o sec2_ucode_vbios_89.o"

# build_one <output-base> <extra -D flags...>
# Flags are load-bearing: they decide which phases exist in the binary.
build_one() {
    local out="$1"; shift
    local name="L\"${FWSEC}.bin\""
    gcc -c -fno-stack-protector -fpic -fshort-wchar -mno-red-zone -O2 \
        -I "$EFI_INC" -I "$EFI_INC/x86_64" \
        -DEFI_FUNCTION_WRAPPER "$DEF" -DFWSEC_BLOB_NAME="$name" "$@" \
        -o "$out.o" unlock_v2.c
    ld -shared -Bsymbolic -L "$EFI_LIB" -T "$EFI_LIB/elf_x86_64_efi.lds" \
        "$EFI_LIB/crt0-efi-x86_64.o" \
        "$out.o" $OBJECTS \
        -lgnuefi -lefi -o "$out.so"
# objcopy needs the INPUT format spelled out on binutils >= 2.40: without -I it
# guesses from its own defaults and bails with "file format not recognized" on
# a stripped ELF shared object. Use -O (not the long --target= form) for the
# output: with -j between them the long form mis-parses the same way.
    SO="$out.so"
    EFI="$out.efi"
    objcopy -I elf64-x86-64 -O elf64-x86-64 --remove-section=.note* --remove-section=.eh_frame* \
       --strip-all "$SO" "${SO}.tmp"
# Section list is spelled out, NOT globbed. Two traps:
#  * .rodata is not optional — gcc puts every L"..." Print() literal there.
#    Drop it and the app still runs but prints nothing at all: no version
#    banner, no WPR2/PLM/SS0 values. Exactly the output you need to tell a
#    70HX from a 90HX and to read the FWSEC poll results off the screen.
#  * do NOT glob .rel* / .rela*: that also matches .rela.plt, whose 9-char
#    name does not fit a PE section header, so objcopy emits a bogus "/4"
#    string-table reference. Name the sections explicitly instead.
    objcopy -I elf64-x86-64 \
        -j .text -j .sdata -j .data -j .rodata \
        -j .dynamic -j .dynsym -j .reloc -j .rela \
        -O pei-x86-64 --subsystem=10 --image-base=0 \
        "${SO}.tmp" "$EFI"
    rm -f "${SO}.tmp"
    echo "[*] Built: $out.efi ($(stat -c%s "$out.efi") bytes)"
}

# ---- единственная сборка ----------------------------------------------------
# Все варианты, кроме этого, удалены 2026-10-01. Их история — в git: история
# ступеней (dev-ветка, QEMU-стенд, plan-B endgame, релизы v3/v3f/v3n и
# промежуточная v3g) восстанавливается из коммитов и раздела PORT-STATUS §1.
# Хронология нужна для понимания, почему выбран именно этот набор флагов, но
# сами бинарники не нужны: ни один из них не является точкой возврата.
#
# РАБОЧАЯ СБОРКА (состояние исходников на v3.15). Именно она в проекте даёт и
# compute-анлок (x11,25 по pp512), и игровую разблокировку (Cyberpunk 2077,
# 50 fps / 135 Вт при GFX_SPEED_SELECT=0x4). ЭТО ТО, ЧТО ПРОШИВАЕТСЯ НА ФЛЕШКУ.
#
#   -DRENDER_MASKS     открывает маски, запирающие GFX_SPEED_SELECT, через
#                      параметризованный V67-ROP (адрес/значение берутся из
#                      v67Phys+0xf960/+0xf948 — payload менять не нужно), и
#                      записывает сам селектор. Без этого флага сборка
#                      compute-only и в играх даёт ноль.
#   -DCHIP_SIZE_SCAN=1 сканирует BAR0 на признак размера кристалла
#                      (v3.15, только чтение).
#
# Селекторы и фикс Code 43 обычного хвоста не трогаем, g_gen2Fire не
# выставляется (Gen2 выключен рубильником, см. PORT-STATUS §3a).
#
# Проверено на железе дважды: 2026-09-30 и прогон после перезагрузки
# 2026-10-01. md5 DEE0BAAB1B7C222399C091EAD15D071B, 657408 байт.
# Подробности — PORT-STATUS §1t, §1u, §9.
#
# ЭТА СБОРКА — ОДНОВРЕМЕННО И РАБОЧАЯ, И ОТКАТ. Отдельной откатной сборки
# больше нет: прошивается и запасной вариант — один и тот же файл. Откат
# держится не «замороженным бинарником», а воспроизводимостью от исходников
# на теге rollback-2026-10-01:
#
#     git checkout rollback-2026-10-01 && bash build.sh   ->  DEE0BAAB…
#
# Пока пересборка даёт этот md5 — откат существует. Перестала давать — код
# ушёл от известного-good состояния, и возвращаться некуда, пока тег не
# передвинут осознанно. Механизм проверки — BUILDING.md §6.0 и out/flash-build.ps1.
build_one unlock_v3r          -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS -DCHIP_SIZE_SCAN=1

# Read-only GA104 floorsweep/topology census.  This is intentionally absent
# from the ordinary release build so unlock_v3r.efi remains the byte-for-byte
# rollback target.  It adds logging only; no new MMIO write is compiled in.
#
#   GR_TOPOLOGY=1 BLOBS=/path/to/blobs bash build.sh
if [ "${GR_TOPOLOGY:-0}" = "1" ]; then
    build_one unlock_grtopo    -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                               -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                               -DCHIP_SIZE_SCAN=1 -DFX_DIAG_GR_TOPOLOGY=1
fi

# Read-only fuse-row dump (SM48 Phase 4 prep): CMD_READ only, two passes
# with in-loader verify.  Absent from the release build.
#
#   FUSEROWS=1 BLOBS=/path/to/blobs bash build.sh
if [ "${FUSEROWS:-0}" = "1" ]; then
    build_one unlock_fuserows  -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                               -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                               -DCHIP_SIZE_SCAN=1 -DFX_DIAG_GR_TOPOLOGY=1 \
                               -DFX_DIAG_FUSEROWS=1
fi

# SW-IFF host-path test (SM48 Phase 4 prep): one overlay slot write and
# readback, window restored before the final FLR.  No replay happens.
#
#   SWIFFTEST=1 BLOBS=/path/to/blobs bash build.sh
if [ "${SWIFFTEST:-0}" = "1" ]; then
    build_one unlock_swifftest -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                               -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                               -DCHIP_SIZE_SCAN=1 -DFX_DIAG_GR_TOPOLOGY=1 \
                               -DSM48_SWIFFTEST=1
fi

# SW-IFF arm (SM48 Phase 4): 62 overlay slots interleaved via the
# loader's own bendy2 payload (prepatched shot#1 + noflr shot#2 per
# slot).  The earlier falcgen-template variant is retired: ga102 chains
# do not fire on this GA104 booter (arm-r0, witness=0).
#
#   SWIFFARM=1 BLOBS=/path/to/blobs bash build.sh
if [ "${SWIFFARM:-0}" = "1" ]; then
    build_one unlock_swiffarm -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                               -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                               -DCHIP_SIZE_SCAN=1 -DFX_DIAG_GR_TOPOLOGY=1 \
                               -DSM48_SWIFFARM=1
fi

# SW-IFF interleaved test v2 (SM48 Phase 4): bendy2 V67 shot writes
# FUSEWDATA, host commits the overlay slot.  No falcgen blobs needed.
#
#   SWIFF2=1 BLOBS=/path/to/blobs bash build.sh
if [ "${SWIFF2:-0}" = "1" ]; then
    build_one unlock_swiff2    -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                               -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                               -DCHIP_SIZE_SCAN=1 -DFX_DIAG_GR_TOPOLOGY=1 \
                               -DSM48_SWIFF2=1
fi

# SM48 Phase 2 volatile probe: one host-MMIO shadow write (GPC2.TPC0)
# bracketed by the read-only census snapshots.  Absent from the release
# build; writes no fuse rows.  See docs/SM48-RESEARCH.md Phase 2.
#
#   SM48_PROBE=1 BLOBS=/path/to/blobs bash build.sh
if [ "${SM48_PROBE:-0}" = "1" ]; then
    build_one unlock_sm48probe -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                               -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                               -DCHIP_SIZE_SCAN=1 -DFX_DIAG_GR_TOPOLOGY=1 \
                               -DSM48_PROBE=1
fi

# MEDIA_PROBE=1 - volatile V67 clear probe for GA104 media-disable shadows
# (OPT_NVDEC_DISABLE/OPT_NVENC_DISABLE), modelled on xrip PR #82/#83.
# Same placement/flags as SM48_PROBE above; see media_probe_shadows().
if [ "${MEDIA_PROBE:-0}" = "1" ]; then
    build_one unlock_mediaprobe -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                                -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                                -DCHIP_SIZE_SCAN=1 -DFX_DIAG_GR_TOPOLOGY=1 \
                                -DMEDIA_PROBE=1
fi

# Read-only GA104 Resizable BAR/XVE/bridge aperture census. The ordinary
# release target above is still built first and receives neither this code nor
# its RBPROBE strings.
#
#   REBAR_PROBE=1 BLOBS=/path/to/blobs bash build.sh
if [ "${REBAR_PROBE:-0}" = "1" ]; then
    build_one unlock_rebar_probe -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                                 -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                                 -DCHIP_SIZE_SCAN=1 -DREBAR_PROBE=1
fi

# FULL_PROBE=1 - next-boot research combination, NOT a release target:
# the pending MEDIA_PROBE experiment plus the opt-in Quadro feature-tier
# override and the read-only ReBAR/XVE/bridge census.  Keeps the exact
# MEDIA_PROBE code path from the MEDIA_PROBE=1 target unchanged (the extra
# defines are independent #if blocks); see docs/FULL-UNLOCK-RESEARCH-2026-12-31.md.
#
#   FULL_PROBE=1 BLOBS=/path/to/blobs bash build.sh
if [ "${FULL_PROBE:-0}" = "1" ]; then
    build_one unlock_fullprobe -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                               -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                               -DCHIP_SIZE_SCAN=1 -DFX_DIAG_GR_TOPOLOGY=1 \
                               -DMEDIA_PROBE=1 -DFX_QUADRO_OVR=1 \
                               -DREBAR_PROBE=1
fi

# A write-capable target is intentionally unavailable until a complete CMP
# 70HX RBPROBE log demonstrates the GA104 capability layout and a safe 8-GiB
# host aperture. Do not turn this into an alias for -DREBAR_EXPERIMENT.
if [ "${REBAR_EXPERIMENT:-0}" = "1" ]; then
    echo "ERROR: REBAR_EXPERIMENT is blocked pending a recorded CMP 70HX RBPROBE PASS" >&2
    exit 2
fi

# ---- ОПЦИОНАЛЬНАЯ МАТРИЦА (по умолчанию выключена, 2026-10-06) --------------
if [ -n "$RENDER_MATRIX" ]; then
#
# Ничего из перечисленного не меняет релизную сборку выше: блок выполняется
# только при RENDER_MATRIX=1 в окружении. Нужен для трёх экспериментов из
# docs/RENDER-LIMITS.md, у каждого из которых ровно один измеряемый вопрос и
# ровно один критерий.
#
#   RENDER_MATRIX=1 bash build.sh
#
# ВНИМАНИЕ О ТРАКТОВКЕ: каждый бинарь здесь - НЕ откат. Откат остаётся за
# unlock_v3r и за тегом rollback-*. Экспериментальные сборки делаются ради
# одной прошивки флешки и одного замера; класть их в out/ не нужно.
#
# E3 - binselector GFX_SPEED_SELECT. Поле трёхбитное. Измеренная лестница
#      (Cyberpunk, High, без лучей, тот же пресет):
#         0x2 ->  9 fps    0x4 -> 50 fps / 135 Вт   (единственный рабочий пик)
#         0x5 -> 26 fps    0x6 -> 16 fps    0x7 ->  9 fps
#      Проверено 6 значений из 8. Не проверены только 0x1 и 0x3.
#      0x6 ОПРОВЕРГНУТ как «более высокий бин»: выше 0x4 отклик падает
#      монотонно, пик единственный и лежит на 0x4.
for V in 0x1 0x3 0x6; do
    build_one "gfxsel_$V"      -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                                  -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                                  -DCHIP_SIZE_SCAN=1 -DGFX_SPEED_SEL_VALUE=$V
done

# E1 - положительный контроль над GspFwWprMeta.fbSize. Намеренно ЗАНИЖАЕМ
#      размер кадра вдвое: если totalGlobalMem в Windows последует за полем,
#      поле управляет тем, что видит драйвер, и рычаг "управлять чипом до
#      BAR0" жив. Если нет - класс гипотез закрыт.
build_one wprfb_4g            -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DWPR_META_FB_SIZE=0x100000000

# E2 - обратный тест на байт flags: снимаем GSP_FW_FLAGS_CLOCK_BOOST. Часы
#      падают -> поле живое, вопрос "можно ли им управлять" открыт. Часы те
#      же -> поле мертво, класс закрыт.
build_one wprflags_0           -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DWPR_META_FLAGS=0x0

# E4 (2026-10-08) - A1 + A3 из docs/POWER-SEARCH-LIST.md, ОДИН прогон флешки.
#
#   A3: перепроверка блока OPTB 0x8200D0..0x8200F4. Вычеркнут как «валит
#       гостя в ресет» ДО того, как в v3.40 нашли баг гарда «ботер#1
#       срабатывает только на первой записи». Тот же класс молчаливого
#       отказа стоил 7 масок рендера, поэтому вердикт перепроверяется.
#   A1: страница физов 0x820Cxx, где CHIP_SCAN находит пять регистров = 48
#       (полное число SM у GA104). Ни один не записывался. Рядом по
#       официальному заголовку NVIDIA лежит NV_FUSE_STATUS_OPT_DISPLAY
#       (0x820C04), то есть это фича-фузы.
#
# Фазы внутри идут строго по возрастанию риска, и фаза 0 (только чтение,
# полный дамп страницы) идёт ПЕРВОЙ: даже жёсткое зависание в фазе 1
# оставит дамп в логе на флешке. Подробности - в комментарии
# FUSE_TABLE_PROBE в unlock_v2.c.
build_one fusetab             -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DFUSE_TABLE_PROBE

# E5 (2026-10-08) - уровень 2 по итогам прогона fusetab. Тот же блок плюс
# FUSE_NB. Четыре добавления, каждое отвечает на конкретный вопрос:
#
#   NB0 - дамп страницы физов 0x823800..0x823B0F. Первый прогон её не
#         смотрел, а там лежат и загадка A2 («стоковый 0x3» физически по
#         адресу 0x823834, мы пишем в 0x823830), и вопрос A4
#         (FEAT_READOUT_0 против 3090 = 0x233 расходятся биты 8 И 9).
#   NB1 - «8 of 10» при десяти индивидуальных OPEN: печатаем адреса тех,
#         кто не удержался, и пробуем второй проход (прецедент
#         KNOWN-ISSUES #10).
#   NB2 - контроль writability на ЖИВОМ регистре 0x820C08 (15->14->15).
#         Прежний контроль стоял на 0x820C04, который документирован R-I4R,
#         то есть вывод из него был неверен.
#   NB3 (A2) - одно возмущение 0x823834: 3 -> 4 -> 3. Значение 4 выбрано
#         потому, что ровно его мы доказано пишем в 0x823830, и оно
#         ОТЛИЧАЕТСЯ от стокового 3, то есть запись различима.
#
# Фаза 0 остаётся ПЕРВОЙ и только на чтении, поэтому даже зависание в NB1
# не отнимает дамп ни 0x820Cxx, ни 0x8238xx.
build_one fusetab2            -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DFUSE_TABLE_PROBE -DFUSE_NB

# E-A (2026-10-09) - гейт XP3G привилегированным писателем V67. ОДИН вопрос,
# закрываемый ОДНИМ прогоном: откроет ли V67 гейт 0x8E1B0 в точный 0xFFFFFFFF,
# который с хоста не открывается ни одной записью из 36 (PORT-STATUS 1r).
#
# Не повторяет 1q/1r: там били mmio_write32 С ХОСТА, а маска и есть защита от
# такой записи. V67 - другой, привилегированный писатель, и интерфейс блоба
# проекту уже известен (pv=payload+0xf948 -> значение, pa=payload+0x960 ->
# адрес). Реверс блоба не нужен, меняется только адрес.
#
# Три фазы строго по возрастанию риска, как требует правило проекта:
#   фаза 0 - ТОЛЬКО ЧТЕНИЕ (дамп гейта и семейства), всегда оставляет след;
#   фаза 1 - ЦЕЛЬ 0x8E1B0 <- 0xFFFFFFFF (решающий выстрел);
#   фаза 2 - КОНТРОЛЬ 0x8E1B4 <- 0xFFFFFFFF, тот же код, свой FLR-цикл.
# Контроль обязателен: без него отрицательный результат фазы 1 не отличает
# "гейт особенный" от "механизм не выстрелил" (FINAL-SUMMARY 4 - три самые
# дорогие ошибки проекта были именно такого рода).
#
# Живой линк блок НЕ трогает: ни кика 0x8872C, ни TLS, ни ретрейна, ни записей
# политики PCIe. Только снятие защиты с записи, ни одного функционального бита.
# Цена - два полных ботер-цикла, ~2,5 с прогона.
#
# Приёмка - строки в логе, читается out\pull-log.ps1:
#   XGATE phase0: gate 0x0008e1b0=0x...
#   XGATE phase1: target 0x0008e1b0 <- 0xffffffff gave 0x... OPEN|NOT OPEN
#   XGATE phase2: control 0x0008e1b4 <- 0xffffffff gave 0x... OPEN|NOT OPEN
#   XGATE VERDICT: OPEN | GATE-ONLY-LOCKED | INCONCLUSIVE
# Разбор всех трёх исходов - docs/70HX-XP3G-GATE-V67.md.
build_one xgate               -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67

# E-B (2026-10-09) - заливается ли policy set, когда гейт открыт. Продолжение
# E-A, вопрос который 1q назвал ДО всяких экспериментов: при закрытом гейте из
# семи полей вставало шесть, и проваливалось ровно одно - XP3G_OVR0 (0x8E110).
#
# Собирает ВМЕСТЕ с E-A: без открытого гейта E-B бессмыслен, и блок сам это
# проверяет и пишет XGPOL VERDICT: SKIPPED, а не молчит.
#
# ПОЧЕМУ ПОЛИТИКА ПИШЕТСЯ С ХОСТА, а НЕ ЧЕРЕЗ V67. Вопрос не "можно ли записать
# поле", а "снимает ли ОТКРЫТИЙ ГЕЙТ защиту с хостовой записи". Писать policy
# тоже через V67 - тавтология: привилегированный писатель пишет куда угодно, и
# результат ничего не скажет о гейте. Все семь полей - обычный mmio_write32.
#
# ЗАЩИТА ОТ ТАВТОЛОГИИ. Поле, у которого цель совпала с "до", доказывает
# ничего: запись ничего не меняет и readback совпадает по построению. Такие
# помечаются NOOP и в счёт пройденных не идут (FINAL-SUMMARY 4, ошибка N1).
#
# Живой линк не трогаем: ни кика 0x8872C, ни TLS, ни ретрейна. LnkSta читается
# до и после как контроль, что линок остался Gen1.
#
# Приёмка - строки в логе:
#   XGPOL precondition: XP3G gate 0x0008e1b0 = 0x... OPEN
#   XGPOL XP3G_OVR0 0x0008e110 before=0x... want=0x... CHANGE
#   XGPOL XP3G_OVR0 0x0008e110 wrote 0x... got 0x... STUCK|DROPPED
#   XGPOL summary: N of M changed fields stuck (K NOOP not counted)
#   XGPOL VERDICT: POLICY-OK | POLICY-PARTIAL | NO-CHANGE
# Разбор - docs/70HX-XP3G-GATE-V67.md раздел 5.
build_one xgate2              -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY

# E-C (2026-10-09) - ЕДИНСТВЕННЫЙ шаг, который трогает ЖИВОЙ ЛИНОК.
# Кик LTSSM + TLS на обоих концах через PCI config + ретрейн. Собирает
# E-A + E-B + E-C.
#
# ПОРЯДОК (из xrip, порядок значим):
#   0. Предусловие по ФАКТУ: гейт открыт И policy set стоит на цели. Не
#      выполнено - линок не трогаем вообще, печатаем SKIPPED.
#   1. TLS = 2 (5 GT/s) на GPU через PCI config cap+0x30, readback.
#   2. TLS = 2 на АПСТРИМ-БРИДЖЕ, readback. Без него ретрейн не даст Gen2.
#   3. Кик LTSSM BAR0 0x8872C = 6 ПОСЛЕДНИМ из записей (adoption kick).
#   4. Retrain Link: LNKCTL |= (1<<5) на мосте.
#   5. ОДИН опрос 40 x 250 мс. Никаких повторных попыток.
#
# ПОЧЕМУ TLS ЧЕРЕЗ PCI CONFIG: 1p ошибка 2 - запись LC2 (0x880A8) через BAR0
# MMIO не липла и потеряла бит 0x00200000. На GPU и на мосте.
#
# ЧЕГО НЕТ СОЗНАТЕЛЬНО: LINK_CAP 0x88084 не пишем (xrip не пишет, speed-ниббл
# живой, кремний клампит Gen3); Link Disable и перезапуск устройства НЕ делаем
# (на 40HX это отрывало GSP/RM).
#
# ПРЕДУСЛОВИЯ ПО БЕЗОПАСНОСТИ: мост и PCIe-cap ищутся ОДИН раз ДО первого
# обращения к линку; если их нет - RETRAIN не выполняется вовсе.
#
# РИСК И ЕГО ПОБОЧНАЯ СТОРОНА. Если ретрейн не поднимет линок, Gen1 - полностью
# рабочее состояние, анлок НЕ сломан: compute и рендер от линка не зависят.
# POST вернёт линок в стоковое состояние в любом случае.
#
# ЕДИНСТВЕННЫЙ ЧЕСТНЫЙ КРИТЕРИЙ: src/tools/pcie-bw.py даёт > 5,5 GB/s против
# нынешних 3,343. LNKSTA и pcie.link.gen.current критериями НЕ являются.
#
# Приёмка:
#   XCK precondition OK: gate open, policy 7 of 7 at target
#   XCK step1 GPU   LNKCTL2 ... TLS=2 OK
#   XCK step2 BRIDGE LNKCTL2 ... TLS=2 OK
#   XCK step3 LTSSM_OVR wrote 6
#   XCK step4 BRIDGE LNKCTL ... (Retrain Link bit5 set)
#   XCK step5 polled N x 250ms, LNKSTA=... speed=2
#   XCK VERDICT: RETRAIN-OK | RETRAIN-FAIL
# Разбор - docs/70HX-XP3G-GATE-V67.md раздел 4a.5.
build_one xgate3              -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY \
                              -DXP3G_LINK_RETRAIN

# E-F (2026-10-10) - XVE-маска 0x88FE8 ПЕРЕД ретрейном. Это то, чего не было
# ни в одной сборке проекта, и то, что делает референс iatethelogs.
#
# ПОЧЕМУ НОВЫЙ ФЛАГ, А НЕ ИЗМЕНЕНИЕ xgate3. xgate3 проверен на железе, его
# отпечаток стоит в out/flash-build.ps1 как предыдущий; менять его под новый
# опыт - значит потерять проверенный бинарь. Флаг ничего не меняет в
# xgate3/xgate2: без него препроцессор вырезает блок целиком.
#
# ЧТО ПРОВЕРЯЕТ. Гипотеза, что TLS=2 на GPU отбрасывается из-за маски
# PCIe-домена. Если после её открытия шаг 1 перестанет давать DROPPED -
# причина найдена. Если маска не откроется - вопрос закрывается в другую
# сторону, и это тоже измерение, а не догадка.
#
# ОТЛИЧИЕ ОТ ПРОВАЛА РЕНДЕР-МАСОК (v3.19). Те 0x88FE8..0x88FF8 не открылись
# ботером - лимит «два выстрела на бут-цикл», см. комментарий в unlock_v2.c
# около G2RMC. Здесь ботер НЕ используется: пишем напрямую MMIO после
# открытия гейта 0x8E1B0, тем же способом, каким E-B пишет policy set.
# Это другой механизм, и прошлый отказ его не опровергает.
#
# Приёмка:
#   XVM  0x00088fe8 before=... wrote 0xffffffff got 0xffffffff OPEN
#   XVM  VERDICT: XVE-MASK-OPEN | XVE-MASK-LOCKED
#   XCK step1 GPU ... TLS=2 OK | NOT SET   <- главное: стало ли OK
#   XCK VERDICT: RETRAIN-OK | RETRAIN-FAIL
# Разбор - docs/70HX-XP3G-GATE-V67.md §4a.11.11.
build_one xgate4              -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY \
                              -DXP3G_LINK_RETRAIN -DXP3G_XVE_MASK

# E-G (2026-10-10) - тот же адрес 0x88FE8, но ПРИВИЛЕГИРОВАННЫМ выстрелом
# ботера вместо хост-MMIO. Это исправление ошибки пути в E-F, а не новая идея.
#
# ЧТО БЫЛО НЕ ТАК. xgate4 (E-F) писала 0x88FE8 обычным mmio_write32 с хоста и
# получила LOCKED на всех пяти адресах. Я записал, что домен 0x88xxx защищён
# сильнее гейта. Это верно только про ХОСТОВУЮ запись: гейт 0x8E1B0 тоже
# открывается ботером, и хост-MMIO в него после E-A не пишет ни E-A, ни E-B.
# Для 0x88FE8 открывающего гейта у нас нет, значит хостовая запись была
# обречена изначально.
#
# ДОКАЗАТЕЛЬСТВО, ЧТО ИМЕННО БОТЕР. src/unlock_v2.c, комментарий про маски:
# "гибнут при тёплом/холодном ресете (доказано: 0x88fe8 откатился в CF после
# ResetSystem-Warm)". Откатился В CF = до этого был FFFFFFFF. Адрес открывался
# ботерной ROP-записью через g_rj16[], тем же кодом, что и здесь.
#
# ЛИМИТ "ДВА ВЫСТРЕЛА" НЕ МЕШАЕТ: он про одно состояние SEC2, а xg_v67_write
# делает свой FLR в начале каждого выстрела. xg_probe двумя выстрелами подряд
# открывает 0x8E1B0 и 0x8E1B4 - подтверждено на железе.
#
# ПОРЯДОК СТАДИЙ: E-A -> E-G -> E-B -> E-C. E-G обязан идти до E-B, потому что
# xg_v67_write делает FLR, а policy set состоит из обычных регистров, не масок.
#
# Приёмка:
#   XGM  0x00088fe8 before=0x.. gave 0xffffffff OPEN | NOT OPEN
#   XGM  VERDICT: XVE-BOOTER-OPEN | XVE-BOOTER-FAILED
#   XCK step1 GPU ... TLS=2 OK | NOT SET   <- главное, изменилось ли после маски
# Разбор - docs/70HX-XP3G-GATE-V67.md §4a.11.12.
build_one xgate5              -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY \
                              -DXP3G_LINK_RETRAIN -DXP3G_XVE_BOOTER

# E-H (2026-10-10) - ТОЛЬКО ПОРЯДОК. Ничего нового по адресам не пишется.
#
# ЧТО ПОКАЗАЛ ПРОГОН xgate5. Два результата, важных по-разному:
#   1. Маска 0x88FE8 открылась ботEROM: 0xFFFFFFCF -> 0xFFFFFFFF, polls=81.
#      Значит E-F била хост-MMIO в адрес, который открывается ботERом, и её
#      отрицательный вывод о защите домена был неверен.
#   2. TLS=2 ВСТАЛ, хоть и был назван DROPPED три прогона подряд:
#        step1, readback сразу:  0001  <- так это всегда и печаталось
#        финальный снимок:       LNKCTL2=0x0002, LC2-inner=0x00000002
#      Запись асинхронна. Мгновенный readback ловил её ДО вступления в силу.
#   3. Кик LTSSM впервые встал: readback 0x00000006 (было 0x00000000).
#
# ПОЧЕМУ ЭТО ЛОМАЛО РЕТРЕЙН. Шаг 4 (Retrain Link) выполнялся сразу после
# мгновенного readback TLS, то есть вероятнее всего ДО того, как TLS=2 вступил
# в силу. Мы ретрейнили линок со старым значением скорости и получали Gen1 -
# и заключали, что запись не проходит.
#
# ЧТО МЕНЯЕТСЯ:
#   - шаги 1b/2b: опрос до 40 x 100 мс до ФАКТИЧЕСКОго TLS=2 на обоих концах.
#     Если TLS не встал - линок не трогаем вовсе, вердикт TLS-NOT-SET.
#   - кик LTSSM теперь ПОСЛЕ подтверждения TLS (раньше был до).
#   - шаг 6: если первый ретрейн дал speed<2 при ПОДТВЕРЖДЁННОМ TLS=2, делаем
#     один повтор с повторным киком. Один, не цикл, и только по результату
#     первого - не "на всякий случай".
#
# Максимальный бюджет прогона вырос примерно на 14 с (2 x 4 с опроса TLS и
# до 10 с второго ретрейна).
#
# Приёмка:
#   XCK step1b GPU TLS SET after N polls x 100ms   <- ключевое
#   XCK step2b BRIDGE TLS SET after N polls x 100ms
#   XCK step5 ... speed=2 | XCK step6 polled ... speed=2
#   XCK VERDICT: RETRAIN-OK | RETRAIN-FAIL
# Разбор - docs/70HX-XP3G-GATE-V67.md §4a.11.13.
# ОТДЕЛЬНЫЙ ФЛАГ XP3G_LINK_ORDER, а не правка xgate5. xgate5 прогнан на
# железе (маска открылась, TLS встал асинхронно), его отпечаток 257d3ccc - в
# истории. Общий #ifdef-блок внутри xg_link_probe дал бы новую сборку под тем же
# именем, а это ровно то, чего правило проекта запрещает (см. комментарий
# перед build_one xgate3 про "имя перестало бы давать тот бинарь").
build_one xgate6              -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY \
                              -DXP3G_LINK_RETRAIN -DXP3G_XVE_BOOTER -DXP3G_LINK_ORDER

# E-I (2026-10-10) - разделить ВРЕМЯ и ПОБУЖДЕНИЕ. Первый бинарь, где
# гипотеза проверяется напрямую, а не по остаточному признаку.
#
# ЧТО ПОКАЗАЛ xgate6. TLS=2 НЕ встал за 4 с ожидания: шаг 1b дал NOT-SET, и
# финальный скан подтвердил LNKCTL2=0x0001 / LINK_CAP=0x00453D01. Прогон вышел
# рано, на 13-й секунде вместо 19-й.
#
# ЗНАЧИТ ВЫВОД ПРО xgate5 БЫЛ НЕПОЛНЫМ. Там было написано "запись асинхронна".
# Эти данные этого не подтверждают: за 4 с покоя не встаёт НИЧЕГО. Разница
# между xgate5 (TLS=2 в финале) и xgate6 (TLS=1) не только во времени, но и в
# том, что успело произойти между записью и чтением:
#     xgate5: кик LTSSM + ретрейн + ~10 с ожидания -> TLS=2
#     xgate6: 4 с ожидания, ни кика, ни ретрейна   -> TLS=1
# Остаются три равноправные версии:
#   (а) задержка больше 4 с;
#   (б) запись применяет кик LTSSM - контроллеру нужно побуждение;
#   (в) запись применяет ретрейн.
# Версия (а) уже ослаблена: в xgate6 те же 4 с были, и TLS не встал.
#
# ЧТО ДЕЛАЕТ E-I. Две точки измерения с ОДНИМ И ТЕМ ЖЕ опросом, разделённые
# киком LTSSM. Между ними ничего, кроме самого кика:
#   шаг 1b/2b -> точка A, ДО кика
#   шаг 3      -> кик LTSSM
#   шаг 3b     -> точка B, ПОСЛЕ кика
#
# РАЗБОР ИСХОДОВ:
#   A=NOT-SET, B=SET       -> побуждение это кик. Печатается XCK FINDING.
#                            Наш порядок "кик, потом ретрейн" был правильным,
#                            а опрос ДО кика был лишним и вредным.
#   A=SET                  -> запись применяется сама, нужно больше времени.
#   A=NOT-SET, B=NOT-SET   -> побуждение это ретрейн, следующий шаг - опрос
#                            после него.
#
# ГЛАВНОЕ ОТЛИЧИЕ ОТ xgate6: РАННЕГО ВЫХОДА ПО TLS-NOT-SET НЕТ. В xgate6 он
# оборвал прогон ровно до того места, где в xgate5 TLS становился 2, то есть
# уничтожал то самое наблюдение, ради которого стадия существует. Здесь выхода
# нет вовсе: впереди ретрейн (версия в) и повторный кик (шаг 6).
#
# Флаг поверх XP3G_LINK_ORDER, а не вместо него: опросы точек A и B нужны и
# повтор ретрейна тоже, а ранний выход - нет.
#
# Приёмка:
#   XCK step1b GPU TLS ... (PRE-KICK)                    <- точка A
#   XCK step3b GPU TLS ... (POST-KICK) - point A was ... <- точка B, главное
#   XCK FINDING: the LTSSM kick is what applies the TLS write
#   XCK step5/step6 ... speed=2 | XCK VERDICT: RETRAIN-OK
# Разбор - docs/70HX-XP3G-GATE-V67.md §4a.11.14.
build_one xgate7              -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY \
                              -DXP3G_LINK_RETRAIN -DXP3G_XVE_BOOTER \
                              -DXP3G_LINK_ORDER -DXP3G_LINK_STIMULUS

# E-J (2026-10-10) - полное пересобирание линка + честная диагностика.
# Первая сборка, где проверяется не "сработает ли", а "что удерживает линок".
#
# ЧТО ДАЛ xgate7. Гипотеза (б) ПОДТВЕРЖДЕНА: точка A = NOT-SET, точка B = SET
# на нулевом опросе, между ними только кик LTSSM.
#     XCK step1b GPU TLS NOT-SET ... (PRE-KICK)
#     XCK step3b GPU TLS SET after 0 polls ... (POST-KICK) - point A was NOT-SET
#     XCK FINDING: the LTSSM kick is what applies the TLS write
# Значит запись в LNKCTL2 не применяется сама: контроллеру нужно сказать
# "пересобери линок", и тогда доезжает всё. Прежнее объяснение "запись
# асинхронна" было неверным - она не асинхронна, она ЛЕНИВАЯ.
#
# НО СКОРОСТЬ НЕ ПОДНЯЛАСЬ. TLS=2 на обоих концах, кик проходит, ретрейн
# дважды - и LNKSTA speed=1. "Подождать дольше" и "сказать то же ещё раз"
# исчерпаны.
#
# ДВА ИСПРАВЛЕНИЯ В ДИАГНОСТИКЕ, ОБНАРУЖЕННЫЕ ПРИ РАЗБОРЕ.
#   1. Поле "speed=" у LNKSTA печаталось как (st>>16)&0xF - это XLS, МАКСИМУМ,
#      а не текущая скорость. Фактическая - CLS в битах 3:0, и она 0.
#      Подпись врала, но выглядела правдоподобно (1 = Gen2, а линок в Gen1),
#      поэтому расхождение не заметили. То же в строках LNKCTL, где брали
#      speed/width из битов 16+ - то есть ЗА ПРЕДЕЛАМИ 16-битного регистра,
#      где всегда нули.
#   2. LNKSTA моста не читалась вообще: BAR0-зеркало есть только у GPU, и
#      состояние моста мы видели исключительно по TLS - одно поле из семи.
# Теперь xg_link_diag() печатает оба конца целиком: LNKCAP(SLS,SLW),
# LNKSTA(CLS,NLW,MLS,XLS), LNKCTL(dis,retrain), LNKCTL2(TLS).
#
# ЗАЧЕМ ДИАГНОСТИКА ИМЕННО СЕЙЧАС. Потолок каждого конца - единственное, что
# осталось непрочитанным. Если XLS GPU окажется 0, устройство физически не
# тянет Gen2 и вопрос закрыт окончательно. Если 1 - оно может, и искать надо
# причину, по которой линок не собирается.
#
# ЧТО ДЕЛАЕТ Disable/Enable. Retrain Link (бит 5) - просьба перетренироваться
# внутри текущей конфигурации. Disable Link (бит 4) - полный выход из неё с
# выключением линка. Мы пробовали только первое. Порядок: мост, пауза, GPU,
# пауза, и только затем Retrain - бит ставится на уже поднявшийся линок.
#
# Риск Disable ненадолго уронит линк; анлок от линка не зависит (GFX_SEL и
# compute работают на Gen1, измерено на всех прогонах).
#
# Приёмка:
#   XCK DIAG pre  GPU    ... CLS=0 NLW=4 XLS=1 SLS=1 TLS=0/2
#   XCK DIAG pre  BRIDGE ... CLS=0 NLW=4 XLS=3 SLS=3
#   XCK step4a ... Disable Link bit4 / Enable Link, с readback на обоих концах
#   XCK DIAG post-dis / post ... <- что стало с CLS и XLS после пересборки
#   XCK step5/step6 ... speed=2 | XCK VERDICT: RETRAIN-OK | RETRAIN-FAIL
# Разбор - docs/70HX-XP3G-GATE-V67.md §4a.11.15.
build_one xgate8              -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY \
                              -DXP3G_LINK_RETRAIN -DXP3G_XVE_BOOTER \
                              -DXP3G_LINK_ORDER -DXP3G_LINK_STIMULUS \
                              -DXP3G_LINK_DIAG -DXP3G_LINK_DISABLE

# E-K (2026-10-10) - три правки, все из разбора xgate8. Новых гипотез нет,
# кроме одной: Retrain Link надо инициировать с GPU.
#
# 1. ПОРЯДОК DISABLE/ENABLE БЫЛ ОБРАТНЫМ.
#    xgate8 делал: Disable мост -> Enable мост -> Disable GPU -> Enable GPU.
#    В итоге Disable Link на GPU НЕ ВСТАЛ (0050 -> readback 0040, бит
#    отвергнут), на мосте встал. Причина простая: к моменту попытки на GPU
#    апстрим уже был включён снова, и устройство не считает, что имеет право
#    выключить линок. Disable Link идёт по дереву от конца к началу.
#    Теперь: Disable GPU -> Disable мост -> Enable мост -> Enable GPU.
#
# 2. РЕТРЕЙН ТОЛЬКО НА МОСТЕ, НИ РАЗУ НА GPU. Это отдельная находка из того
#    же лога: за все прогоны проекта Retrain Link ставился исключительно на
#    апстрим-мосте. По PCIe это W1S-бит, и инициатором перехода обычно
#    выступает downstream. Теперь сначала GPU, затем мост.
#
# 3. LNKSTA ЧИТАЛАСЬ НЕ ТЕМ ПУТЁМ. В xgate8 xg_link_diag брала LNKSTA по
#    bc+0x12 через config space, и там у ОБОИХ концов было 0xFFFFFFFF -
#    то есть этот путь просто не отвечает. BAR0-зеркало 0x88088 при этом
#    отдаёт осмысленное 0x11010040. Теперь печатаются оба источника, чтобы
#    расхождение было видно, а не спрятано за выбором одного.
#
# ЧТО ПРИНЦИПИАЛЬНО НОВОГО ЗДЕСЬ ПО УДЕЛУ. Из xgate8:
#   LNKCAP GPU SLS изменился 0x00453D01 -> 0x00453D02 ВМЕСТЕ С TLS.
#   То есть SLS отражает ЦЕЛЬ, а не заявленную поддержку, и судить по нему
#   о потолке нельзя. Настоящий потолок - BAR0 LNKSTA XLS = 1 (5.0 GT/s).
#   То есть устройство ГЕН2 ТЯНЕТ. Вопрос "может ли" закрыт.
#
# Итог: маска открывается ботером (xgate5), TLS применяется киком LTSSM
# (xgate7), устройство тянет Gen2 (xgate8). Открыт ровно один вопрос - что
# удерживает линок. Именно его и бьёт E-K: порядок отключения и инициатор
# ретрейна - два способа сказать контроллеру "пересобери линок", которых мы
# ещё не использовали.
#
# Приёмка:
#   XCK step4a GPU    LNKCTL 0040 -> 0050 readback 0050   <- главное
#   XCK step4  GPU    LNKCTL .... -> .... (Retrain Link, DOWNSTREAM INITIATOR)
#   XCK DIAG post GPU bar-LNKSTA=0x... CLS=1 ... XLS=1
#   XCK step5/step6 ... speed=2 | XCK VERDICT: RETRAIN-OK
# Разбор - docs/70HX-XP3G-GATE-V67.md §4a.11.16.
build_one xgate9              -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY \
                              -DXP3G_LINK_RETRAIN -DXP3G_XVE_BOOTER \
                              -DXP3G_LINK_ORDER -DXP3G_LINK_STIMULUS \
                              -DXP3G_LINK_DIAG -DXP3G_LINK_DISABLE -DXP3G_LINK_K

# E-L (2026-10-10) - РАЗВЕДКА ОКНА 0x88xxx. ТОЛЬКО ЧТЕНИЕ.
#
# ЧТО ЗАКРЫЛ xgate9. Порядок Disable по дереву ОПРОВЕРГНУТ как объяснение:
# при правильном порядке (GPU -> мост) Disable Link на GPU не встал так же,
# как при неправильном:
#     xgate8 (мост -> GPU):  0040 -> 0050  readback 0040  ОТВЕРГНУТ
#     xgate9 (GPU -> мост):  0040 -> 0050  readback 0040  ОТВЕРГНУТ
# Одновременно вскрылось то, чего не искали: Retrain Link на GPU тоже не
# встал (0040 -> 0060, readback 0040). Итог:
#     LNKCTL2 (cap+0x30) биты 0-3 (TLS)      -> ПРИНИМАЕТ
#     LNKCTL  (cap+0x10) бит 4 (Disable Link) -> ОТВЕРГАЕТ
#     LNKCTL  (cap+0x10) бит 5 (Retrain Link) -> ОТВЕРГАЕТ
# одинаково при обоих порядках. Значит дело не в порядке и не в синхронизации:
# стандартное управление линком через config space на этой карте закрыто.
#
# ЧТО ДЕЛАЕТ E-L. Читает окно 0x88080..0x880FC (32 слова) и печатает каждое
# значение. НИ ОДНОЙ ЗАПИСИ во всём блоке - писать вслепую в PCIe-контроллер
# значит рисковать состоянием линка вслепую. Сначала увидеть, потом решать.
#
# ЗАЧЕМ. Референс GA102 (dev_nv_pcfg_xve_regmap.h) даёт четыре адреса:
#     0x88084 LINK_CAP   0x88088 LC_STATUS   0x880A4 LINK_CAP2   0x880A8 LC2
# Между 0x88 и 0xA4 - 28 БАЙТ, о которых ничего не известно. Там может быть
# зеркало LNKCTL, и тогда отвергнутый бит окажется записываемым через BAR0:
# домен 0x88xxx открыт ботером (xgate5), BAR0 отдаёт осмысленные значения.
#
# КАК ЧИТАТЬ:
#   значение 0x0040 (текущий LNKCTL GPU) в окне -> зеркало LNKCTL, следующий
#                                                  шаг - запись бита туда;
#   0x0001 рядом с 0x84 -> зеркало LNKCTL2;
#   нули или 0xBADFxxxx  -> зеркал нет, BAR0 как альтернатива закрыта.
#
# Блок вызывается ДО всех предусловий: он не требует ни гейта, ни policy set,
# ни найденного моста, и поставить его позже означало бы запереть его за
# ранним выходом.
#
# Честно о надеждах: оснований ждать, что зеркало найдётся и окажется
# записываемым, нет. Но измерение дешёвое, и оба исхода полезны - либо путь,
# либо закрытие BAR0 как варианта.
#
# Приёмка:
#   XCK WIN pre +0x00 (0x00088080) = 0x......
#   ... 32 строки ...
#   XCK WIN pre FINDING: value 0x0040 ... found at 0x......
# Разбор - docs/70HX-XP3G-GATE-V67.md §4a.11.17.
build_one xgate10             -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY \
                              -DXP3G_LINK_RETRAIN -DXP3G_XVE_BOOTER \
                              -DXP3G_LINK_ORDER -DXP3G_LINK_STIMULUS \
                              -DXP3G_LINK_DIAG -DXP3G_LINK_DISABLE -DXP3G_LINK_K \
                              -DXP3G_WIN_SCAN

# E-M (2026-10-10) - открыть два закрытых адреса, которые нашла разведка E-L.
#
# ЧТО НАШЛА РАЗВЕДКА. Окно 0x88080..0x000880FC читается целиком и осмысленно,
# но ровно в том промежутке, где мы искали зеркало LNKCTL, стоят ДВА ЗАКРЫТЫХ
# адреса:
#     0x00088094 = 0xBADF5040
#     0x00088098 = 0xBADF5040
# 0xBADFxxxx - маркер PLM-прикрытого регистра, он же идёт у GFX_SPEED_SELECT
# до анлока. То есть зеркала мы не нашли не потому, что его нет, а потому,
# что два кандидата закрыты. Значение 0x0040 в открытой части окна отсутствует.
#
# ЛОГИКА - ПРЯМАЯ АНАЛОГИЯ С E-G. Маска 0x88FE8 была PLM-прикрытой,
# открылась БОТЕРОМ и оказалась маской: CF -> FFFFFFFF, polls=81. Эти два
# ведут себя так же, отдают 0xBADFxxxx. Значит пробуем ровно ту же операцию.
#
# ПОЧЕМУ ИМЕННО ЭТИ ДВА. В хвосте окна (0x880D4..0x880FC) закрыто тоже
# одиннадцать адресов, но два возле LC_STATUS стоят именно там, где мы искали.
# Остальные не трогаем: лишние открытия не подарят информации, а расширят
# поверхность, которую потом придётся объяснять.
#
# БЕЗОПАСНОСТЬ. Запись 0xFFFFFFFF и немедленный readback, ничего кроме. Если
# встанет - защита снята. Если нет - адрес не встал и мы ничем не хуже. Это
# буквально та же операция, что в E-G, только на других адресах.
#
# ГДЕ СТОИТ. Между E-G и E-B, по той же причине: внутри xg_v67_write есть
# FLR, а policy set состоит из обычных регистров, не масок. После E-B его
# FLR мог бы стереть политику.
#
# РаЗБОР ИСХОДОВ:
#   под 0x88094/0x88098 одно из значений = 0x0040 -> это зеркало LNKCTL,
#        следующий шаг - запись бита Disable/Retrain туда;
#   значение с битом 5 (Retrain)                 -> зеркало LNKCTL2;
#   осталось 0xBADFxxxx -> маска ботером не берётся, BAR0 закрыт наглухо;
#   нули                 -> регистры пустые, искать в другом месте окна.
#
# Честно: шанс, что там зеркало LNKCTL, невысок - скорее это что-то вроде
# LC_CONTROL другого назначения. Но за один прогон мы либо увидим, что под
# ними, либо закроем этот путь. Оба исхода полезны.
#
# Приёмка:
#   XWM  0x00088094 wrote 0xffffffff gave 0xffffffff OPEN | NOT OPEN
#   XWM  0x00088098 wrote 0xffffffff gave 0xffffffff OPEN | NOT OPEN
#   XCK WIN post +0x14 (0x00088094) = 0x......   <- что оказалось под ними
# Разбор - docs/70HX-XP3G-GATE-V67.md §4a.11.18.
build_one xgate11             -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY \
                              -DXP3G_LINK_RETRAIN -DXP3G_XVE_BOOTER \
                              -DXP3G_LINK_ORDER -DXP3G_LINK_STIMULUS \
                              -DXP3G_LINK_DIAG -DXP3G_LINK_DISABLE -DXP3G_LINK_K \
                              -DXP3G_WIN_SCAN -DXP3G_WIN_UNLOCK

# E-N (2026-10-10) - остальные четыре маски семейства 0x88FExx ботером.
#
# ЗАКРЫЛ xgate11. Ни 0x88094, ни 0x88098 ботером не открылись: осталось
# 0xBADF5040 после 400 polls каждый, и пересканирование это подтвердило.
# Значит 0x88FE8 и эти два - РАЗНОЙ ПРИРОДЫ: первая берётся ботером, эти нет.
# Моя аналогия "0xBADF5040 как у 0x88FE8, значит откроется так же" была
# неверна в части природы защиты.
#
# ПРОБЕЛ В ДАННЫХ, КОТОРЫЙ ОСТАЛСЯ ОТ xgate4. Мы открывали ботером только
# ПЕРВУЮ маску семейства. Остальные четыре - 0x88FEC, 0x88FF0, 0x88FF4,
# 0x88FF8 - пробовались исключительно ХОСТ-MMIO, а этот путь мы уже доказали
# нерабочим для этой задачи (E-F, xgate4: все четыре остались 0xFFFFFFCF /
# 0xFFFFFF8F). С момента E-G известно, что маски этого семейства ботером
# берутся, но проверяли мы это ровно на одном адресе.
#
# ЗАЧЕМ ПРОВЕРЯТЬ ЕЩЁ И 0x88094/0x88098. Либо у них своя маска, либо она лежит
# среди этих четырёх - и тогда открытие семейства даст и их. Проверка после
# каждого выстрела стоит ноль: это два чтения, и по логу видно, после какой
# маски кандидат раскрылся.
#
# РАЗБОР ИСХОДОВ:
#   открылась хоть одна, и 0x88094 перестал быть 0xBADF -> семейство расширено,
#        дальше искать зеркало LNKCTL под этими двумя;
#   не открылась ни одна -> 0x88FE8 единственная открываемая маска, BAR0-путь
#        закрыт окончательно;
#   открылись, но 0x88094 всё ещё 0xBADF -> защита от другой причины, это
#        отдельная задача, а не вопрос к маскам семейства.
#
# Безопасность как в E-G/E-M: запись 0xFFFFFFFF плюс немедленный readback,
# одна попытка на адрес, без повторов "на всякий случай". Стадия стоит между
# E-G/E-M и E-B: внутри xg_v67_write есть FLR, а policy состоит из обычных
# регистров, и после E-B этот FLR мог бы её стереть.
#
# ЗАПАСНОЙ ВАРИАНТ, ЕСЛИ ЗАКРОЕТСЯ. Референс делает до 13 попыток ретрейна с
# нарастающей паузой (0/0.25/0.5/1/2/3/5/8/13 с). Мы делаем две с интервалом
# 10 с. Серия ровно по рецепту референса - единственное, что мы делаем по
# рецепту инструмента, который умеет, и ещё не делали ровно так.
#
# Приёмка:
#   XMF  0x00088fec wrote 0xffffffff gave 0x...... OPEN | NOT OPEN
#   ... ещё три ...
#   XMF  summary: N of 4 family masks opened
#   XMF  after 0x........: probe 0x00088094 = 0x...... (NO LONGER 0xBADF5040)
# Разбор - docs/70HX-XP3G-GATE-V67.md §4a.11.19.
build_one xgate12             -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY \
                              -DXP3G_LINK_RETRAIN -DXP3G_XVE_BOOTER \
                              -DXP3G_LINK_ORDER -DXP3G_LINK_STIMULUS \
                              -DXP3G_LINK_DIAG -DXP3G_LINK_DISABLE -DXP3G_LINK_K \
                              -DXP3G_WIN_SCAN -DXP3G_WIN_UNLOCK -DXP3G_MASK_FAM

# E-O (2026-10-10) - тот же повтор по 0x88094/0x88098, но ПОСЛЕ семейства.
# Это исправление моей ошибки планирования, а не новая гипотеза.
#
# ЧТО ДАЛ xgate12. Все четыре маски семейства 0x88FEC..0x88FF8 открылись
# ботером, 4 из 4, polls=81 - то же значение, что у 0x88FE8 и гейта. Домен
# 0x88xxx теперь открыт ЦЕЛИКОМ, все пять масок сняты. Линк не изменился.
#
# В ЧЁМ БЫЛА МОЯ ОШИБКА. Порядок стадий:
#     E-G  открыть 0x88FE8
#     E-M  открыть 0x88094 / 0x88098 напрямую      <- условия ЕЩЁ НЕ ТЕ
#     E-N  открыть семейство 0x88FEC..0x88FF8      <- семейство открылось тут
# E-M бил ботером по 0x88094, когда из семейства была открыта только 0x88FE8.
# Вывод "защита не отзывается на ботерный выстрел" был сделан на попытке,
# проведённой ДО открытия остальных четырёх масок. Тот же класс ошибки, что
# find_pcie_cap, E-F и вывод про LNKCTL: заключение раньше, чем проверено всё,
# что могло его изменить.
#
# В E-N эти адреса только ЧИТАЛИСЬ как probe, но не записывались. Значит повтор
# здесь - не повтор, а первая попытка при ПОЛНОСТЬЮ открытом семействе.
#
# ПЕРЕД ПОПЫТКОЙ печатается состояние всех пяти масок. Без этой строки
# утверждение "при открытом семействе" было бы декларацией, а не измерением.
#
# РАЗБОР ИСХОДОВ:
#   открылись -> защита была в семействе, E-M провалился только из-за порядка;
#   остались 0xBADF5040 при открытом семействе -> BAR0-путь закрыт окончательно,
#        остаётся серия ретрейнов по рецепту референса;
#   открылись, но не в 0xFFFFFFFF -> частично, печатаем фактическое и НЕ трактуем
#        как успех.
#
# Это, по сути, последняя содержательная попытка в этом направлении: всё
# остальное, что можно сделать с BAR0 - гадание о назначении регистров, которых
# нет в regmap GA102.
#
# Приёмка:
#   XWR  family state before retry: 0x88fe8=0xFFFFFFFF ... (все пять!)
#   XWR  0x00088094 ... gave 0x...... OPEN | NOT OPEN (AFTER family opened)
#   XWR  0x00088098 ... gave 0x...... OPEN | NOT OPEN
#   XWR  VERDICT: OPENED-WITH-FAMILY | STILL-LOCKED (family open)
# Разбор - docs/70HX-XP3G-GATE-V67.md §4a.11.20.
build_one xgate13             -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY \
                              -DXP3G_LINK_RETRAIN -DXP3G_XVE_BOOTER \
                              -DXP3G_LINK_ORDER -DXP3G_LINK_STIMULUS \
                              -DXP3G_LINK_DIAG -DXP3G_LINK_DISABLE -DXP3G_LINK_K \
                              -DXP3G_WIN_SCAN -DXP3G_WIN_UNLOCK -DXP3G_MASK_FAM \
                              -DXP3G_WIN_RETRY

# E-P (2026-10-10) - серия ретрейна ровно по рецепту iatethelogs.
# Последнее невыполненное расхождение с рецептом работающего инструмента.
#
# ЧТО ЗАКРЫЛ xgate13. При ПОЛНОСТЬЮ открытом семействе 0x88FExx (все пять
# масок = 0xFFFFFFFF, напечатано в логе) адреса 0x88094 и 0x88098 всё равно
# остались 0xBADF5040 после 400 polls каждый. Значит защита на них не из
# семейства, и BAR0-путь к зеркалу LNKCTL закрыт.
#
# ЧТО ОСТАЛОСЬ НЕВЫПОЛНЕННЫМ. iatethelogs делает до 13 попыток ретрейна с
# нарастающей паузой 0/0.25/0.5/1/2/3/5/8/13 с. Мы делали две с интервалом
# 10 с и никогда ровно так.
#
# ЧТО ПОВТОРЯЕМ РОВНО. Паузы референса, до 13 попыток. Список содержит ДЕВЯТЬ
# значений при потолке в 13 попыток, поэтому последние четыре повторяют
# максимум - это наше допущение, оно записано в коде явно, чтобы его можно
# было оспорить.
#
# ЧТО НЕ МЕНЯЕМ. Порядок внутри попытки прежний: кик LTSSM, Retrain Link с
# моста, опрос LNKSTA. TLS уже подтверждён на обоих концах шагами 1b/2b.
# Опрос после попытки короткий (8 x 250 мс): цель серии - узнать, сдаст ли
# хоть одна, а не измерить время перехода.
#
# ЧЕСТНО О ШАНСАХ. Их немного. За двадцать прогонов не подтвердилось ни одно
# предположение о причине, все найденные двери закрыты по замерам. Возможно,
# разница не в числе попыток, а в чём-то, чего из EFI не видно. Но исход
# однозначный: либо Gen2, либо последнее расхождение закрыто.
#
# Приёмка:
#   XCK step7 starting retrain series, up to 13 attempts, reference pauses ...
#   XCK step7 attempt N of 13, pause M ms, LNKSTA=0x... speed=1 width=4   x13
#   XCK step7 SUCCESS on attempt N | XCK step7 series EXHAUSTED - all 13 ...
# Разбор - docs/70HX-XP3G-GATE-V67.md §4a.11.21.
build_one xgate14             -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY \
                              -DXP3G_LINK_RETRAIN -DXP3G_XVE_BOOTER \
                              -DXP3G_LINK_ORDER -DXP3G_LINK_STIMULUS \
                              -DXP3G_LINK_DIAG -DXP3G_LINK_DISABLE -DXP3G_LINK_K \
                              -DXP3G_WIN_SCAN -DXP3G_WIN_UNLOCK -DXP3G_MASK_FAM \
                              -DXP3G_WIN_RETRY -DXP3G_RETRY_SERIES

# E-R (2026-12-30) - xgate14 + XP3G_LINK_LATCH: только чтение PL_LINK_RATE.
# Гипотеза xrip#78 (TU102): adoption-кик одноразовый и требует сброшенных
# латчей PL битов 20/16; в E-A..E-P они не логировались. xgate15 поведение
# НЕ меняет - печатает XPL на точках pre-xck/pre-kick/post-kick/
# post-retrain1. Приёмка: строки XPL в логе + обычный PASS unlock-цикла.
build_one xgate15             -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY \
                              -DXP3G_LINK_RETRAIN -DXP3G_XVE_BOOTER \
                              -DXP3G_LINK_ORDER -DXP3G_LINK_STIMULUS \
                              -DXP3G_LINK_DIAG -DXP3G_LINK_DISABLE -DXP3G_LINK_K \
                              -DXP3G_WIN_SCAN -DXP3G_WIN_UNLOCK -DXP3G_MASK_FAM \
                              -DXP3G_WIN_RETRY -DXP3G_RETRY_SERIES \
                              -DXP3G_LINK_LATCH

# E-D (2026-10-09) - разбор причины NO-PCIE-CAP. ТОЛЬКО ЧТЕНИЕ, линок не
# трогаем: E-C вышел по страховке, потому что find_pcie_cap() вернул 0 на обоих
# концах. Ни в одном прогоне проекта обход capability ничего не находил:
# успешных cap@0x - ноль во всех шести логах.
#
# Проверяются ВСЕ гипотезы по отдельности, четырьмя способами на каждом конце:
#   - чтение 0x04 и извлечение CapPtr из байта 0x07 (sanity + гипотеза A/B);
#   - обход, начинающийся с CapPtr, как это делает find_pcie_cap();
#   - обход, начинающийся С 0x40 в обход CapPtr (гипотеза B: chain не там);
#   - те же два обхода через ТОТ RB, под которым устройство реально найдено.
# Последнее - главное: find_bridge_to() берёт мост через ЛЮБОЙ из gRbAll[] и
# запоминает gBrIdx, а pci_cfg_rd_bdf() читает только через gRb (первый).
#
# Печатается каждый шаг обхода (pos/id/next), так видно, где цепочка уходит.
#
# Приёмка:
#   XCAP env: gRbAllN=.. gBrIdx=.. GPU bus=.. dev=.. fn=..
#   XCAP raw GPU/gRb id=0x.. 0x04=0x.. CapPtr=0x..
#   XCAP raw GPU/rb0 answers 0x.. / DEAD
#   XCAP walk GPU/capptr step 0 pos=0x.. id=0x.. next=0x..
#   XCAP RESULT GPU/capptr -> .. (steps=.. lastid=0x..)
#   XCAP RESULT GPU/from40 -> .. / GPU/goodRB-capptr / GPU/goodRB-from40
#   XCAP RESULT BRIDGE/... -> ..
build_one xcap                -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY \
                              -DXP3G_CAP_DIAG

# E-E (2026-10-09) - примет ли BAR0-зеркало TLS запись ПРИ ОТКРЫТОМ гейте.
#
# ЧТО ПОСТАВИЛ E-D. На GPU цепочки PCIe capabilities нет вовсе:
#   XCAP raw GPU/gRb id=0x248A10DE 0x04=0x00100006 CapPtr=0x00 capLo=0x06
#   XCAP RESULT GPU/capptr -> 0 (steps=0)
#   XCAP walk GPU/from40 step 0 pos=0x40 id=0xDE next=0x10
# Байт 0x07 = 0x00, CapPtr обнулён; обход с 0x40 читает BAR4, а не capability.
# На МОСТЕ capability ЕСТЬ, но указатель тоже обнулён:
#   XCAP RESULT BRIDGE/gBr-from40 -> 64 (steps=1 lastid=0x10)   HIT на 0x40
#
# ИТОГ: мост читается, TLS на нём поставить можно; на GPU через PCI config
# поставить нечего. Остаётся BAR0-зеркало того же LC2: 0x880A8.
#
# ЧТО ПРОВЕРЯЕМ. Запись в 0x880A8 отбрасывалась (1p ошибка 2), но те записи шли
# ПРИ ЗАКРЫТОМ гейте. Гейт с тех пор открыт (E-A) - проверяем, изменилось ли.
#
# ЧТО ВАЖНО НЕ ДЕЛАТЬ. LINK_CAP 0x88084 НЕ пишем: speed-ниббл живой, следует
# за фактическим линком, кремний клампит Gen3. TLS - другое поле.
#
# ЛИНК НЕ ТРОГАЕМ. Ни кика, ни ретрейна, ни записей в LnkSta. Даже если TLS
# встанет, negotiated speed не изменится: линок идёт на новую скорость только
# по ретрейну. Это отдельное решение E-C.
#
# Контрольные поля те же, что в E-B, но в BAR0-виде: если и они не встанут,
# вывод будет не про TLS, а про доступ к BAR0-зеркалам вообще.
# Защита от тавтологии как в E-B: поле с целью == «до» идёт как NOOP и в счёт
# пройденных не идёт.
#
# Приёмка:
#   XTL precondition OK: gate open
#   XTL link BEFORE: LNKSTA=0x.. speed=1
#   XTL LC2_TLS 0x000880a8 before=0x.. want=0x.. CHANGE
#   XTL LC2_TLS 0x000880a8 wrote 0x.. got 0x.. STUCK|DROPPED
#   XTL summary: N of M changed fields stuck (K NOOP not counted)
#   XTL link AFTER : LNKSTA=0x.. speed=1   <- обязано остаться 1
#   XTL VERDICT: MIRROR-OK | MIRROR-BLOCKED | NO-CHANGE
build_one xtls                -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DXP3G_GATE_V67 -DXP3G_GATE_POLICY \
                              -DXP3G_TLS_BAR0

# E-F (2026-10-10) - поиск PJTAG / запертых гейтов. ТОЛЬКО ЧТЕНИЕ.
#
# ЗАЧЕМ, ПОСЛЕ ТОГ�� КАК ЗАКРЫТ Gen2. Граница, которая его убила: на GPU нет
# цепочки PCIe capabilities (CapPtr обнулён - E-D), а BAR0-зеркало LC2 0x880A8
# заблокировано не тем гейтом, что мы открыли (E-E). Каждый оставшийся вопрос
# упирается в "регистр недоступен", а не в "значение неизвестно". Значит снимать
# надо потолок доступа.
#
# ГДЕ ВЗЯТО. amoghmunikote/cmpunlocker (CMP 170HX) перечисляет "JTAG
# (Host2Jtag register access): Working" и даёт в constants.yaml:
#   pjtag_plm     0x0000c840 = 0xffffffff
#   pjtag_sec_plm 0x0000c848 = 0xffffffff
#
# ГЛАВНЫЙ РИСК, И ПОЧЕМУ БЛОК ТОЛЬКО ЧИТАЕТ. 170HX - это GA100 (HBM2e, 7 нм).
# У нас GA104. Разные внутренние карты, priv-домены между ними переставлялись
# (тот же 0x8E1xx у нас не от GA100). Переносить 0xC840 слепо нельзя - это
# правка без измерения, ровно то, за что в проекте платили трижды.
#
# ПОЭТОМУ ИЩЕМ НЕ АДРЕС, А КЛАСС. Замаскированный регистр здесь предсказуем:
# PLM-поля читаются как 0xFFFFFF8F / 0xFFFFFFCF, открытые - как точный
# 0xFFFFFFFF. Кандидат находится признаком, а не адресом из чужого репозитория.
#
# Четыре дампа, все только чтение:
#   1. окно 0xC800..0xC8FF вокруг предполагаемого PJTAG;
#   2. скан 0xC0000..0xC0FFF (младшие окна BAR0, там может быть сам PJTAG);
#   3. priv-окно 0x820000..0x821FFF (эталонная карта гейтов проекта);
#   4. XP3G-окно 0x8E0000..0x8E0FFF (там уже есть открытый гейт - для сравнения).
#
# НИ ОДНОЙ ЗАПИСИ, включая предполагаемый PJTAG: пока кандидат не найден
# признаком, трогать нечего.
#
# Приёмка:
#   XPJT reference values ... pjtag_plm=0x0000c840 pjtag_sec_plm=0x0000c848
#   XPJT caveat: 170HX is GA100, ours is GA104 ...
#   XPJT win 0x000c800..0x000c8ff: nonff=.. mask8f=.. maskcf=.. zeros=..
#   XPJT cand 0x........ = 0x........          <- потолок 160 строк
#   XPJT scan/priv/xp3g ...
#   XPJT === E-F done ===
build_one xpjt                -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DPJTAG_SCAN

# E-G (2026-10-10) - что защищают четыре регистра класса 0xFFFFFFFC. ТОЛЬКО ЧТЕНИЕ.
#
# НАХОДКА E-F. В priv-окне впервые встретился класс, которого в прежних выборках
# проекта не было: 0xFFFFFFFC, то есть заперты биты 0 и 1. Раньше были только
# 0xFFFFFF8F и 0xFFFFFFCF.
#
#   XPJT priv 0x00820000..0x00821FFF: nonff=7 mask8f=6 maskcf=4 zeros=448
#   0x008200D0=8F  0x008200D4=FC  0x008200D8=8F  0x008200DC=8F  0x008200E0=8F
#   0x008200E4=8F  0x008200E8=FC  0x008200EC=FC  0x008200F0=FC  0x008200F4=8F
#
# ПОЧЕМУ ИМЕННО ЭТО ИНТЕРЕСНО. Блок 0x8200D0..0x8200F4 исключён из всех обходов,
# и причина в коде ровно одна: записи в эту зону стабильно валят гостя в ресет
# на итерациях 29-31, три прогона подряд. То есть известно только, что их
# нельзя трогать. ЧТО ОНИ ЗАЩИЩАЮТ - не знает никто, и ни одного прогона с этим
# вопросом не было.
#
# ЧТО ПРОВЕРЯЕМ, ТОЛЬКО ЧТЕНИЕ. Разбор битовых масок всех десяти плюс границы
# блока - что непосредственно ДО и ПОСЛЕ. Если края открыты, блок виден как
# осмысленная группа, а не как случайный набор. Плюс census по расширенному
# priv-окну и по XP3G-окну, где гейт УЖЕ открыт: сравнение покажет, чем
# открытый класс отличается от закрытого по соседству.
#
# ГИПОТЕЗА, КОТОРУЮ ЭТО МОЖЕТ ОПРОВЕРГНУТЬ. "0xFFFFFFFC = четыре гейта, которые
# можно открыть и которые дадут доступ". Возможно и обратное: возможно, 0xFC -
# НЕ маска, а статусное поле, и открывать там нечего. Отличить маску от статуса
# можно по чтению, а стоимость ошибки при записи известна - ресет гостя. Потому
# сначала чтение.
#
# ЗАЧЕМ, ЕСЛИ Gen2 УЖЕ ЗАКРЫТ. Закрыт потому, что НЕЧЕМ открыть LC2. Эти десять -
# единственные оставшиеся запертые регистры, которые нашлись на карте. Если они
# ведут к домену, где лежит что-то ещё закрытое - это новая точка входа. Если
# нет - вопрос закрывается замером, а не рассуждением.
#
# НИ ОДНОЙ ЗАПИСИ, даже если окажется, что это маски.
#
# Приёмка:
#   XFCC reg 0x008200d0 .. 0x008200f4 = 0x...
#   XFCC edge before: 0x...=0x... 0x...=0x...
#   XFCC edge after : 0x...=0x... 0x...=0x...
#   XFCC census 0x00820000..0x00821000: opened=.. fcff=.. mask8f=.. maskcf=..
#   XFCC census 0x008e1b00..0x008e1c00: opened=.. fcff=.. mask8f=.. maskcf=..
#   XFCC odd class 0x........ = 0x........      <- если встретится новый класс
build_one xfcc                -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DFCFF_SCAN

# E6 (2026-10-08) - проверка отчётчика селектора. САМЫЙ ДЕШЁВЫЙ ЭКСПЕРИМЕНТ
# ИЗ ВСЕХ: НОЛЬ новых записей.
#
#   Установлено: мы пишем SS0=0x88888888 в 0x82381C, а 0x82380C читается
#   0x00888888 и записи не принимает - похоже на схему "команда + отчётчик".
#   Тот же вид у селектора: пишем 0x823830=0x4, а 0x823834 стабильно 0x3.
#
#   Гипотеза: 0x823834 - отчётчик активного бина графики. Если он станет 0x4,
#   то мы (а) понимаем механизм GFX_SPEED_SELECT правильно и (б) получаем
#   ORACLE: способ узнать вступивший бин чтением регистра, вместо запуска
#   игры и замера fps. Сегодня другого способа нет.
#
#   Селекторы и так пишутся штатным путём в каждом прогоне, поэтому здесь
#   добавлены ТОЛЬКО ЧТЕНИЯ: 21 регистр до записи и 21 после. Секунды,
#   ноль риска, отката не требует.
#
#   Печатаются только ИЗМЕНИВШИЕСЯ регистры: иначе 42 строки шума вместо
#   двух. Плюс FTPO5 отвечает на вопрос A2 напрямую, без интерпретаций.
build_one oracle              -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DFUSE_ORACLE

# E7 (2026-10-08) - тот же oracle, но на НЕРАБОЧИХ значениях селектора.
#
#   Установлено прогоном oracle: 0x823834 жива и связана с записью
#   селектора (3 -> 0 при записи 0x4), но НЕ повторяет его значение,
#   то есть это не эхо. Два возможных прочтения:
#     "флаг engaged" - 3 означает "стоковый режим", 0 означает "override
#                      применён"; тогда 0x823834 годится для проверки,
#                      что запись вступила, но ничего не говорит о том,
#                      осмысленно ли значение;
#     "различитель кодировок" - при бессмысленном значении регистр
#                      покажет не 0. Тогда лестницу 0x0..0xFF можно
#                      перебирать ЧТЕНИЕМ одного регистра, без игр и без
#                      замера fps, и тратить перезагрузку только на
#                      действительно перспектные значения.
#
#   Второе прочтение - практическая находка всего проекта: сейчас лестница
#   из восьми значений намерена восемью перезагрузками с ручным замером
#   fps в игре.
#
#   Что добавляет сборка: ноль записей сверх штатного пути селекторов.
#   Оба значения берутся из УЖЕ СУЩЕСТВУЮЩЕГО рычага GFX_SPEED_SEL_VALUE.
build_one gfxsel0x6_oracle    -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DFUSE_ORACLE \
                              -DGFX_SPEED_SEL_VALUE=0x6
build_one gfxsel0x7_oracle    -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DFUSE_ORACLE \
                              -DGFX_SPEED_SEL_VALUE=0x7

# E8 (2026-10-08) - ШАГ A: решающий прогон между двумя моделями 0x823834.
#
#   Установлено прогонами 0x4/0x6/0x7: CAND-ID идёт 3->0, 3->2, 3->3,
#   то есть градация. Но ровно те же три точки попадают под
#   cand = sel - 4, и это арифметика, а не градация. Обе модели
#   различаются ТОЛЬКО на значениях ниже 0x4:
#       селектор 0x3 (измерен как 9 fps, то есть базовый уровень)
#         градация    ждёт cand = 3
#         арифметика  ждёт cand = -1, то есть мусор вида 0xFFFFFFFF
#
#   Стоимость нулевая: значение 0x3 уже измерено игрой как 9 fps, так
#   что прогон не добавляет новой ручной работы. Риск нулевой - все
#   записи штатные.
#
#   Косвенный довод в пользу градации: в стоке cand не следует за sel
#   (стоковый sel был 0 в прогоне 0x7 и 3 в прогоне 0x6, а cand = 3 в
#   обоих). При арифметике стоковый sel=0 дал бы -4. Это довод, а не
#   доказательство: стоковое состояние не обязано обновляться по тому
#   же правилу.
#
#   Если подтвердится градация, следующий шаг - свип 0x8..0xFF (поле
#   может быть шире трёх бит), и тогда лестницу можно перебирать
#   чтением одного регистра. Если подтвердится арифметика, свип
#   неинформативен и тратить на него 256 записей нельзя.
build_one gfxsel_0x3_oracle   -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DFUSE_ORACLE \
                              -DGFX_SPEED_SEL_VALUE=0x3

# E9 (2026-10-08) - ШАГ B: проверка ширины поля селектора одной записью.
#
#   Шаг A показал, что CAND-ID градуирован, а не арифметика sel-4.
#   Из этого следует новая возможность: поле может быть ШИРЕ трёх бит,
#   а этого никто никогда не проверял. Трёхбитность была утверждением,
#   которое я сам же зашил в статический assert в unlock_v2.c, выведенный
#   из факта "мы перебрали восемь значений". Перебор не доказывает
#   границу - он доказывает только, что внутри неё есть восемь значений.
#
#   Поэтому сначала ОДНА запись 0x8, а не свип 0x8..0xFF. Она отвечает
#   сразу на оба вопроса и стоит одну запись вместо 256:
#     - держится ли значение в 0x823830 после записи 0x8;
#     - во что становится CAND-ID в 0x823834.
#
#   Исходы и что из них следует:
#     0x8 НЕ застрял (readback != 8)  -> поле трёхбитное. Лестница закрыта
#                                         окончательно, остаётся C3.
#     застрял и CAND-ID = 0           -> значение ЛУЧШЕ 0x4. Цель проекта.
#     застрял и CAND-ID = 3           -> поле шире, но вовлечённости нет;
#                                         тогда свип оправдан.
#     застрял и иное                  -> поле шире, есть ступени между.
#
#   Риск нулевой: если поле трёхбитное, железо отмаскирует 0x8 в 0, а 0x0 -
#   это те же базовые 9 fps. Откат = перезагрузка.
#
#   Цель gfxsel_0x8_oracle УДАЛЕНА 2026-10-09 вместе с ослаблением проверки.
#   Шаг B выполнен: железо отмаскировало 0x8 в 0x0, поле измерено как
#   трёхбитное. Собирать 0x8 больше нельзя -- статическая проверка в
#   unlock_v2.c возвращена к 0x7 и отвергает это значение. Проверено сборкой:
#   с возвращённой проверкой RENDER_MATRIX=1 падает ровно на этой цели.
#   Отчёт о прогоне сохранён в POWER-SEARCH-LIST.md часть 9.

#   Последняя дыра шкалы: значение 0x5 никогда не снималось с CAND-ID.
#   В лестнице оно есть (RENDER-LIMITS.md §3, 26 fps по замеру пользователя),
#   но машинного признака для него нет, то есть строка градации неполна.
#   Предсказание модели: CAND-ID = 1 (0x4 -> 0, 0x6 -> 2, 0x7 -> 3).
#   На решения уже не влияет, это заполнение шкалы.
build_one gfxsel_0x5_oracle   -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DFUSE_ORACLE \
                              -DGFX_SPEED_SEL_VALUE=0x5

#   СКАН ОКНА SM: сколько юнитов реально отвечает живым значением, в
#   отличие от заявленного multiProcessorCount. Только чтение, записи в
#   железо нет, откат = перезагрузка. Нужно потому, что «урезанный
#   кристалл, 30 SM» держится на трёх представлениях ОДНОГО заявленного
#   поля (multiProcessorCount, GPU-Z Shaders 3840, NVAPI), то есть это
#   один источник, а не три независимых. Часть 11 §5 признаёт, что
#   сколько SM реально отдаёт драйвер, никто не считал.
#
#   Критерий один, и оба исхода полезны:
#     больше 30 -> гипотеза «урезанный кристалл» опровергнута, часть
#                   кремния физически есть, но выключена. Косвенно за это
#                   говорит 30/48 x 230 Вт = 143,75 Вт против наших
#                   133 Вт в игре;
#     ровно 30  -> вопрос закрыт окончательно.
#
#   Стоимость: 512 итераций x 4 регистра, единицы миллисекунд.
build_one smacf               -DRELEASE_BUILD -DMULTI_CARD -DPCIE_GEN2_REJOIN \
                              -DFULL_NOGEN2 -DGEN2_LINK_TRY -DRENDER_MASKS \
                              -DCHIP_SIZE_SCAN=1 -DFUSE_ORACLE \
                              -DSM_ACF=1
fi

# Баннер печатает md5 и размер, посчитанные по только что собранному файлу.
# Раньше здесь стоял зашитый DEE0BAAB — отпечаток тега rollback-2026-10-01, то
# есть v3.15. Сборка не переставала быть правильной, но баннер объявлял её
# скомпрометированной: «если не DEE0BAAB — откат скомпрометирован». Проверка
# была тождественно ложной и всё равно выглядела как проверка.
OUT_MD5=$(md5sum unlock_v3r.efi | cut -d' ' -f1)
OUT_SZ=$(stat -c%s unlock_v3r.efi)

cat <<EOF

================================================================================
Deploy to USB as FAT32/EFI/BOOT/BOOTX64.EFI.
gsp_ga10x.bin is not required: GSP_FW_LBA=0 and the loader never reads it.

  ЕДИНСТВЕННЫЙ БИНАРНИК:  unlock_v3r.efi
      md5 $OUT_MD5, $OUT_SZ байт
      compute x11.25 (pp512) + графика, Cyberpunk 2077 50 fps / 135 Вт

  Это одновременно и то, что прошивается, и ОТКАТ. Отдельной откатной сборки
  больше нет и не должно появляться: compute-only вариант unlock_v3n удалён
  2026-10-01 именно потому, что его присутствие рядом с рабочим уже один раз
  привело к прошивке без графики — compute при этом работал, и выглядело всё
  исправно.

  ПРОВЕРЬТЕ md5 ПЕРЕД ЗАПИСЬЮ — сверьте его с файлом на флешке. НЕ СВЕРЯЙТЕ
  его с отпечатком, зашитым в исходники: баннер печатает md5, посчитанный по
  только что собранному файлу, так что расхождение означает, что записан не
  тот файл (BUILDING.md §6.0).

  Проверенные НА ЖЕЛЕЗЕ отпечатки (сверять надо с этими, а не с баннером):
      3c076af7cf7c2bda65fda01f7678982c   тег rollback-2026-10-10, gcc-12, 4 894 мс;
                                        приёмка код 0, GEN2C пишет cap@0x78
2abf59a0d147b9d5744cfbec5d58ec65   v3.40, 2 маски рендера, 8 470 / 8 451 мс
      67f7b5a84f8efeba5a4718004b0589ed   v3.39, 8 масок рендера, 15 964 / 15 958 мс
      DEE0BAAB1B7C222399C091EAD15D071B   v3.15, тег rollback-2026-10-01

  Настоящий откат — git, а не замороженный бинарник:
      git revert <коммит этого изменения>
      git checkout rollback-2026-10-01 && bash build.sh   ->  DEE0BAAB…

Весь цикл сборки, записи и проверки — одной командой:
    powershell -ExecutionPolicy Bypass -File out\flash-build.ps1
================================================================================
EOF
