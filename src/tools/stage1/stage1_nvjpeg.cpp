// stage1_nvjpeg.cpp — read-only NVJPEG hardware decode check.
// Uses nvjpegDecode with NVJPEG_OUTPUT_RGBI, copies back a checksum, and
// reports success/failure.  No GPU state writes.

#include <nvjpeg.h>
#include <cuda_runtime.h>

#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <vector>

#define NVJPEG_CHECK(expr)                                                      \
    do {                                                                        \
        nvjpegStatus_t s_ = (expr);                                             \
        if (s_ != NVJPEG_STATUS_SUCCESS) {                                      \
            std::printf("NVJPEG_ERROR expr=%s code=%d\n", #expr, (int)s_);      \
            return 1;                                                           \
        }                                                                       \
    } while (0)

#define CUDA_CHECK(expr)                                                        \
    do {                                                                        \
        cudaError_t e_ = (expr);                                                \
        if (e_ != cudaSuccess) {                                                \
            std::printf("CUDA_ERROR expr=%s code=%d text=%s\n", #expr,          \
                        (int)e_, cudaGetErrorString(e_));                       \
            return 1;                                                           \
        }                                                                       \
    } while (0)

int main(int argc, char **argv)
{
    if (argc < 2 || argc > 3) {
        std::printf("usage: stage1_nvjpeg <file.jpg> [iterations]\n");
        return 2;
    }
    int iters = argc >= 3 ? std::atoi(argv[2]) : 1;
    if (iters < 1) iters = 1;

    std::ifstream f(argv[1], std::ios::binary);
    if (!f) {
        std::printf("OPEN_FAILED=%s\n", argv[1]);
        return 2;
    }
    std::vector<unsigned char> data((std::istreambuf_iterator<char>(f)),
                                    std::istreambuf_iterator<char>());
    if (data.empty()) {
        std::printf("EMPTY_INPUT\n");
        return 2;
    }

    nvjpegHandle_t handle;
    nvjpegJpegState_t state;
    NVJPEG_CHECK(nvjpegCreateSimple(&handle));
    NVJPEG_CHECK(nvjpegJpegStateCreate(handle, &state));

    int nComponents = 0;
    nvjpegChromaSubsampling_t subsampling = NVJPEG_CSS_UNKNOWN;
    int widths[NVJPEG_MAX_COMPONENT] = {0};
    int heights[NVJPEG_MAX_COMPONENT] = {0};
    NVJPEG_CHECK(nvjpegGetImageInfo(handle, data.data(), data.size(),
                                    &nComponents, &subsampling, widths, heights));
    std::printf("jpeg_components=%d\n", nComponents);
    std::printf("jpeg_subsampling=%d\n", (int)subsampling);
    std::printf("jpeg_width=%d\n", widths[0]);
    std::printf("jpeg_height=%d\n", heights[0]);

    const size_t out_bytes = (size_t)widths[0] * (size_t)heights[0] * 3u;
    unsigned char *dout = nullptr;
    CUDA_CHECK(cudaMalloc(&dout, out_bytes));
    nvjpegImage_t out{};
    out.channel[0] = dout;
    out.pitch[0] = (size_t)widths[0] * 3u;

    cudaStream_t stream;
    CUDA_CHECK(cudaStreamCreate(&stream));
    cudaEvent_t t0, t1;
    CUDA_CHECK(cudaEventCreate(&t0));
    CUDA_CHECK(cudaEventCreate(&t1));

    for (int i = 0; i < 5; ++i) {
        NVJPEG_CHECK(nvjpegDecode(handle, state, data.data(), data.size(),
                                  NVJPEG_OUTPUT_RGBI, &out, stream));
    }
    CUDA_CHECK(cudaStreamSynchronize(stream));

    CUDA_CHECK(cudaEventRecord(t0, stream));
    for (int i = 0; i < iters; ++i) {
        NVJPEG_CHECK(nvjpegDecode(handle, state, data.data(), data.size(),
                                  NVJPEG_OUTPUT_RGBI, &out, stream));
    }
    CUDA_CHECK(cudaEventRecord(t1, stream));
    CUDA_CHECK(cudaStreamSynchronize(stream));
    float ms = 0.0f;
    CUDA_CHECK(cudaEventElapsedTime(&ms, t0, t1));

    std::vector<unsigned char> host(out_bytes);
    CUDA_CHECK(cudaMemcpy(host.data(), dout, out_bytes, cudaMemcpyDeviceToHost));
    unsigned long long sum = 0;
    for (size_t i = 0; i < host.size(); ++i) sum += host[i];

    std::printf("nvjpeg_decode_ok=1\n");
    std::printf("nvjpeg_iters=%d\n", iters);
    std::printf("nvjpeg_out_bytes=%zu\n", out_bytes);
    std::printf("nvjpeg_checksum=%llu\n", sum);
    std::printf("nvjpeg_total_ms=%.3f\n", ms);
    std::printf("nvjpeg_avg_ms=%.3f\n", ms / (float)iters);
    std::printf("nvjpeg_MPps=%.3f\n",
                (double)widths[0] * (double)heights[0] * iters / (ms / 1000.0) / 1.0e6);

    cudaEventDestroy(t0);
    cudaEventDestroy(t1);
    cudaStreamDestroy(stream);
    cudaFree(dout);
    nvjpegJpegStateDestroy(state);
    nvjpegDestroy(handle);
    return 0;
}
