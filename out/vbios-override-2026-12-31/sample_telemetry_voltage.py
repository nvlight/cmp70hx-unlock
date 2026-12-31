#!/usr/bin/env python3
# Telemetry sampler: NVAPI voltage (call 0x465F9BCF, uV at offset 0x28 of
# 76-byte struct) + nvidia-smi clocks/power/temp/util/throttle, one CSV row
# per interval. Usage: sample_telemetry_voltage.py <out.csv> [interval_ms] [max_sec]
import ctypes, csv, subprocess, sys, time
from datetime import datetime

SMI = r"C:\Windows\System32\nvidia-smi.exe"
FIELDS = ("clocks.current.sm,clocks.current.memory,power.draw,"
          "temperature.gpu,utilization.gpu,clocks_throttle_reasons.active")

class NvApiVoltage(ctypes.Structure):
    _fields_ = [
        ("version", ctypes.c_uint32),
        ("flags", ctypes.c_uint32),
        ("pad1", ctypes.c_uint32 * 8),
        ("value_uv", ctypes.c_uint32),
        ("pad2", ctypes.c_uint32 * 8),
    ]

def main():
    out_path = sys.argv[1]
    interval_ms = int(sys.argv[2]) if len(sys.argv) > 2 else 500
    max_sec = float(sys.argv[3]) if len(sys.argv) > 3 else 0

    nvapi = ctypes.CDLL(r"C:\Windows\System32\nvapi64.dll")
    q = nvapi.nvapi_QueryInterface
    q.argtypes = [ctypes.c_uint32]
    q.restype = ctypes.c_void_p

    def bind(fid, restype, argtypes):
        addr = q(fid)
        if not addr:
            raise RuntimeError(f"Missing NvAPI 0x{fid:08X}")
        return ctypes.CFUNCTYPE(restype, *argtypes)(addr)

    init = bind(0x0150E828, ctypes.c_int32, [])
    unload = bind(0xD22BDD7E, ctypes.c_int32, [])
    enum = bind(0xE5AC921F, ctypes.c_int32,
                [ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(ctypes.c_uint32)])
    get_vol = bind(0x465F9BCF, ctypes.c_int32,
                   [ctypes.c_void_p, ctypes.POINTER(NvApiVoltage)])
    if init() != 0:
        raise RuntimeError("NvAPI_Initialize failed")
    handles = (ctypes.c_void_p * 64)()
    cnt = ctypes.c_uint32(0)
    if enum(handles, ctypes.byref(cnt)) != 0 or cnt.value < 1:
        raise RuntimeError("EnumPhysicalGPUs failed")
    gpu = handles[0]

    start = time.time()
    with open(out_path, "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["time", "sm_mhz", "mem_mhz", "power_w", "temp_c",
                    "util_pct", "throttle", "voltage_mv", "voltage_rc"])
        f.flush()
        while True:
            data = NvApiVoltage()
            data.version = ctypes.sizeof(NvApiVoltage) | (1 << 16)
            rc = get_vol(gpu, ctypes.byref(data))
            mv = data.value_uv / 1000.0 if rc == 0 else ""
            try:
                out = subprocess.run(
                    [SMI, f"--query-gpu={FIELDS}", "--format=csv,noheader,nounits"],
                    capture_output=True, text=True, timeout=10).stdout.strip()
                parts = [p.strip() for p in out.split(",")]
            except Exception:
                parts = [""] * 6
            w.writerow([datetime.now().strftime("%H:%M:%S.%f")[:-3]] + parts + [mv, rc])
            f.flush()
            if max_sec > 0 and time.time() - start > max_sec:
                break
            time.sleep(interval_ms / 1000.0)
    unload()

if __name__ == "__main__":
    main()
