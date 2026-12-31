#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""vf-offset-test.py — обратимая проверка NVML GPC VF-offset на CMP 70HX.

Шаг 1 из docs/GEN3-SM-RESEARCH-2026-12-30.md §3.1: диапазон на этой карте
[−1000..+1000] МГц. Здесь только вопрос «принимает ли драйвер запись и
отдаёт ли её обратно геттером» — не разгон. Без --apply ничего не пишется.

Порядок: current -> set(+N) -> readback + clocks/power -> set(0) -> verify.
Сброс в 0 — в finally: обрыв/исключение не должны оставлять сдвиг.
Прецедент 170HX (Consensus): >~+300 молчаливая порча данных под нагрузкой;
поэтому дефолт +100 и жёсткий отказ выше +300 без отдельного --force300.

Запуск:  python3 src/tools/vf-offset-test.py --apply --offset 100
"""
import argparse
import ctypes
import sys

ERR = {0: "SUCCESS", 1: "UNINITIALIZED", 2: "INVALID_ARGUMENT",
       3: "NOT_SUPPORTED", 4: "NO_PERMISSION", 5: "NOT_FOUND",
       6: "INSUFFICIENT_SIZE", 7: "DRIVER_NOT_LOADED", 11: "NO_DATA"}


def load():
    name = "nvml.dll" if sys.platform.startswith("win") else \
        "libnvidia-ml.so.1"
    L = ctypes.CDLL(name) if not sys.platform.startswith("win") else \
        ctypes.WinDLL(name)
    I = ctypes.POINTER(ctypes.c_int)
    U = ctypes.POINTER(ctypes.c_uint)
    L.nvmlInit_v2.restype = ctypes.c_int
    L.nvmlDeviceGetHandleByIndex_v2.argtypes = [ctypes.c_uint,
                                                ctypes.POINTER(ctypes.c_void_p)]
    L.nvmlDeviceGetHandleByIndex_v2.restype = ctypes.c_int
    f = L.nvmlDeviceGetGpcClkVfOffset
    f.argtypes = [ctypes.c_void_p, I]          # get: int*
    f.restype = ctypes.c_int
    f = L.nvmlDeviceSetGpcClkVfOffset
    f.argtypes = [ctypes.c_void_p, ctypes.c_int]  # set: значение, не указатель
    f.restype = ctypes.c_int
    f = getattr(L, "nvmlDeviceGetGpcClkMinMaxVfOffset", None)
    if f is not None:
        f.argtypes = [ctypes.c_void_p, I, I]
        f.restype = ctypes.c_int
    for fn in ("nvmlDeviceGetPowerUsage", "nvmlDeviceGetClockInfo",
               "nvmlDeviceGetMaxClockInfo"):
        f = getattr(L, fn, None)
        if f is not None:
            f.restype = ctypes.c_int
    return L


def get_off(L, h):
    v = ctypes.c_int(0)
    rc = L.nvmlDeviceGetGpcClkVfOffset(h, ctypes.byref(v))
    return rc, v.value


def set_off(L, h, val):
    return L.nvmlDeviceSetGpcClkVfOffset(h, ctypes.c_int(val))


def snapshot(L, h, tag):
    parts = []
    for fn, args in (("nvmlDeviceGetClockInfo", (1,)),
                     ("nvmlDeviceGetMaxClockInfo", (1,)),
                     ("nvmlDeviceGetPowerUsage", ())):
        f = getattr(L, fn, None)
        if f is None:
            continue
        out = ctypes.c_uint(0)
        rc = f(h, *args, ctypes.byref(out))
        parts.append("%s=%s" % (fn.replace("nvmlDeviceGet", ""),
                                out.value if rc == 0 else "rc%d" % rc))
    print("  [%s] %s" % (tag, "  ".join(parts)))


def main():
    ap = argparse.ArgumentParser(description="VF-offset: обратимый тест записи")
    ap.add_argument("--apply", action="store_true",
                    help="реально писать (без флага — только чтение)")
    ap.add_argument("--offset", type=int, default=100, help="МГц, дефолт +100")
    ap.add_argument("--force300", action="store_true",
                    help="разрешить |offset| > 300 (только с pattern-sweep)")
    ap.add_argument("-Index", type=int, default=0)
    a = ap.parse_args()

    L = load()
    rc = L.nvmlInit_v2()
    if rc != 0:
        print("nvmlInit_v2 rc=%d" % rc)
        return 2
    h = ctypes.c_void_p()
    rc = L.nvmlDeviceGetHandleByIndex_v2(a.Index, ctypes.byref(h))
    if rc != 0:
        print("GetHandleByIndex rc=%d" % rc)
        return 2

    f = getattr(L, "nvmlDeviceGetGpcClkMinMaxVfOffset", None)
    if f is not None:
        lo, hi = ctypes.c_int(0), ctypes.c_int(0)
        rc = f(h, ctypes.byref(lo), ctypes.byref(hi))
        print("диапазон VF-offset: [%+d..%+d] (rc=%d)"
              % (lo.value, hi.value, rc))

    rc, cur = get_off(L, h)
    print("текущий offset: %s (rc=%d %s)"
          % (cur if rc == 0 else "?", rc, ERR.get(rc, "?")))
    snapshot(L, h, "до")

    if not a.apply:
        print("DRY-RUN: запись не выполнялась. --apply --offset %d — писать."
              % a.offset)
        return 0
    if abs(a.offset) > 300 and not a.force300:
        print("ОТКАЗ: |offset|=%d > 300 без --force300 (порча данных на GA100 выше ~+300)."
              % abs(a.offset))
        return 2

    ok = False
    try:
        rc = set_off(L, h, a.offset)
        print("SetGpcClkVfOffset(%+d) -> rc=%d (%s)"
              % (a.offset, rc, ERR.get(rc, "?")))
        rc2, back = get_off(L, h)
        print("readback: %+d (rc=%d)" % (back, rc2))
        snapshot(L, h, "после set")
        ok = (rc == 0 and rc2 == 0 and back == a.offset)
    finally:
        rc0 = set_off(L, h, 0)
        rc1, back0 = get_off(L, h)
        print("Сброс: Set(0) rc=%d, readback %+d (rc=%d)"
              % (rc0, back0, rc1))
        snapshot(L, h, "после сброса")

    if ok and back0 == 0:
        print("ИТОГ: запись принята, readback совпал, откачена чисто.")
    elif back0 == 0:
        print("ИТОГ: запись отклонена средой (см. rc выше — из WSL/GPU-PV "
              "это норма), offset остался 0, состояние чистое.")
    else:
        print("ИТОГ: НЕЧИСТО — readback %+d после сброса; проверить вручную."
              % back0)
    return 0 if ok and back0 == 0 else 3


if __name__ == "__main__":
    sys.exit(main())
