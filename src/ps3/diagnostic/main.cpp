#include <sys/tty.h>

extern "C" int dna_main(int argc, char** argv);

int main()
{
    const char message[] = "[PPU] DotNetAnywhere starting /app_home/Celeste.exe\n";
    unsigned written;
    sys_tty_write(SYS_TTYP_PPU_STDOUT, message, sizeof(message) - 1, &written);
    char runtime[] = "dna";
    char assembly[] = "/app_home/Celeste.exe";
    char* args[] = {runtime, assembly, 0};
    return dna_main(2, args);
}
