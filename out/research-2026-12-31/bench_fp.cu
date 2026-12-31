// Read-only CUDA microbenchmark for CMP 70HX (GA104):
// device properties, FP32/FP64 FMA throughput, memory copy bandwidth.
// No driver/registry/clock changes.
#include <cuda_runtime.h>
#include <cstdio>
#include <cstdlib>

#define CK(call) do { cudaError_t e = (call); if (e != cudaSuccess) { \
    printf("CUDA error %d (%s) at %s:%d\n", (int)e, cudaGetErrorString(e), __FILE__, __LINE__); \
    exit(1); } } while (0)

template <typename T>
__global__ void fma_kernel(T *out, int iters) {
    T a = (T)(threadIdx.x + 1) * (T)0.0000001;
    T b = (T)(blockIdx.x + 1) * (T)0.999999;
    T c0 = a, c1 = b, c2 = a + b, c3 = a - b;
    #pragma unroll 8
    for (int i = 0; i < iters; i++) {
        c0 = c0 * a + b;
        c1 = c1 * b + a;
        c2 = c2 * a + b;
        c3 = c3 * b + a;
    }
    if (threadIdx.x == 0 && blockIdx.x == 0) out[0] = c0 + c1 + c2 + c3;
}

__global__ void copy_kernel(const unsigned int *src, unsigned int *dst, size_t n) {
    size_t i = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
    size_t stride = (size_t)gridDim.x * blockDim.x;
    for (; i < n; i += stride) dst[i] = src[i];
}

int main() {
    int dev = 0;
    CK(cudaSetDevice(dev));
    cudaDeviceProp p;
    CK(cudaGetDeviceProperties(&p, dev));
    int clk = 0, mclk = 0;
    cudaDeviceGetAttribute(&clk, cudaDevAttrClockRate, dev);
    cudaDeviceGetAttribute(&mclk, cudaDevAttrMemoryClockRate, dev);
    printf("name=%s\n", p.name);
    printf("cc=%d.%d smCount=%d\n", p.major, p.minor, p.multiProcessorCount);
    printf("totalGlobalMem=%llu\n", (unsigned long long)p.totalGlobalMem);
    printf("memoryBusWidth=%d bits\n", p.memoryBusWidth);
    printf("clockRate=%d kHz memoryClockRate=%d kHz\n", clk, mclk);
    printf("l2CacheSize=%d bytes\n", p.l2CacheSize);
    printf("maxThreadsPerMultiProcessor=%d regsPerBlock=%d maxBlocksPerSM=%d\n",
           p.maxThreadsPerMultiProcessor, p.regsPerBlock, p.maxBlocksPerMultiProcessor);
    printf("tccDriver=%d asyncEngineCount=%d concurrentKernels=%d\n",
           p.tccDriver, p.asyncEngineCount, p.concurrentKernels);

    int blocks = p.multiProcessorCount * 8;
    int threads = 256;
    double threads_total = (double)blocks * threads;

    float *df = nullptr; double *dd = nullptr;
    CK(cudaMalloc(&df, sizeof(float)));
    CK(cudaMalloc(&dd, sizeof(double)));

    // Warm up the GPU clocks (P8 420 MHz -> P0) before timing.
    for (int w = 0; w < 4; w++) {
        fma_kernel<float><<<blocks, threads>>>(df, 300000);
        fma_kernel<double><<<blocks, threads>>>(dd, 300000);
    }
    CK(cudaDeviceSynchronize());

    cudaEvent_t e0, e1;
    CK(cudaEventCreate(&e0)); CK(cudaEventCreate(&e1));

    float best_f32 = 1e9f, best_f64 = 1e9f;
    int iters = 400000;
    for (int r = 0; r < 5; r++) {
        float ms = 0;
        CK(cudaEventRecord(e0));
        fma_kernel<float><<<blocks, threads>>>(df, iters);
        CK(cudaEventRecord(e1));
        CK(cudaEventSynchronize(e1));
        CK(cudaEventElapsedTime(&ms, e0, e1));
        if (ms < best_f32) best_f32 = ms;
        printf("FP32_FMA_RUN %d ms=%.3f TFLOPS=%.3f\n", r, ms,
               threads_total * iters * 4.0 * 2.0 / (ms * 1e-3) / 1e12);
    }
    for (int r = 0; r < 3; r++) {
        float ms = 0;
        CK(cudaEventRecord(e0));
        fma_kernel<double><<<blocks, threads>>>(dd, iters);
        CK(cudaEventRecord(e1));
        CK(cudaEventSynchronize(e1));
        CK(cudaEventElapsedTime(&ms, e0, e1));
        if (ms < best_f64) best_f64 = ms;
        printf("FP64_FMA_RUN %d ms=%.3f TFLOPS=%.3f\n", r, ms,
               threads_total * iters * 4.0 * 2.0 / (ms * 1e-3) / 1e12);
    }
    double best_f32_tf = threads_total * iters * 4.0 * 2.0 / (best_f32 * 1e-3) / 1e12;
    double best_f64_tf = threads_total * iters * 4.0 * 2.0 / (best_f64 * 1e-3) / 1e12;
    printf("FP32_FMA_TFLOPS=%.3f\n", best_f32_tf);
    printf("FP64_FMA_TFLOPS=%.3f\n", best_f64_tf);
    printf("FP64_FP32_RATIO=%.4f (1:%.1f)\n", best_f64_tf / best_f32_tf,
           best_f32_tf / best_f64_tf);

    size_t bytes = 256ull * 1024 * 1024;
    unsigned int *s = nullptr, *d = nullptr;
    CK(cudaMalloc(&s, bytes)); CK(cudaMalloc(&d, bytes));
    CK(cudaMemset(s, 0x5A, bytes)); CK(cudaMemset(d, 0, bytes));
    size_t n = bytes / sizeof(unsigned int);
    copy_kernel<<<blocks * 4, threads>>>(s, d, n);
    CK(cudaDeviceSynchronize());
    CK(cudaEventRecord(e0));
    for (int r = 0; r < 10; r++) copy_kernel<<<blocks * 4, threads>>>(s, d, n);
    CK(cudaEventRecord(e1));
    CK(cudaEventSynchronize(e1));
    float ms_cp = 0; CK(cudaEventElapsedTime(&ms_cp, e0, e1));
    printf("D2D_COPY_GBps_accounted=%.1f (10x256MiB, %.2f ms)\n",
           (double)bytes * 10.0 / (ms_cp * 1e-3) / 1e9, ms_cp);
    printf("BENCH_FP_DONE\n");
    return 0;
}
