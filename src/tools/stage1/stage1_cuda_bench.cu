// stage1_cuda_bench.cu — read-only CMP 70HX capability/throughput audit.
// No clock, power, fuse, or topology writes.  Uses only CUDA runtime/cuBLAS
// and prints stable key=value lines for the Stage 1 evidence report.

#include <cstdio>
#include <cstdlib>
#include <cuda_runtime.h>
#include <cublas_v2.h>

#define CUDA_CHECK(expr)                                                        \
    do {                                                                        \
        cudaError_t e_ = (expr);                                                \
        if (e_ != cudaSuccess) {                                                \
            std::printf("CUDA_ERROR expr=%s code=%d text=%s\n", #expr,          \
                        (int)e_, cudaGetErrorString(e_));                       \
            return 1;                                                           \
        }                                                                       \
    } while (0)

#define CUBLAS_CHECK(expr)                                                      \
    do {                                                                        \
        cublasStatus_t s_ = (expr);                                             \
        if (s_ != CUBLAS_STATUS_SUCCESS) {                                      \
            std::printf("CUBLAS_ERROR expr=%s code=%d\n", #expr, (int)s_);      \
            return 1;                                                           \
        }                                                                       \
    } while (0)

static __global__ void fill_kernel(float *p, size_t n, float v)
{
    size_t i = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n) p[i] = v;
}

static __global__ void copy_kernel(const float4 *in, float4 *out, size_t n4)
{
    size_t i = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n4) out[i] = in[i];
}

static __global__ void fma_kernel(float *p, float a, float b, size_t n)
{
    size_t i = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n) {
        float x = p[i];
#pragma unroll 8
        for (int k = 0; k < 64; ++k) x = fmaf(x, a, b);
        p[i] = x;
    }
}

static float elapsed_ms(cudaEvent_t a, cudaEvent_t b)
{
    float ms = 0.0f;
    cudaEventElapsedTime(&ms, a, b);
    return ms;
}

int main(int argc, char **argv)
{
    int sustain_s = 0;
    if (argc > 1) sustain_s = std::atoi(argv[1]);
    if (sustain_s < 0) sustain_s = 0;

    int dev = 0;
    CUDA_CHECK(cudaGetDevice(&dev));
    cudaDeviceProp p{};
    CUDA_CHECK(cudaGetDeviceProperties(&p, dev));

    std::printf("device=%s\n", p.name);
    std::printf("compute_capability=%d.%d\n", p.major, p.minor);
    std::printf("multiProcessorCount=%d\n", p.multiProcessorCount);
    std::printf("maxThreadsPerMultiProcessor=%d\n", p.maxThreadsPerMultiProcessor);
    std::printf("maxBlocksPerMultiProcessor=%d\n", p.maxBlocksPerMultiProcessor);
    std::printf("regsPerMultiprocessor=%d\n", p.regsPerMultiprocessor);
    std::printf("sharedMemPerMultiprocessor=%zu\n", p.sharedMemPerMultiprocessor);
    std::printf("l2CacheSize=%d\n", p.l2CacheSize);
    std::printf("memoryBusWidth=%d\n", p.memoryBusWidth);
    std::printf("totalGlobalMem=%zu\n", p.totalGlobalMem);
    std::printf("asyncEngineCount=%d\n", p.asyncEngineCount);
    std::printf("cooperativeLaunch=%d\n", p.cooperativeLaunch);

    int v = 0;
    if (cudaDeviceGetAttribute(&v, cudaDevAttrClockRate, dev) == cudaSuccess)
        std::printf("clockRate_kHz=%d\n", v);
    if (cudaDeviceGetAttribute(&v, cudaDevAttrMemoryClockRate, dev) == cudaSuccess)
        std::printf("memoryClockRate_kHz=%d\n", v);
    if (cudaDeviceGetAttribute(&v, cudaDevAttrMaxPersistingL2CacheSize, dev) == cudaSuccess)
        std::printf("maxPersistingL2CacheSize=%d\n", v);
    if (cudaDeviceGetAttribute(&v, cudaDevAttrMaxBlocksPerMultiprocessor, dev) == cudaSuccess)
        std::printf("maxBlocksPerMultiprocessor_attr=%d\n", v);
    if (cudaDeviceGetAttribute(&v, cudaDevAttrReservedSharedMemoryPerBlock, dev) == cudaSuccess)
        std::printf("reservedSharedMemoryPerBlock=%d\n", v);

    const size_t bytes = (size_t)512 << 20;
    const size_t nfloat = bytes / sizeof(float);
    float *dA = nullptr, *dB = nullptr;
    CUDA_CHECK(cudaMalloc(&dA, bytes));
    CUDA_CHECK(cudaMalloc(&dB, bytes));
    CUDA_CHECK(cudaMemset(dA, 0, bytes));
    CUDA_CHECK(cudaMemset(dB, 0, bytes));

    cudaEvent_t t0, t1;
    CUDA_CHECK(cudaEventCreate(&t0));
    CUDA_CHECK(cudaEventCreate(&t1));

    for (int i = 0; i < 3; ++i)
        CUDA_CHECK(cudaMemcpy(dB, dA, bytes, cudaMemcpyDeviceToDevice));
    CUDA_CHECK(cudaDeviceSynchronize());

    int reps = 10;
    CUDA_CHECK(cudaEventRecord(t0));
    for (int i = 0; i < reps; ++i)
        CUDA_CHECK(cudaMemcpy(dB, dA, bytes, cudaMemcpyDeviceToDevice));
    CUDA_CHECK(cudaEventRecord(t1));
    CUDA_CHECK(cudaEventSynchronize(t1));
    float ms = elapsed_ms(t0, t1);
    std::printf("memcpy_d2d_GBps=%.2f\n", (double)bytes * reps / (ms * 1.0e6));

    const size_t n4 = bytes / sizeof(float4);
    int threads = 256;
    int blocks = (int)((n4 + threads - 1) / threads);
    for (int i = 0; i < 3; ++i)
        copy_kernel<<<blocks, threads>>>((const float4 *)dA, (float4 *)dB, n4);
    CUDA_CHECK(cudaDeviceSynchronize());
    CUDA_CHECK(cudaEventRecord(t0));
    for (int i = 0; i < reps; ++i)
        copy_kernel<<<blocks, threads>>>((const float4 *)dA, (float4 *)dB, n4);
    CUDA_CHECK(cudaEventRecord(t1));
    CUDA_CHECK(cudaEventSynchronize(t1));
    ms = elapsed_ms(t0, t1);
    std::printf("sm_copy_GBps=%.2f\n", (double)bytes * reps / (ms * 1.0e6));

    const int N = 4096;
    const size_t mat = (size_t)N * N * sizeof(float);
    float *A = nullptr, *B = nullptr, *C = nullptr;
    CUDA_CHECK(cudaMalloc(&A, mat));
    CUDA_CHECK(cudaMalloc(&B, mat));
    CUDA_CHECK(cudaMalloc(&C, mat));
    fill_kernel<<<(mat / 4 + 255) / 256, 256>>>(A, (size_t)N * N, 0.001f);
    fill_kernel<<<(mat / 4 + 255) / 256, 256>>>(B, (size_t)N * N, 0.001f);
    fill_kernel<<<(mat / 4 + 255) / 256, 256>>>(C, (size_t)N * N, 0.0f);
    CUDA_CHECK(cudaDeviceSynchronize());

    cublasHandle_t h;
    CUBLAS_CHECK(cublasCreate(&h));
    float alpha = 1.0f, beta = 0.0f;
    auto gemm = [&]() {
        return cublasGemmEx(h, CUBLAS_OP_N, CUBLAS_OP_N, N, N, N,
                            &alpha, A, CUDA_R_32F, N, B, CUDA_R_32F, N,
                            &beta, C, CUDA_R_32F, N,
                            CUBLAS_COMPUTE_32F_FAST_TF32,
                            CUBLAS_GEMM_DEFAULT_TENSOR_OP);
    };
    for (int i = 0; i < 5; ++i) CUBLAS_CHECK(gemm());
    CUDA_CHECK(cudaDeviceSynchronize());

    int iters = 100;
    CUDA_CHECK(cudaEventRecord(t0));
    for (int i = 0; i < iters; ++i) CUBLAS_CHECK(gemm());
    CUDA_CHECK(cudaEventRecord(t1));
    CUDA_CHECK(cudaEventSynchronize(t1));
    ms = elapsed_ms(t0, t1);
    double tflops = 2.0 * (double)N * N * N * iters / (ms / 1000.0) / 1.0e12;
    std::printf("tf32_gemm_tflops=%.2f\n", tflops);
    std::printf("tf32_gemm_ms=%.2f\n", ms);

    CUDA_CHECK(cudaEventRecord(t0));
    fma_kernel<<<(nfloat + threads - 1) / threads, threads>>>(dA, 1.0000001f, 0.0000001f, nfloat);
    CUDA_CHECK(cudaEventRecord(t1));
    CUDA_CHECK(cudaEventSynchronize(t1));
    ms = elapsed_ms(t0, t1);
    double fma_gflops = 2.0 * 64.0 * (double)nfloat / (ms / 1000.0) / 1.0e9;
    std::printf("fp32_fma_gflops=%.2f\n", fma_gflops);

    if (sustain_s > 0) {
        std::printf("sustain_begin_seconds=%d\n", sustain_s);
        std::fflush(stdout);
        int done = 0;
        CUDA_CHECK(cudaEventRecord(t0));
        do {
            CUBLAS_CHECK(gemm());
            ++done;
            if ((done % 50) == 0) {
                CUDA_CHECK(cudaEventRecord(t1));
                CUDA_CHECK(cudaEventSynchronize(t1));
            }
        } while (elapsed_ms(t0, t1) < (float)sustain_s * 1000.0f);
        CUDA_CHECK(cudaDeviceSynchronize());
        CUDA_CHECK(cudaEventRecord(t1));
        CUDA_CHECK(cudaEventSynchronize(t1));
        ms = elapsed_ms(t0, t1);
        std::printf("sustain_seconds=%.2f\n", ms / 1000.0);
        std::printf("sustain_gemm_iterations=%d\n", done);
        std::printf("sustain_tflops=%.2f\n",
                    2.0 * (double)N * N * N * done / (ms / 1000.0) / 1.0e12);
    }

    cublasDestroy(h);
    cudaFree(A); cudaFree(B); cudaFree(C);
    cudaFree(dA); cudaFree(dB);
    cudaEventDestroy(t0); cudaEventDestroy(t1);
    return 0;
}
