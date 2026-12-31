#!/usr/bin/env python3
# Read-only: current GPU core voltage via undocumented NvAPI call 0x465F9BCF
# (same as LACT get_voltage). Struct: u32 version, u32 flags, u32 pad1[8],
# u32 value_uv, u32 pad2[8]  (76 bytes, value at offset 0x28).
import ctypes, sys, time

class NvApiVoltage(ctypes.Structure):
    _fields_ = [
        ("version", ctypes.c_uint32),
        ("flags", ctypes.c_uint32),
        ("pad1", ctypes.c_uint32 * 8),
        ("value_uv", ctypes.c_uint32),
        ("pad2", ctypes.c_uint32 * 8),
    ]

def main():
    nvapi = ctypes.CDLL(r"C:\Windows\System32\nvapi64.dll")
    q = nvapi.nvapi_QueryInterface
    q.argtypes = [ctypes.c_uint32]
    q.restype = ctypes.c_void_p

    def bind(fid, restype, argtypes):
        addr = q(fid)
        if not addr:
            raise RuntimeError(f"Missing NvAPI 0x{fid:08X}")
        return ctypes.CFUNCTYPE(restype, *argtypes)(addr)

    NvAPI_Initialize = bind(0x0150E828, ctypes.c_int32, [])
    NvAPI_Unload = bind(0xD22BDD7E, ctypes.c_int32, [])
    NvAPI_EnumPhysicalGPUs = bind(0xE5AC921F, ctypes.c_int32,
        [ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(ctypes.c_uint32)])
    GetVoltage = bind(0x465F9BCF, ctypes.c_int32,
        [ctypes.c_void_p, ctypes.POINTER(NvApiVoltage)])

    rc = NvAPI_Initialize()
    if rc != 0:
        raise RuntimeError(f"NvAPI_Initialize failed: {rc}")
    try:
        handles = (ctypes.c_void_p * 64)()
        cnt = ctypes.c_uint32(0)
        rc = NvAPI_EnumPhysicalGPUs(handles, ctypes.byref(cnt))
        if rc != 0:
            raise RuntimeError(f"EnumPhysicalGPUs failed: {rc}")
        print(f"physical_gpus={cnt.value} sizeof={ctypes.sizeof(NvApiVoltage)}")
        n = int(sys.argv[1]) if len(sys.argv) > 1 else 1
        for i in range(n):
            data = NvApiVoltage()
            data.version = ctypes.sizeof(NvApiVoltage) | (1 << 16)
            data.flags = 0
            rc = GetVoltage(handles[0], ctypes.byref(data))
            print(f"sample {i}: rc={rc} value_uv={data.value_uv} "
                  f"mV={data.value_uv/1000.0:.1f} flags={data.flags}")
            if i + 1 < n:
                time.sleep(1.0)
    finally:
        NvAPI_Unload()

if __name__ == "__main__":
    main()
