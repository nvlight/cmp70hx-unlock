#!/usr/bin/env python3
# Read-only dump of the running NVIDIA VBIOS via NVAPI (same calls as
# CFK-Nem0/Legion-RTX3070M-150W-Unlocker prepare_and_build.py).
import ctypes, hashlib, sys

def dump_running_vbios_nvapi(gpu_index: int = 0) -> bytes:
    nvapi = ctypes.CDLL(r'C:\Windows\System32\nvapi64.dll')
    q = nvapi.nvapi_QueryInterface
    q.argtypes = [ctypes.c_uint32]
    q.restype = ctypes.c_void_p

    def bind(fid, restype, argtypes):
        addr = q(fid)
        if not addr:
            raise RuntimeError(f'Missing NvAPI 0x{fid:08X}')
        return ctypes.CFUNCTYPE(restype, *argtypes)(addr)

    NvAPI_Initialize = bind(0x0150E828, ctypes.c_int32, [])
    NvAPI_Unload = bind(0xD22BDD7E, ctypes.c_int32, [])
    NvAPI_EnumPhysicalGPUs = bind(0xE5AC921F, ctypes.c_int32, [ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(ctypes.c_uint32)])

    class NV_GPU_VBIOS_IMAGE(ctypes.Structure):
        _fields_ = [('version', ctypes.c_uint32), ('size', ctypes.c_uint32), ('buffer', ctypes.c_void_p)]

    NvAPI_GPU_GetVbiosImage = bind(0xFC13EE11, ctypes.c_int32, [ctypes.c_void_p, ctypes.POINTER(NV_GPU_VBIOS_IMAGE)])

    rc = NvAPI_Initialize()
    if rc != 0:
        raise RuntimeError(f'NvAPI_Initialize failed: {rc}')
    try:
        handles = (ctypes.c_void_p * 64)()
        cnt = ctypes.c_uint32(0)
        rc = NvAPI_EnumPhysicalGPUs(handles, ctypes.byref(cnt))
        if rc != 0:
            raise RuntimeError(f'NvAPI_EnumPhysicalGPUs failed: {rc}')
        print(f'physical_gpus={cnt.value}')
        if gpu_index >= cnt.value:
            raise RuntimeError('gpu index out of range')
        gpu = handles[gpu_index]
        IMAGE_SIZE = 0xFA000
        IMAGE_VER = 0x00020010
        reads = []
        for _ in range(2):
            buf = ctypes.create_string_buffer(IMAGE_SIZE)
            req = NV_GPU_VBIOS_IMAGE(IMAGE_VER, IMAGE_SIZE, ctypes.cast(buf, ctypes.c_void_p))
            rc = NvAPI_GPU_GetVbiosImage(gpu, ctypes.byref(req))
            if rc != 0:
                raise RuntimeError(f'NvAPI_GPU_GetVbiosImage failed: {rc}')
            reads.append(buf.raw[:req.size])
        if reads[0] != reads[1]:
            raise RuntimeError('Two consecutive NvAPI VBIOS reads differed!')
        return reads[0]
    finally:
        NvAPI_Unload()

if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else r'C:\Temp\70hx-vbios\vbios-stock.rom'
    data = dump_running_vbios_nvapi(0)
    with open(out, 'wb') as f:
        f.write(data)
    print(f'bytes={len(data)} sha256={hashlib.sha256(data).hexdigest()} md5={hashlib.md5(data).hexdigest()} out={out}')
