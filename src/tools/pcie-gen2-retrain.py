#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""pcie-gen2-retrain.py — Gen2-проба из работающей Windows (эксперимент G4).

Зачем: вся серия E-A…E-P шла pre-OS из EFI. Оба рабочих внешних рецепта
(TU102 xrip#78, GA102 iatethelogs/Zagitta) делают Gen2 ПОСЛЕ загрузки ОС и
привязки драйвера; GSP-RM при init перепрограммирует линк в Gen1, поэтому
post-OS путь на 70HX вообще не проверялся. Этот инструмент делает ровно
post-OS последовательность с readback на каждом шаге, чтобы было видно,
где именно цепь рвётся:

  0. дамп обоих концов (LNKCAP/LNKCAP2/LNKCTL2/LNKSTA/LNKSTA2);
  1. BAR0 policy set через ThrottleStop (physmem): PRIV_MISC_1 биты
     11,13=1/12,14=0, CYA_0 bit2=0, LINK_CONFIG_0 MAX_RATE=2,
     VSEC_HIERARCHY bit12=0, XP3G OVR0=1/VAL0=0.
     PL_LINK_RATE НЕ пишется (рабочие GA102/GA100 рецепты его не пишут,
     а его биты 20/16 — латчи adoption-кика);
  2. TLS=2 на GPU и мосту через PCI config (WinRing0), retrain с моста;
  3. опрос LNKSTA 10 с;
  4. кик LTSSM 0x8872C=6 (adoption), readback LNKCAP;
  5. ещё retrain + опрос.

Без --apply — только чтение (шаг 0). Перед --apply владелец делает
D3→D0 цикл устройства (pnputil /device disable+enable или Диспетчер
устройств) и ждёт ~20 с после bind драйвера — precondition из xrip#78.

ABI: WinRing0 IOCTL_OLS_WRITE_PCI_CONFIG 0x852, вход
{PciAddress, PciOffset, Data[]} (HardwareMonitor WinRing0 OlsDef.h);
ThrottleStop запись 0x8000649C, вход {physAddr u64, data} (xrip tsdrv.go,
как в bar0-read.py). Службы ставятся и удаляются в finally.

Запуск (администратор):
  python src\\tools\\pcie-gen2-retrain.py -Driver <WinRing0x64.sys> \
      -TsDriver <ThrottleStop.sys> -Bdf 01:00.0 --apply --d3done
"""
import argparse
import ctypes
import importlib.util
import os
import struct
import subprocess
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
IOCTL_TS_WRITE = 0x8000649C
GENERIC_RW = 0xC0000000
OPEN_EXISTING = 3


def wr32_cfg(w, bdf, reg, value):
    ib = struct.pack("<III", bdf, reg, value)
    got = ctypes.c_ulong(0)
    ok = w.k32.DeviceIoControl(w.h, IOCTL_WRITE_PCI, ib, len(ib),
                               None, 0, ctypes.byref(got), None)
    if not ok:
        raise OSError("WRITE_PCI reg=0x%02x: winerr=%d"
                      % (reg, ctypes.get_last_error()))


def find_pcie_cap(w, bdf):
    cap = w.rd32(bdf, 0x34) & 0xFF
    seen = set()
    while 0x40 <= cap <= 0xFF and cap not in seen:
        seen.add(cap)
        dw = w.rd32(bdf, cap & ~3)
        off = cap & 3
        cid = (dw >> (off * 8)) & 0xFF
        if cid == 0x10:
            return cap
        cap = (dw >> (off * 8 + 8)) & 0xFF
    return None


def dump_end(w, bdf, label):
    cap = find_pcie_cap(w, bdf)
    if cap is None:
        print("%s: PCIe cap NOT FOUND" % label)
        return None
    d = {r: w.rd32(bdf, cap + r) for r in (0x0C, 0x10, 0x12, 0x2C, 0x30, 0x32)}
    print("%s cap@0x%02X LNKCAP=0x%08X SLS=%d | LNKSTA=0x%08X CLS=%d NLW=%d "
          "| LNKCAP2=0x%08X | LNKCTL2=0x%08X TLS=%d"
          % (label, cap, d[0x0C], d[0x0C] & 0xF, d[0x12], d[0x12] & 0xF,
             (d[0x12] >> 4) & 0x3F, d[0x2C], d[0x30], d[0x30] & 0xF))
    return cap, d


def sc(*args):
    return subprocess.run(("sc",) + args, capture_output=True, text=True)


class ThrottleStop:
    """physmem read+write (write нужен только под --apply)."""

    def __init__(self, driver):
        self.driver = driver
        self.created = False
        q = sc("query", "ThrottleStop")
        if q.returncode != 0:  # не по строке: русская sc пишет иначе
            r = sc("create", "ThrottleStop", "type=", "kernel",
                   "start=", "demand", "binPath=", driver)
            if r.returncode != 0:
                raise RuntimeError("sc create ThrottleStop: %s"
                                   % (r.stdout + r.stderr))
            r = sc("start", "ThrottleStop")
            if r.returncode != 0:
                raise RuntimeError("sc start ThrottleStop: %s"
                                   % (r.stdout + r.stderr))
            self.created = True
        self.k32 = ctypes.WinDLL("kernel32", use_last_error=True)
        self.k32.CreateFileW.restype = ctypes.c_void_p
        self.h = self.k32.CreateFileW("\\\\.\\ThrottleStop", GENERIC_RW, 0,
                                      None, OPEN_EXISTING, 0x80, None)
        if self.h == ctypes.c_void_p(-1).value or not self.h:
            raise OSError("ThrottleStop device: winerr=%d"
                          % ctypes.get_last_error())

    def read32(self, phys):
        ib = struct.pack("<Q", phys)
        ob = ctypes.create_string_buffer(4)
        got = ctypes.c_ulong(0)
        ok = self.k32.DeviceIoControl(self.h, 0x80006498, ib, len(ib),
                                      ob, 4, ctypes.byref(got), None)
        if not ok:
            raise OSError("TS read phys=0x%x winerr=%d"
                          % (phys, ctypes.get_last_error()))
        return struct.unpack("<I", ob.raw)[0]

    def write32(self, phys, value):
        ib = struct.pack("<QI", phys, value)
        got = ctypes.c_ulong(0)
        ok = self.k32.DeviceIoControl(self.h, IOCTL_TS_WRITE, ib, len(ib),
                                      None, 0, ctypes.byref(got), None)
        if not ok:
            raise OSError("TS write phys=0x%x winerr=%d"
                          % (phys, ctypes.get_last_error()))

    def close(self):
        if self.h:
            self.k32.CloseHandle(self.h)
        if self.created:
            sc("stop", "ThrottleStop")
            sc("delete", "ThrottleStop")
            print("[drv] служба ThrottleStop удалена")


# BAR0 policy (xrip Gen2 set минус PL_LINK_RATE): (off, name, fn(old)->new)
POLICY = [
    (0x0008841C, "PRIV_MISC_1",
     lambda v: (v | (1 << 11) | (1 << 13)) & ~(1 << 12) & ~(1 << 14)),
    (0x0008C2C0, "CYA_0", lambda v: v & ~(1 << 2)),
    (0x0008C040, "LINK_CONFIG_0_MAXRATE2",
     lambda v: (v & ~(3 << 18)) | (2 << 18)),
    (0x00088610, "VSEC_HIERARCHY", lambda v: v & ~(1 << 12)),
    (0x0008E120, "XP3G_VAL0", lambda v: 0),
    (0x0008E110, "XP3G_OVR0", lambda v: 1),
]


def bar0_policy(ts, base, apply):
    for off, name, fn in POLICY:
        old = ts.read32(base + off)
        new = fn(old)
        if not apply:
            print("BAR0 0x%08X %-22s = 0x%08X (план 0x%08X) [dry]"
                  % (off, name, old, new))
            continue
        ts.write32(base + off, new)
        time.sleep(0.05)
        got = ts.read32(base + off)
        print("BAR0 0x%08X %-22s 0x%08X -> 0x%08X readback=0x%08X %s"
              % (off, name, old, new, got,
                 "STUCK" if got == new else "DROPPED/DIFF"))


def retrain_and_poll(w, gpu_cap, br_bdf, br_cap, tag, tries=1):
    for t in range(tries):
        # Retrain Link bit5 в LNKCTL моста (RMW, бит сбросится железом сам)
        ctl = w.rd32(br_bdf, br_cap + 0x10) & 0xFFFF
        wr32_cfg(w, br_bdf, br_cap + 0x10, ctl | 0x20)
        print("%s retrain #%d: bridge LNKCTL 0x%04X -> 0x%04X"
              % (tag, t + 1, ctl, ctl | 0x20))
        for i in range(40):
            time.sleep(0.25)
            sta = w.rd32(gpu_bdf_global, gpu_cap + 0x12)
            if (sta & 0xF) != 1 or i in (0, 3, 9, 39):
                print("  poll %d: GPU LNKSTA=0x%08X CLS=%d NLW=%d"
                      % (i, sta, sta & 0xF, (sta >> 4) & 0x3F))
            if (sta & 0xF) >= 2:
                print("  *** LINK SPEED >= Gen2 ***")
                return sta
    return w.rd32(gpu_bdf_global, gpu_cap + 0x12)


gpu_bdf_global = 0


def main():
    global gpu_bdf_global
    ap = argparse.ArgumentParser(description="Gen2 post-OS probe (config+BAR0)")
    ap.add_argument("-Driver", required=True, help="WinRing0x64.sys")
    ap.add_argument("-TsDriver", default="", help="ThrottleStop.sys (BAR0)")
    ap.add_argument("-Bdf", default="01:00.0")
    ap.add_argument("-BridgeBdf", default="",
                    help="BDF апстрим-моста, если поиск не находит (напр. 00:1b.0)")
    ap.add_argument("--apply", action="store_true", help="реально писать")
    ap.add_argument("--d3done", action="store_true",
                    help="D3->D0 цикл устройства уже сделан, драйвер осел")
    ap.add_argument("--kick", action="store_true",
                    help="после первого retrain сделать кик 0x8872C=6")
    a = ap.parse_args()

    pcd = load_pcd()
    gpu_bdf = pcd.parse_bdf(a.Bdf)
    gpu_bdf_global = gpu_bdf

    created = pcd.install_driver(a.Driver)
    ts = None
    try:
        w = pcd.WinRing0(a.Driver)
        try:
            print("=== шаг 0: состояние обоих концов ===")
            g = dump_end(w, gpu_bdf, "GPU   ")
            if a.BridgeBdf:
                br_bdf = pcd.parse_bdf(a.BridgeBdf)
            else:
                br_bdf = pcd.find_upstream(w, gpu_bdf >> 8)
            if br_bdf is None:
                print("UPSTREAM: мост не найден — retrain невозможен "
                      "(передать -BridgeBdf вручную)")
                return 2
            b = dump_end(w, br_bdf, "BRIDGE")
            if g is None or b is None:
                print("нет PCIe cap на одном из концов — стоп")
                return 2
            gcap, _ = g
            bcap, _ = b

            base = None
            if a.TsDriver:
                ts = ThrottleStop(a.TsDriver)
                raw = w.rd32(gpu_bdf, 0x10)
                base = raw & 0xFFFFFFF0
                print("\nBAR0 базис = 0x%08X" % base)
                print("PL_LINK_RATE (латчи!) = 0x%08X"
                      % ts.read32(base + 0x0008C1C0))
                print("=== шаг 1: BAR0 policy ===")
                bar0_policy(ts, base, a.apply)
            else:
                print("\n-TsDriver не дан: BAR0 policy/kick пропускаются")

            if not a.apply:
                print("\nDRY-RUN: config не писался. --apply --d3done — писать.")
                return 0
            if not a.d3done:
                print("\nОТКАЗ: --apply требует --d3done (сначала D3->D0 "
                      "цикл устройства, precondition xrip#78).")
                return 2

            print("\n=== шаг 2: TLS=2 оба конца + retrain ===")
            for name, bdf_, cap in (("GPU", gpu_bdf, gcap),
                                    ("BRIDGE", br_bdf, bcap)):
                old = w.rd32(bdf_, cap + 0x30)
                new = (old & ~0xFFFF) | ((old & 0xFFFF & ~0xF) | 2)
                wr32_cfg(w, bdf_, cap + 0x30, new)
                time.sleep(0.2)
                got = w.rd32(bdf_, cap + 0x30)
                print("%s LNKCTL2 0x%08X -> 0x%08X readback=0x%08X %s"
                      % (name, old, new, got,
                         "OK" if (got & 0xF) == 2 else "DIFF"))

            sta = retrain_and_poll(w, gcap, br_bdf, bcap, "step2")
            if (sta & 0xF) >= 2:
                print("ВЕРДИКТ: Gen2 поднялся шагом 2 (без кика).")
                return 0

            if a.kick and ts is not None:
                print("\n=== шаг 4: adoption-кик 0x8872C=6 ===")
                print("PL_LINK_RATE перед киком = 0x%08X (биты 20/16 должны "
                      "быть 0)" % ts.read32(base + 0x0008C1C0))
                ts.write32(base + 0x0008872C, 6)
                time.sleep(0.3)
                print("0x8872C readback = 0x%08X"
                      % ts.read32(base + 0x0008872C))
                print("LINK_CAP после кика = 0x%08X, LINK_CAP2 = 0x%08X"
                      % (ts.read32(base + 0x00088084),
                         ts.read32(base + 0x000880A4)))
                sta = retrain_and_poll(w, gcap, br_bdf, bcap, "step4")
                if (sta & 0xF) >= 2:
                    print("ВЕРДИКТ: Gen2 поднялся после кика (adoption).")
                    return 0

            print("\nВЕРДИКТ: линк остался CLS=%d — цепь разорвана выше "
                  "(см. readback'и шагов)" % (sta & 0xF))
            dump_end(w, gpu_bdf, "GPU FIN")
            return 3
        finally:
            w.close()
    finally:
        if ts is not None:
            ts.close()
        pcd.remove_driver(created)


if __name__ == "__main__":
    sys.exit(main())
