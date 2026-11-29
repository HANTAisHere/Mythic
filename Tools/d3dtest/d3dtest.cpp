// Minimal D3D11 + D3D12 smoke test: create a device, clear a texture, read a pixel back.
#include <windows.h>
#include <dxgi1_4.h>
#include <d3d11.h>
#include <d3d12.h>
#include <cstdio>

static void modulePath(const char* name) {
    char path[MAX_PATH] = "(not loaded)";
    if (HMODULE m = GetModuleHandleA(name)) GetModuleFileNameA(m, path, MAX_PATH);
    printf("  %-12s %s\n", name, path);
}

static int testD3D11() {
    ID3D11Device* dev = nullptr; ID3D11DeviceContext* ctx = nullptr; D3D_FEATURE_LEVEL fl{};
    HRESULT hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, 0, nullptr, 0,
                                   D3D11_SDK_VERSION, &dev, &fl, &ctx);
    if (FAILED(hr)) { printf("D3D11: CreateDevice failed 0x%08lx\n", hr); return 1; }
    printf("D3D11: device created, feature level 0x%x\n", fl);

    D3D11_TEXTURE2D_DESC td{}; td.Width = td.Height = 4; td.MipLevels = td.ArraySize = 1;
    td.Format = DXGI_FORMAT_R8G8B8A8_UNORM; td.SampleDesc.Count = 1; td.BindFlags = D3D11_BIND_RENDER_TARGET;
    ID3D11Texture2D* rt = nullptr; dev->CreateTexture2D(&td, nullptr, &rt);
    ID3D11RenderTargetView* rtv = nullptr; dev->CreateRenderTargetView(rt, nullptr, &rtv);
    const float color[4] = {1.0f, 0.5f, 0.25f, 1.0f};
    ctx->ClearRenderTargetView(rtv, color);

    td.BindFlags = 0; td.Usage = D3D11_USAGE_STAGING; td.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
    ID3D11Texture2D* staging = nullptr; dev->CreateTexture2D(&td, nullptr, &staging);
    ctx->CopyResource(staging, rt);
    D3D11_MAPPED_SUBRESOURCE m{};
    if (FAILED(ctx->Map(staging, 0, D3D11_MAP_READ, 0, &m))) { printf("D3D11: Map failed\n"); return 1; }
    unsigned px = *(unsigned*)m.pData; ctx->Unmap(staging, 0);
    printf("D3D11: pixel 0x%08x (expected 0xff4080ff, +-1 per channel)\n", px);
    unsigned r = px & 0xff, g = (px >> 8) & 0xff, b = (px >> 16) & 0xff;
    return (r == 0xff && g >= 0x7f && g <= 0x80 && b >= 0x3f && b <= 0x40) ? 0 : 1;
}

static int testD3D12() {
    ID3D12Device* dev = nullptr;
    HRESULT hr = D3D12CreateDevice(nullptr, D3D_FEATURE_LEVEL_11_0, IID_PPV_ARGS(&dev));
    if (FAILED(hr)) { printf("D3D12: CreateDevice failed 0x%08lx\n", hr); return 1; }
    printf("D3D12: device created\n");

    D3D12_COMMAND_QUEUE_DESC qd{}; ID3D12CommandQueue* q = nullptr; dev->CreateCommandQueue(&qd, IID_PPV_ARGS(&q));
    ID3D12CommandAllocator* alloc = nullptr; dev->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT, IID_PPV_ARGS(&alloc));
    ID3D12GraphicsCommandList* list = nullptr;
    dev->CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, alloc, nullptr, IID_PPV_ARGS(&list));

    D3D12_HEAP_PROPERTIES def{}; def.Type = D3D12_HEAP_TYPE_DEFAULT;
    D3D12_RESOURCE_DESC rd{}; rd.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D; rd.Width = rd.Height = 4;
    rd.DepthOrArraySize = rd.MipLevels = 1; rd.Format = DXGI_FORMAT_R8G8B8A8_UNORM; rd.SampleDesc.Count = 1;
    rd.Flags = D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET;
    ID3D12Resource* rt = nullptr;
    if (FAILED(dev->CreateCommittedResource(&def, D3D12_HEAP_FLAG_NONE, &rd, D3D12_RESOURCE_STATE_RENDER_TARGET,
                                            nullptr, IID_PPV_ARGS(&rt)))) { printf("D3D12: texture failed\n"); return 1; }

    D3D12_DESCRIPTOR_HEAP_DESC hd{}; hd.Type = D3D12_DESCRIPTOR_HEAP_TYPE_RTV; hd.NumDescriptors = 1;
    ID3D12DescriptorHeap* heap = nullptr; dev->CreateDescriptorHeap(&hd, IID_PPV_ARGS(&heap));
    D3D12_CPU_DESCRIPTOR_HANDLE rtv = heap->GetCPUDescriptorHandleForHeapStart();
    dev->CreateRenderTargetView(rt, nullptr, rtv);

    D3D12_HEAP_PROPERTIES rb{}; rb.Type = D3D12_HEAP_TYPE_READBACK;
    D3D12_RESOURCE_DESC bd{}; bd.Dimension = D3D12_RESOURCE_DIMENSION_BUFFER; bd.Width = 256 * 4;
    bd.Height = bd.DepthOrArraySize = bd.MipLevels = 1; bd.SampleDesc.Count = 1; bd.Layout = D3D12_TEXTURE_LAYOUT_ROW_MAJOR;
    ID3D12Resource* buf = nullptr;
    dev->CreateCommittedResource(&rb, D3D12_HEAP_FLAG_NONE, &bd, D3D12_RESOURCE_STATE_COPY_DEST, nullptr, IID_PPV_ARGS(&buf));

    const float color[4] = {0.25f, 1.0f, 0.5f, 1.0f};
    list->ClearRenderTargetView(rtv, color, 0, nullptr);
    D3D12_RESOURCE_BARRIER bar{}; bar.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION; bar.Transition.pResource = rt;
    bar.Transition.StateBefore = D3D12_RESOURCE_STATE_RENDER_TARGET; bar.Transition.StateAfter = D3D12_RESOURCE_STATE_COPY_SOURCE;
    bar.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
    list->ResourceBarrier(1, &bar);
    D3D12_TEXTURE_COPY_LOCATION dst{}; dst.pResource = buf; dst.Type = D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT;
    dst.PlacedFootprint.Footprint = {DXGI_FORMAT_R8G8B8A8_UNORM, 4, 4, 1, 256};
    D3D12_TEXTURE_COPY_LOCATION src{}; src.pResource = rt; src.Type = D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX;
    list->CopyTextureRegion(&dst, 0, 0, 0, &src, nullptr);
    list->Close();
    ID3D12CommandList* lists[] = {list}; q->ExecuteCommandLists(1, lists);

    ID3D12Fence* fence = nullptr; dev->CreateFence(0, D3D12_FENCE_FLAG_NONE, IID_PPV_ARGS(&fence));
    HANDLE ev = CreateEventA(nullptr, FALSE, FALSE, nullptr);
    q->Signal(fence, 1); fence->SetEventOnCompletion(1, ev);
    if (WaitForSingleObject(ev, 10000) != WAIT_OBJECT_0) { printf("D3D12: GPU never finished\n"); return 1; }

    void* p = nullptr; D3D12_RANGE range{0, 4}; buf->Map(0, &range, &p);
    unsigned px = *(unsigned*)p; buf->Unmap(0, nullptr);
    printf("D3D12: pixel 0x%08x (expected 0xff80ff40, +-1 per channel)\n", px);
    unsigned r = px & 0xff, g = (px >> 8) & 0xff, b = (px >> 16) & 0xff;
    return (r >= 0x3f && r <= 0x40 && g == 0xff && b >= 0x7f && b <= 0x80) ? 0 : 1;
}

int main() {
    IDXGIFactory1* f = nullptr;
    if (SUCCEEDED(CreateDXGIFactory1(IID_PPV_ARGS(&f)))) {
        IDXGIAdapter1* a = nullptr;
        for (UINT i = 0; f->EnumAdapters1(i, &a) != DXGI_ERROR_NOT_FOUND; ++i) {
            DXGI_ADAPTER_DESC1 d{}; a->GetDesc1(&d);
            printf("adapter %u: %ls (%llu MB)\n", i, d.Description, (unsigned long long)(d.DedicatedVideoMemory >> 20));
        }
    }
    int r11 = testD3D11();
    int r12 = testD3D12();
    printf("loaded modules:\n");
    modulePath("dxgi.dll"); modulePath("d3d11.dll"); modulePath("d3d12.dll"); modulePath("d3d12core.dll");
    printf("RESULT d3d11=%s d3d12=%s\n", r11 ? "FAIL" : "PASS", r12 ? "FAIL" : "PASS");
    fflush(stdout);
    return r11 | (r12 << 1);
}
