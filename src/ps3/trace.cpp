#include <stdio.h>
#include <string.h>
#include <sys/tty.h>

// Method IDs refer to source/trace.tsv in this build. No scene or timing logic here.
extern "C" void ppu_trace(int method, int phase, long long value)
{
    static const char* const events[] = { "enter", "return", "state", "scene_present" };
    if (phase < 0 || phase >= 4) return;
    char line[128];
    unsigned written;
    snprintf(line, sizeof(line), "[CIL] method=%d event=%s value=%lld\n", method, events[phase], value);
    sys_tty_write(SYS_TTYP_PPU_STDOUT, line, strlen(line), &written);
}
