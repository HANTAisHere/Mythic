# d3dtest

Smoke test for an engine's Direct3D path (D3DMetal or DXVK): creates a D3D11 and a D3D12 device,
clears a texture on the GPU, reads a pixel back and checks it. Prints `RESULT d3d11=PASS d3d12=PASS`.

```sh
brew install mingw-w64
x86_64-w64-mingw32-g++ -O1 -static -o d3dtest.exe d3dtest.cpp -ld3d11 -ld3d12 -ldxgi
WINEPREFIX=<container> WINEMSYNC=1 <engine>/wine/bin/wine64 d3dtest.exe
```

Results on an M1 (2026-11-29):

| Engine | D3D | d3d11 | d3d12 |
|---|---|---|---|
| Mythic Engine 2.6.1 (Wine 7.7) | D3DMetal 2.1 (bundled) | PASS | PASS |
| Mythic Engine 2.6.1 (Wine 7.7) | D3DMetal 4.0b3 | `d3d11.dll failed to initialize` | - |
| Mythic Engine 3.0.0 preview (Wine 9.0, CrossOver) | D3DMetal 3.0 (bundled) | PASS | PASS |
| Mythic Engine 3.0.0 preview (Wine 9.0, CrossOver) | D3DMetal 4.0b3 | PASS | PASS |
| Gcenx wine-devel 11.21 | wined3d / vkd3d on MoltenVK | PASS | PASS |

D3DMetal 4.0 needs ntdll's `__wine_unix_call_dispatcher`, which Wine 7.7 doesn't export.

`MythicTests/EngineIntegrationTests` runs this through the app's own container and launch code on each engine
(opt-in; see the comment at the top of that file).
