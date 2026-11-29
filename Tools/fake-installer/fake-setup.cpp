// A stand-in for an Inno Setup-style installer, for testing Mythic's "Install from .exe" flow.
// setup.exe copies itself to %TEMP%, starts that copy as the real installer, and exits at once;
// the copy waits 3 s, then installs "C:\Program Files\Fake Game\FakeGame.exe" and an uninstaller.
#include <windows.h>
#include <cstdio>
#include <cstring>

int main(int argc, char** argv) {
    char self[MAX_PATH];
    GetModuleFileNameA(nullptr, self, MAX_PATH);

    if (argc < 2 || strcmp(argv[1], "--child") != 0) {
        char temp[MAX_PATH], copy[MAX_PATH], command[MAX_PATH * 2];
        GetTempPathA(MAX_PATH, temp);
        snprintf(copy, sizeof copy, "%ssetup.tmp.exe", temp);
        CopyFileA(self, copy, FALSE);
        snprintf(command, sizeof command, "\"%s\" --child", copy);
        STARTUPINFOA si{}; si.cb = sizeof si;
        PROCESS_INFORMATION pi{};
        if (!CreateProcessA(nullptr, command, nullptr, nullptr, FALSE, 0, nullptr, nullptr, &si, &pi)) return 1;
        printf("setup: handed off to child, exiting\n");
        return 0;  // like Inno Setup: the process the user started is gone long before the install is
    }

    Sleep(3000);
    CreateDirectoryA("C:\\Program Files\\Fake Game", nullptr);
    CopyFileA(self, "C:\\Program Files\\Fake Game\\FakeGame.exe", FALSE);
    CopyFileA(self, "C:\\Program Files\\Fake Game\\unins000.exe", FALSE);
    printf("child: installed\n");
    return 0;
}
