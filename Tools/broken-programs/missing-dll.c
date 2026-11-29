// Imports from PhysXLoader.dll, which neither Wine nor a fresh container has: "import_dll Library ... not found".
__declspec(dllimport) void *NxCreatePhysicsSDK(void);
int main(void) { return NxCreatePhysicsSDK() != 0; }
