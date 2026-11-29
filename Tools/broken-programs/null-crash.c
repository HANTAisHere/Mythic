// Writes to address 0: the classic "page fault on write access to 0x0000000000000000".
int main(void) { volatile int *p = 0; *p = 1; return 0; }
