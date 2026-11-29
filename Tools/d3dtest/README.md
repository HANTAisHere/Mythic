# d3dtest

Smoke test for an engine's Direct3D path (D3DMetal or DXVK): creates a D3D11 and a D3D12 device,
clears a texture on the GPU, reads a pixel back and checks it. Prints `RESULT d3d11=PASS d3d12=PASS`.

```sh
brew install mingw-w64
x86_64-w64-mingw32-g++ -O1 -static -o d3dtest.exe d3dtest.cpp -ld3d11 -ld3d12 -ldxgi
WINEPREFIX=<container> WINEMSYNC=1 <engine>/wine/bin/wine64 d3dtest.exe
```

Known results on Mythic Engine 2.6.1 (Wine 7.7):
- D3DMetal 2.1 (bundled): both PASS.
- D3DMetal 4.0b3: `d3d11.dll failed to initialize`. 4.0 needs `__wine_unix_call_dispatcher` and
  `__wine_init_unix_call` from ntdll, which Wine 7.7 doesn't export. It needs a newer Wine engine.
