#!/usr/bin/env python3
# Windows version of cmp-pstate.py (50HX idle-governor): force P-state via
# private NVAPI entry 0x025BFB10. pstate 16 = AUTO (release force),
# 0 = P0, 8 = P8. Usage: set_force_pstate.py [pstate] [gpu_index]
import ctypes, sys

def main():
    pstate = int(sys.argv[1]) if len(sys.argv) > 1 else 16
    idx = int(sys.argv[2]) if len(sys.argv) > 2 else 0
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
    set_fp = bind(0x025BFB10, ctypes.c_int32,
                  [ctypes.c_void_p, ctypes.c_uint32, ctypes.c_uint32])
    rc = init()
    if rc != 0:
        raise RuntimeError(f"NvAPI_Initialize failed rc={rc}")
    try:
        handles = (ctypes.c_void_p * 64)()
        cnt = ctypes.c_uint32(0)
        rc = enum(handles, ctypes.byref(cnt))
        if rc != 0 or cnt.value <= idx:
            raise RuntimeError(f"EnumPhysicalGPUs rc={rc} count={cnt.value}")
        rc = set_fp(handles[idx], pstate, 0)
        print(f"SetForcePstate(gpu_idx={idx}, pstate={pstate}, inst=0) rc={rc}")
        return 0 if rc == 0 else 1
    finally:
        unload()

if __name__ == "__main__":
    sys.exit(main())
