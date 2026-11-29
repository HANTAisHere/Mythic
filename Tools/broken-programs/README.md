# Broken programs

Small Windows programs that fail the way real games do, for `LaunchFailureIntegrationTests`.

```sh
cd Tools/broken-programs
x86_64-w64-mingw32-dlltool -d physxloader-fake.def -l libphysxloader.a
x86_64-w64-mingw32-dlltool -d msvcp140-fake.def -l libmsvcp140fake.a
x86_64-w64-mingw32-gcc -o missing-dll.exe missing-dll.c -L. -lphysxloader
x86_64-w64-mingw32-gcc -o unimplemented-function.exe unimplemented-function.c -L. -lmsvcp140fake
x86_64-w64-mingw32-gcc -o null-crash.exe null-crash.c
x86_64-w64-mingw32-gcc -o quits-silently.exe quits-silently.c
```
