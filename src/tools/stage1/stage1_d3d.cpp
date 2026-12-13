// stage1_d3d.cpp — read-only D3D11/D3D12 capability probe for CMP 70HX.
// Creates devices on the NVIDIA adapter and queries feature support.  No
// rendering, no GPU writes, no driver state changes.

#include <windows.h>
#include <d3d11.h>
#include <d3d12.h>
#include <dxgi1_6.h>

#include <cstdio>
#include <cstring>

static IDXGIAdapter1 *find_nvidia(IDXGIFactory1 *factory)
{
    IDXGIAdapter1 *adapter = nullptr;
    for (UINT i = 0; factory->EnumAdapters1(i, &adapter) != DXGI_ERROR_NOT_FOUND; ++i) {
        DXGI_ADAPTER_DESC1 desc{};
        if (SUCCEEDED(adapter->GetDesc1(&desc))) {
            std::printf("adapter[%u]=%ls vendor=0x%04x device=0x%04x ded=%zu\n",
                        i, desc.Description, desc.VendorId, desc.DeviceId,
                        (size_t)desc.DedicatedVideoMemory);
            if (desc.VendorId == 0x10DE && desc.DeviceId == 0x248A) {
                return adapter;
            }
        }
        adapter->Release();
        adapter = nullptr;
    }
    return nullptr;
}

static void query_d3d12(ID3D12Device *dev)
{
    const D3D_FEATURE_LEVEL levels[] = {
        D3D_FEATURE_LEVEL_12_2, D3D_FEATURE_LEVEL_12_1,
        D3D_FEATURE_LEVEL_12_0, D3D_FEATURE_LEVEL_11_1,
        D3D_FEATURE_LEVEL_11_0
    };
    D3D12_FEATURE_DATA_FEATURE_LEVELS fl{};
    fl.NumFeatureLevels = _countof(levels);
    fl.pFeatureLevelsRequested = levels;
    if (SUCCEEDED(dev->CheckFeatureSupport(D3D12_FEATURE_FEATURE_LEVELS, &fl, sizeof(fl)))) {
        std::printf("d3d12_max_feature_level=0x%04x\n", (unsigned)fl.MaxSupportedFeatureLevel);
    }

    D3D12_FEATURE_DATA_D3D12_OPTIONS o{};
    if (SUCCEEDED(dev->CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS, &o, sizeof(o)))) {
        std::printf("d3d12_resource_binding_tier=%d\n", (int)o.ResourceBindingTier);
        std::printf("d3d12_tiled_resources_tier=%d\n", (int)o.TiledResourcesTier);
        std::printf("d3d12_roVs_supported=%d\n", (int)o.ROVsSupported);
        std::printf("d3d12_conservative_rasterization_tier=%d\n", (int)o.ConservativeRasterizationTier);
    }

    D3D12_FEATURE_DATA_ARCHITECTURE1 arch{};
    arch.NodeIndex = 0;
    if (SUCCEEDED(dev->CheckFeatureSupport(D3D12_FEATURE_ARCHITECTURE1, &arch, sizeof(arch)))) {
        std::printf("d3d12_tile_based_renderer=%d\n", (int)arch.TileBasedRenderer);
        std::printf("d3d12_uma=%d\n", (int)arch.UMA);
        std::printf("d3d12_cache_coherent_uma=%d\n", (int)arch.CacheCoherentUMA);
        std::printf("d3d12_isolated_mmu=%d\n", (int)arch.IsolatedMMU);
    }

    D3D12_FEATURE_DATA_D3D12_OPTIONS1 o1{};
    if (SUCCEEDED(dev->CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS1, &o1, sizeof(o1)))) {
        std::printf("d3d12_wave_ops=%d\n", (int)o1.WaveOps);
        std::printf("d3d12_wave_lane_count_min=%u\n", o1.WaveLaneCountMin);
        std::printf("d3d12_wave_lane_count_max=%u\n", o1.WaveLaneCountMax);
        std::printf("d3d12_total_lane_count=%u\n", o1.TotalLaneCount);
        std::printf("d3d12_int64_shader_ops=%d\n", (int)o1.Int64ShaderOps);
    }

    D3D12_FEATURE_DATA_D3D12_OPTIONS4 o4{};
    if (SUCCEEDED(dev->CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS4, &o4, sizeof(o4)))) {
        std::printf("d3d12_native_16bit_shader_ops=%d\n", (int)o4.Native16BitShaderOpsSupported);
        std::printf("d3d12_msaa64kb_aligned_texture=%d\n", (int)o4.MSAA64KBAlignedTextureSupported);
        std::printf("d3d12_shared_resource_compatibility_tier=%d\n", (int)o4.SharedResourceCompatibilityTier);
    }

    D3D12_FEATURE_DATA_D3D12_OPTIONS5 o5{};
    if (SUCCEEDED(dev->CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS5, &o5, sizeof(o5)))) {
        std::printf("d3d12_render_pass_tier=%d\n", (int)o5.RenderPassesTier);
        std::printf("d3d12_raytracing_tier=%d\n", (int)o5.RaytracingTier);
        std::printf("d3d12_srv_only_tiled_resource_tier3=%d\n", (int)o5.SRVOnlyTiledResourceTier3);
    }

    D3D12_FEATURE_DATA_D3D12_OPTIONS6 o6{};
    if (SUCCEEDED(dev->CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS6, &o6, sizeof(o6)))) {
        std::printf("d3d12_variable_rate_shading_tier=%d\n", (int)o6.VariableShadingRateTier);
        std::printf("d3d12_shading_rate_image_tile_size=%u\n", o6.ShadingRateImageTileSize);
        std::printf("d3d12_background_processing_supported=%d\n", (int)o6.BackgroundProcessingSupported);
    }

    D3D12_FEATURE_DATA_D3D12_OPTIONS7 o7{};
    if (SUCCEEDED(dev->CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS7, &o7, sizeof(o7)))) {
        std::printf("d3d12_mesh_shader_tier=%d\n", (int)o7.MeshShaderTier);
        std::printf("d3d12_sampler_feedback_tier=%d\n", (int)o7.SamplerFeedbackTier);
    }

    D3D12_FEATURE_DATA_D3D12_OPTIONS9 o9{};
    if (SUCCEEDED(dev->CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS9, &o9, sizeof(o9)))) {
        std::printf("d3d12_wave_mma_tier=%d\n", (int)o9.WaveMMATier);
        std::printf("d3d12_atomic_int64_on_typed_resource=%d\n", (int)o9.AtomicInt64OnTypedResourceSupported);
        std::printf("d3d12_atomic_int64_on_group_shared=%d\n", (int)o9.AtomicInt64OnGroupSharedSupported);
        std::printf("d3d12_derivatives_in_mesh_amplification=%d\n", (int)o9.DerivativesInMeshAndAmplificationShadersSupported);
    }
}

int main()
{
    IDXGIFactory1 *factory = nullptr;
    HRESULT hr = CreateDXGIFactory1(IID_PPV_ARGS(&factory));
    if (FAILED(hr)) {
        std::printf("DXGI_FACTORY_FAILED hr=0x%08lx\n", (unsigned long)hr);
        return 1;
    }

    IDXGIAdapter1 *adapter = find_nvidia(factory);
    if (!adapter) {
        std::printf("NVIDIA_ADAPTER_NOT_FOUND\n");
        factory->Release();
        return 1;
    }

    const D3D_FEATURE_LEVEL d3d11_levels[] = {
        D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0,
        D3D_FEATURE_LEVEL_10_1, D3D_FEATURE_LEVEL_10_0
    };
    ID3D11Device *d11 = nullptr;
    ID3D11DeviceContext *ctx = nullptr;
    D3D_FEATURE_LEVEL d11_fl = D3D_FEATURE_LEVEL_9_1;
    hr = D3D11CreateDevice(adapter, D3D_DRIVER_TYPE_UNKNOWN, nullptr, 0,
                           d3d11_levels, _countof(d3d11_levels), D3D11_SDK_VERSION,
                           &d11, &d11_fl, &ctx);
    if (SUCCEEDED(hr)) {
        std::printf("d3d11_create_ok=1\n");
        std::printf("d3d11_feature_level=0x%04x\n", (unsigned)d11_fl);
        D3D11_FEATURE_DATA_D3D11_OPTIONS opts{};
        if (SUCCEEDED(d11->CheckFeatureSupport(D3D11_FEATURE_D3D11_OPTIONS, &opts, sizeof(opts)))) {
            std::printf("d3d11_clear_view=%d\n", (int)opts.ClearView);
            std::printf("d3d11_map_no_overwrite=%d\n", (int)opts.MapNoOverwriteOnDynamicBufferSRV);
            std::printf("d3d11_constant_buffer_partial_update=%d\n", (int)opts.ConstantBufferPartialUpdate);
        }
    } else {
        std::printf("d3d11_create_failed hr=0x%08lx\n", (unsigned long)hr);
    }

    ID3D12Device *d12 = nullptr;
    hr = D3D12CreateDevice(adapter, D3D_FEATURE_LEVEL_11_0, IID_PPV_ARGS(&d12));
    if (SUCCEEDED(hr)) {
        std::printf("d3d12_create_ok=1\n");
        query_d3d12(d12);
    } else {
        std::printf("d3d12_create_failed hr=0x%08lx\n", (unsigned long)hr);
    }

    if (d12) d12->Release();
    if (ctx) ctx->Release();
    if (d11) d11->Release();
    adapter->Release();
    factory->Release();
    return 0;
}
