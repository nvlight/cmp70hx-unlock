#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""gpu-retrain-probe.py — Retrain Link со стороны endpoint (GPU), не моста.

В EFI (E-K) запись бита 5 в GPU LNKCTL отвергалась; post-OS не проверялось.
Без --apply только чтение. Write: LNKCTL(cap+0x10) |= 0x20, опрос LNKSTA.

Запуск:  python gpu-retrain-probe.py -Driver <WinRing0x64.sys> --apply
"""
import argparse
import ctypes
import importlib.util
import os
import struct
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))


def load_pcd():
    spec = importlib.util.spec_from_file_location(
        "pcd", os.path.join(HERE, "pci-config-dump.py"))
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


IOCTL_WRITE_PCI = (40000 << 16) | (2 << 14) | (0x852 << 2)


def wr32_cfg(w, bdf, reg, value):
    ib = struct.pack("<III", bdf, reg, value)
    got = ctypes.c_ulong(0)
    ok = w.k32.DeviceIoControl(w.h, IOCTL_WRITE_PCI, ib, len(ib),
                               None, 0, ctypes.byref(got), None)
    if not ok:
        raise OSError("WRITE_PCI reg=0x%02x winerr=%d"
                      % (reg, ctypes.get_last_error()))


def find_cap(w, bdf):
    cap = w.rd32(bdf, 0x34) & 0xFF
    seen = set()
    while 0x40 <= cap <= 0xFF and cap not in seen:
        seen.add(cap)
        dw = w.rd32(bdf, cap & ~3)
        off = cap & 3
        if ((dw >> (off * 8)) & 0xFF) == 0x10:
            return cap
        cap = (dw >> (off * 8 + 8)) & 0xFF
    return None


def main():
    ap = argparse.ArgumentParser(description="GPU-side retrain probe")
    ap.add_argument("-Driver", required=True, help="WinRing0x64.sys")
    ap.add_argument("-Bdf", default="01:00.0")
    ap.add_argument("--apply", action="store_true", help="реально писать")
    a = ap.parse_args()

    pcd = load_pcd()
    bdf = pcd.parse_bdf(a.Bdf)
    created = pcd.install_driver(a.Driver)
    try:
        w = pcd.WinRing0(a.Driver)
        try:
            cap = find_cap(w, bdf)
            print("cap@0x%02X" % cap)
            sta0 = w.rd32(bdf, cap + 0x12)
            print("LNKSTA before = 0x%08X CLS=%d NLW=%d"
                  % (sta0, sta0 & 0xF, (sta0 >> 4) & 0x3F))
            ctl = w.rd32(bdf, cap + 0x10)
            print("LNKCTL before = 0x%08X" % ctl)
            if not a.apply:
                print("DRY-RUN: --apply писать бит5 в GPU LNKCTL")
                return 0
            wr32_cfg(w, bdf, cap + 0x10, ctl | 0x20)
            time.sleep(0.2)
            got = w.rd32(bdf, cap + 0x10)
            print("LNKCTL after |=0x20: readback=0x%08X bit5=%d"
                  % (got, (got >> 5) & 1))
            for i in range(40):
                time.sleep(0.25)
                sta = w.rd32(bdf, cap + 0x12)
                if (sta & 0xF) >= 2:
                    print("*** Gen2! poll %d LNKSTA=0x%08X" % (i, sta))
                    return 0
                if i in (0, 3, 9, 39):
                    print("  poll %d LNKSTA=0x%08X CLS=%d"
                          % (i, sta, sta & 0xF))
            print("ВЕРДИКТ: GPU-side retrain не поднял скорость (CLS=%d)"
                  % (sta & 0xF))
            return 3
        finally:
            w.close()
    finally:
        pcd.remove_driver(created)


if __name__ == "__main__":
    sys.exit(main())
