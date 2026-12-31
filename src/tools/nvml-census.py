#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""nvml-census.py — read-only NVML census карты (шаг 0 ресёрча 2026-12-30).

Отвечает на три вопроса без единой записи в железо/драйвер:
  1. VF-offset: `nvmlDeviceGetGpcClkMinMaxVfOffset` — диапазон, отличный от
     [0..0], открывает OC/undervolt-ветку (прецедент 170HX); [0..0] — ветка
     закрыта VBIOS (freqDelta=0).
  2. Потолки: PowerManagementLimitConstraints, MaxCustomerBoostClock,
     SupportedGraphicsClocks, locked clocks.
  3. Текущее состояние линка/частот/троттлинга для baseline.

Библиотека: nvml.dll (Windows) / libnvidia-ml.so.1 (Linux), ctypes, pynvml
не требуется. Все вызовы — GET; Set* в файле нет намеренно.

Запуск:  python src\\tools\\nvml-census.py [-Index 0]
"""
import argparse
import ctypes
import sys

NVML_SUCCESS = 0
NVML_ERROR_INSUFFICIENT_SIZE = 6

CLOCK_TYPE_GRAPHICS = 0
CLOCK_TYPE_SM = 1
CLOCK_TYPE_MEM = 2

ERR = {
    0: "SUCCESS", 1: "UNINITIALIZED", 2: "INVALID_ARGUMENT",
    3: "NOT_SUPPORTED", 4: "NO_PERMISSION", 5: "NOT_FOUND",
    6: "INSUFFICIENT_SIZE", 7: "DRIVER_NOT_LOADED", 8: "TIMEOUT",
    9: "IRQ", 10: "LIBRARY_NOT_FOUND", 11: "NO_DATA",
    12: "TOTAL_EK", 13: "UNKNOWN",
}


def load_nvml():
    if sys.platform.startswith("win"):
        return ctypes.WinDLL("nvml.dll")
    return ctypes.CDLL("libnvidia-ml.so.1")


class Nvml:
    def __init__(self):
        self.lib = load_nvml()
        self.rc_name = {}
        self._prep()
        rc = self.lib.nvmlInit_v2()
        if rc != NVML_SUCCESS:
            raise RuntimeError("nvmlInit_v2 -> %d (%s)"
                               % (rc, ERR.get(rc, "?")))

    def _prep(self):
        L = self.lib
        L.nvmlInit_v2.restype = ctypes.c_int
        L.nvmlDeviceGetCount_v2.argtypes = [ctypes.POINTER(ctypes.c_uint)]
        L.nvmlDeviceGetCount_v2.restype = ctypes.c_int
        L.nvmlDeviceGetHandleByIndex_v2.argtypes = [
            ctypes.c_uint, ctypes.POINTER(ctypes.c_void_p)]
        L.nvmlDeviceGetHandleByIndex_v2.restype = ctypes.c_int
        L.nvmlDeviceGetName.argtypes = [
            ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint]
        L.nvmlDeviceGetName.restype = ctypes.c_int
        U = ctypes.POINTER(ctypes.c_uint)
        I = ctypes.POINTER(ctypes.c_int)
        for fn, args in (
            ("nvmlDeviceGetPowerManagementLimitConstraints",
             [ctypes.c_void_p, U, U, U]),
            ("nvmlDeviceGetPowerManagementLimit", [ctypes.c_void_p, U]),
            ("nvmlDeviceGetPowerUsage", [ctypes.c_void_p, U]),
            ("nvmlDeviceGetMaxPcieLinkGeneration", [ctypes.c_void_p, U]),
            ("nvmlDeviceGetCurrPcieLinkGeneration", [ctypes.c_void_p, U]),
            ("nvmlDeviceGetMaxPcieLinkWidth", [ctypes.c_void_p, U]),
            ("nvmlDeviceGetCurrPcieLinkWidth", [ctypes.c_void_p, U]),
            ("nvmlDeviceGetTemperature", [ctypes.c_void_p, ctypes.c_int, I]),
            ("nvmlDeviceGetPerformanceState", [ctypes.c_void_p, I]),
            ("nvmlDeviceGetGpuLockedClocks", [ctypes.c_void_p, U, U]),
            ("nvmlDeviceGetGpcClkMinMaxVfOffset", [ctypes.c_void_p, I, I]),
            ("nvmlDeviceGetPcieLinkGeneration", [ctypes.c_void_p, U]),
            ("nvmlDeviceGetPcieLinkWidth", [ctypes.c_void_p, U]),
        ):
            f = getattr(L, fn, None)
            if f is not None:
                f.argtypes = args
                f.restype = ctypes.c_int
        for fn in ("nvmlDeviceGetClockInfo", "nvmlDeviceGetMaxClockInfo",
                   "nvmlDeviceGetMaxCustomerBoostClock"):
            f = getattr(L, fn, None)
            if f is not None:
                f.argtypes = [ctypes.c_void_p, ctypes.c_int, U]
                f.restype = ctypes.c_int
        f = getattr(L, "nvmlDeviceGetSupportedGraphicsClocks", None)
        if f is not None:
            f.argtypes = [ctypes.c_void_p, ctypes.c_int, U,
                          ctypes.POINTER(ctypes.c_uint)]
            f.restype = ctypes.c_int
        f = getattr(L, "nvmlDeviceGetCurrentClockThrottleReasons", None)
        if f is not None:
            f.argtypes = [ctypes.c_void_p,
                          ctypes.POINTER(ctypes.c_ulonglong)]
            f.restype = ctypes.c_int

    def handle(self, idx):
        h = ctypes.c_void_p()
        rc = self.lib.nvmlDeviceGetHandleByIndex_v2(idx, ctypes.byref(h))
        if rc != NVML_SUCCESS:
            raise RuntimeError("GetHandleByIndex(%d) -> %d" % (idx, rc))
        return h

    def name(self, h):
        buf = ctypes.create_string_buffer(64)
        rc = self.lib.nvmlDeviceGetName(h, buf, len(buf))
        return buf.value.decode("utf-8", "replace") if rc == 0 else \
            "<rc=%d>" % rc

    def one(self, fn_name, h, *pre, **kw):
        """Вызов вида fn(handle, *pre, &out) -> (rc, value)."""
        f = getattr(self.lib, fn_name, None)
        if f is None:
            return -1, None
        out = kw.get("out", ctypes.c_uint)(0)
        rc = f(h, *pre, ctypes.byref(out))
        return rc, out.value

    def show(self, label, rc, val, fmt="%s"):
        if val is None or rc != NVML_SUCCESS:
            print("  %-44s НЕДОСТУПНО (rc=%d %s)"
                  % (label, rc, ERR.get(rc, "?")))
        else:
            print("  %-44s %s" % (label, fmt % val))


def main():
    ap = argparse.ArgumentParser(description="read-only NVML census")
    ap.add_argument("-Index", type=int, default=0, help="индекс устройства")
    a = ap.parse_args()

    nv = Nvml()
    count = ctypes.c_uint(0)
    rc = nv.lib.nvmlDeviceGetCount_v2(ctypes.byref(count))
    print("устройств NVML: %d (rc=%d)" % (count.value, rc))
    h = nv.handle(a.Index)
    print("устройство [%d]: %s" % (a.Index, nv.name(h)))
    print()

    print("== VF-offset (главный вопрос) ==")
    f = getattr(nv.lib, "nvmlDeviceGetGpcClkMinMaxVfOffset", None)
    if f is None:
        print("  GetGpcClkMinMaxVfOffset: символа в библиотеке нет")
    else:
        lo, hi = ctypes.c_int(0), ctypes.c_int(0)
        rc = f(h, ctypes.byref(lo), ctypes.byref(hi))
        if rc == NVML_SUCCESS:
            print("  GpcClk VfOffset диапазон: [%+d .. %+d] МГц"
                  % (lo.value, hi.value))
            if lo.value == 0 and hi.value == 0:
                print("  ИТОГ: [0..0] — VBIOS/VF-таблица карту не отпускает;")
                print("        Windows OC-ветка закрыта, смотреть Linux nvdriver.")
            else:
                print("  ИТОГ: диапазон ненулевой — VF-offset кандидат жив;")
                print("        перед любыми сдвигами квалификация pattern-sweep.")
        else:
            print("  GetGpcClkMinMaxVfOffset rc=%d (%s) — не поддержано"
                  % (rc, ERR.get(rc, "?")))

    print("== clocks ==")
    for label, ctype in (("graphics", CLOCK_TYPE_GRAPHICS),
                         ("SM", CLOCK_TYPE_SM), ("mem", CLOCK_TYPE_MEM)):
        rc, v = nv.one("nvmlDeviceGetClockInfo", h, ctype)
        nv.show("ClockInfo %s" % label, rc, v, "%d МГц")
        rc, v = nv.one("nvmlDeviceGetMaxClockInfo", h, ctype)
        nv.show("MaxClockInfo %s" % label, rc, v, "%d МГц")
        rc, v = nv.one("nvmlDeviceGetMaxCustomerBoostClock", h, ctype)
        nv.show("MaxCustomerBoostClock %s" % label, rc, v, "%d МГц")

    fu = getattr(nv.lib, "nvmlDeviceGetSupportedClocks", None)
    if fu is not None:
        fu.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int,
                       ctypes.POINTER(ctypes.c_uint),
                       ctypes.POINTER(ctypes.c_uint)]
        fu.restype = ctypes.c_int
        for label, ctype in (("graphics", CLOCK_TYPE_GRAPHICS),
                             ("SM", CLOCK_TYPE_SM)):
            arr = (ctypes.c_uint * 1024)()
            cnt = ctypes.c_uint(1024)
            rc = fu(h, ctype, 0, ctypes.byref(cnt), arr)
            if rc == NVML_SUCCESS and cnt.value:
                vals = sorted(arr[:cnt.value], reverse=True)
                print("  SupportedClocks(unified) %-33s n=%d max=%d МГц"
                      % (label, cnt.value, vals[0]))
            else:
                print("  SupportedClocks(unified) %-33s rc=%d (%s)"
                      % (label, rc, ERR.get(rc, "?")))
    f = getattr(nv.lib, "nvmlDeviceGetSupportedGraphicsClocks", None)
    if f is not None:
        for label, ctype in (("graphics", CLOCK_TYPE_GRAPHICS),
                             ("SM", CLOCK_TYPE_SM)):
            arr = (ctypes.c_uint * 1024)()
            cnt = ctypes.c_uint(1024)
            rc = f(h, ctype, ctypes.byref(cnt), arr)
            if rc == NVML_SUCCESS and cnt.value:
                vals = sorted(arr[:cnt.value], reverse=True)
                print("  SupportedClocks %-30s n=%d max=%d МГц"
                      % (label, cnt.value, vals[0]))
            else:
                print("  SupportedClocks %-30s rc=%d (%s) n=%d"
                      % (label, rc, ERR.get(rc, "?"), cnt.value))

    fl = getattr(nv.lib, "nvmlDeviceGetGpuLockedClocks", None)
    if fl is not None:
        lo, hi = ctypes.c_uint(0), ctypes.c_uint(0)
        rc = fl(h, ctypes.byref(lo), ctypes.byref(hi))
        print("  LockedClocks: %s МГц" % ("%d..%d" % (lo.value, hi.value)
              if rc == 0 else "нет (rc=%d)" % rc))
    else:
        print("  LockedClocks: символа в этой NVML нет")

    print("== power ==")
    f = getattr(nv.lib, "nvmlDeviceGetPowerManagementLimitConstraints", None)
    if f is not None:
        mn, mx, df = ctypes.c_uint(0), ctypes.c_uint(0), ctypes.c_uint(0)
        rc = f(h, ctypes.byref(mn), ctypes.byref(mx), ctypes.byref(df))
        if rc == NVML_SUCCESS:
            print("  PowerLimits min/max/default: %d / %d / %d мВт"
                  % (mn.value, mx.value, df.value))
            if mx.value == df.value:
                print("  ИТОГ: потолок выше дефолта NVML не предлагает.")
        else:
            print("  PowerLimits rc=%d (%s)" % (rc, ERR.get(rc, "?")))
    rc, v = nv.one("nvmlDeviceGetPowerManagementLimit", h)
    nv.show("PowerManagementLimit (текущий)", rc, v, "%d мВт")
    rc, v = nv.one("nvmlDeviceGetPowerUsage", h)
    nv.show("Power draw сейчас", rc, v, "%d мВт")

    print("== PCIe / состояние ==")
    rc, v = nv.one("nvmlDeviceGetCurrPcieLinkGeneration", h)
    nv.show("PcieLinkGeneration current", rc, v, "%d")
    rc, v = nv.one("nvmlDeviceGetMaxPcieLinkGeneration", h)
    nv.show("PcieLinkGeneration device max", rc, v, "%d")
    rc, v = nv.one("nvmlDeviceGetCurrPcieLinkWidth", h)
    nv.show("PcieLinkWidth current", rc, v, "%d lanes")
    rc, v = nv.one("nvmlDeviceGetMaxPcieLinkWidth", h)
    nv.show("PcieLinkWidth max", rc, v, "%d lanes")
    rc, v = nv.one("nvmlDeviceGetPerformanceState", h, out=ctypes.c_int)
    nv.show("PerformanceState (0=P0)", rc, v, "P%d")
    rc, v = nv.one("nvmlDeviceGetTemperature", h, 0, out=ctypes.c_int)
    nv.show("Temperature GPU", rc, v, "%d C")
    f = getattr(nv.lib, "nvmlDeviceGetCurrentClockThrottleReasons", None)
    if f is not None:
        bits = ctypes.c_ulonglong(0)
        rc = f(h, ctypes.byref(bits))
        print("  ClockThrottleReasons: %s (0x%016X)"
              % ("?" if rc else "ok", bits.value))
    print()
    print("Только чтение (GET). Записей в драйвер/железо не было.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
