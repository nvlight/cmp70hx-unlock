// Read-only nvJPEG hardware engine probe for CMP 70HX (GA104).
// Queries nvjpegGetHardwareDecoderInfo/EncoderInfo and runs a baseline
// JPEG decode on each backend; no driver or GPU state writes.
#include <nvjpeg.h>
#include <cuda_runtime.h>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <vector>

static const char *bname(int b)
{
    switch (b) {
    case NVJPEG_BACKEND_DEFAULT: return "DEFAULT";
    case NVJPEG_BACKEND_HYBRID: return "HYBRID";
    case NVJPEG_BACKEND_GPU_HYBRID: return "GPU_HYBRID";
    case NVJPEG_BACKEND_HARDWARE: return "HARDWARE";
    case NVJPEG_BACKEND_GPU_HYBRID_DEVICE: return "GPU_HYBRID_DEVICE";
    case NVJPEG_BACKEND_HARDWARE_DEVICE: return "HARDWARE_DEVICE";
    case NVJPEG_BACKEND_LOSSLESS_JPEG: return "LOSSLESS_JPEG";
    default: return "?";
    }
}

int main(int argc, char **argv)
{
    if (argc < 2) { printf("usage: nvjpeg_probe <file.jpg>\n"); return 2; }
    std::ifstream f(argv[1], std::ios::binary);
    if (!f) { printf("OPEN_FAILED\n"); return 2; }
    std::vector<unsigned char> data((std::istreambuf_iterator<char>(f)),
                                     std::istreambuf_iterator<char>());
    printf("input=%s bytes=%zu\n", argv[1], data.size());

    int backends[] = {
        NVJPEG_BACKEND_DEFAULT, NVJPEG_BACKEND_HYBRID,
        NVJPEG_BACKEND_GPU_HYBRID, NVJPEG_BACKEND_HARDWARE,
        NVJPEG_BACKEND_GPU_HYBRID_DEVICE, NVJPEG_BACKEND_HARDWARE_DEVICE
    };
    for (int bi = 0; bi < 6; bi++) {
        int b = backends[bi];
        nvjpegHandle_t h = nullptr;
        nvjpegStatus_t rc = nvjpegCreate((nvjpegBackend_t)b, nullptr, &h);
        printf("BACKEND %d %s create_rc=%d\n", b, bname(b), (int)rc);
        if (rc != NVJPEG_STATUS_SUCCESS) continue;

        unsigned int eng = 0, cores = 0;
        nvjpegStatus_t r2 = nvjpegGetHardwareDecoderInfo(h, &eng, &cores);
        printf("  hw_decoder_info rc=%d engines=%u cores_per_engine=%u\n",
               (int)r2, eng, cores);
        unsigned int eeng = 0;
        nvjpegStatus_t r3 = nvjpegGetHardwareEncoderInfo(h, &eeng);
        printf("  hw_encoder_info rc=%d engines=%u\n", (int)r3, eeng);

        int ncomp = 0, w = 0, hh = 0;
        nvjpegChromaSubsampling_t ss = NVJPEG_CSS_UNKNOWN;
        int widths[NVJPEG_MAX_COMPONENT] = {0}, heights[NVJPEG_MAX_COMPONENT] = {0};
        nvjpegStatus_t r4 = nvjpegGetImageInfo(h, data.data(), data.size(),
                                               &ncomp, &ss, widths, heights);
        if (r4 != NVJPEG_STATUS_SUCCESS) {
            printf("  get_image_info rc=%d\n", (int)r4);
            nvjpegDestroy(h);
            continue;
        }
        w = widths[0]; hh = heights[0];
        size_t out_bytes = (size_t)w * (size_t)hh * 3u;
        unsigned char *dout = nullptr;
        cudaError_t ce = cudaMalloc(&dout, out_bytes);
        if (ce != cudaSuccess) {
            printf("  cudaMalloc rc=%d\n", (int)ce);
            nvjpegDestroy(h);
            continue;
        }
        nvjpegJpegState_t st = nullptr;
        nvjpegStatus_t r5 = nvjpegJpegStateCreate(h, &st);
        if (r5 == NVJPEG_STATUS_SUCCESS) {
            nvjpegImage_t out{};
            out.channel[0] = dout;
            out.pitch[0] = (size_t)w * 3u;
            cudaEvent_t e0, e1;
            cudaEventCreate(&e0); cudaEventCreate(&e1);
            nvjpegStatus_t dec = nvjpegDecode(h, st, data.data(), data.size(),
                                               NVJPEG_OUTPUT_RGBI, &out, 0);
            cudaDeviceSynchronize();
            int iters = 200;
            cudaEventRecord(e0);
            nvjpegStatus_t dec2 = NVJPEG_STATUS_SUCCESS;
            for (int i = 0; i < iters; i++)
                dec2 = nvjpegDecode(h, st, data.data(), data.size(),
                                     NVJPEG_OUTPUT_RGBI, &out, 0);
            cudaEventRecord(e1);
            cudaEventSynchronize(e1);
            float ms = 0.0f;
            cudaEventElapsedTime(&ms, e0, e1);
            std::vector<unsigned char> host(out_bytes);
            cudaMemcpy(host.data(), dout, out_bytes, cudaMemcpyDeviceToHost);
            unsigned long long sum = 0;
            for (size_t i = 0; i < host.size(); i++) sum += host[i];
            printf("  decode=%dx%d rc_first=%d rc_loops=%d checksum=%llu "
                   "iters=%d total_ms=%.3f MPps=%.1f\n",
                   w, hh, (int)dec, (int)dec2, sum, iters, ms,
                   (double)w * (double)hh * iters / (ms / 1000.0) / 1.0e6);
            cudaEventDestroy(e0); cudaEventDestroy(e1);
            nvjpegJpegStateDestroy(st);
        } else {
            printf("  state_create rc=%d\n", (int)r5);
        }
        cudaFree(dout);
        nvjpegDestroy(h);
    }

    // Explicit hardware backend handle + hardware encoder state.
    {
        nvjpegHandle_t h = nullptr;
        nvjpegStatus_t rc = nvjpegCreateEx(NVJPEG_BACKEND_HARDWARE, nullptr,
                                            nullptr, 0, &h);
        printf("CREATE_EX HARDWARE rc=%d\n", (int)rc);
        if (rc == NVJPEG_STATUS_SUCCESS) {
            unsigned int eng = 0, cores = 0;
            nvjpegStatus_t r = nvjpegGetHardwareDecoderInfo(h, &eng, &cores);
            printf("  hw_decoder_info rc=%d engines=%u cores_per_engine=%u\n",
                   (int)r, eng, cores);
            nvjpegEncoderState_t es = nullptr;
            nvjpegStatus_t re = nvjpegEncoderStateCreateWithBackend(
                h, &es, NVJPEG_ENC_BACKEND_HARDWARE, 0);
            printf("  encoder_state_hw rc=%d\n", (int)re);
            if (re == NVJPEG_STATUS_SUCCESS) nvjpegEncoderStateDestroy(es);
            nvjpegDestroy(h);
        }
    }
    printf("NVJPEG_PROBE_DONE\n");
    return 0;
}
