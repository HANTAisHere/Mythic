// Imports a function Wine's own msvcp140.dll doesn't have: "unimplemented function msvcp140.dll...".
__declspec(dllimport) void MythicTestOnly_Missing(void);
int main(void) { MythicTestOnly_Missing(); return 0; }
