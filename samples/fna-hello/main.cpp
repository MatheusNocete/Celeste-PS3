#include "display.h"
#include <PSGL/psgl.h>
#include <cell/dbgfont.h>
#include <sys/tty.h>
#include <stdio.h>
#include <string.h>

extern "C" int dna_main(int argc, char** argv);

static void Trace(const char* text)
{
    unsigned written;
    sys_tty_write(SYS_TTYP_PPU_STDOUT, text, strlen(text), &written);
}

extern "C" int Show(const char* text, int xPercent, int yPercent, int blue)
{
    char message[128];
    snprintf(message, sizeof(message), "[FNA] Managed draw request: %s at %d,%d blue=%d\n", text, xPercent, yPercent, blue);
    Trace(message);
    PsglDisplay display;
    if (!display.Open()) return 20;
    CellDbgFontConfig font = {};
    font.bufSize = 256;
    font.screenWidth = display.Width();
    font.screenHeight = display.Height();
    if (cellDbgFontInit(&font)) return 21;
    int result = 0;
    for (unsigned frame = 0; frame < 600; ++frame) {
        glClearColor(0.05f, 0.09f, blue / 255.0f, 1.0f);
        glClear(GL_COLOR_BUFFER_BIT);
        if (cellDbgFontPuts(xPercent / 100.0f - 0.16f, yPercent / 100.0f, 2.5f, 0xffffffff, text) < 0 ||
            cellDbgFontDraw() < 0 || !display.Present()) {
            result = 22;
            break;
        }
        if (frame == 0) Trace("[FNA] First frame presented\n");
    }
    cellDbgFontExit();
    if (result == 0) Trace("[FNA] 600 frames presented\n");
    return result;
}

int main()
{
    Trace("[FNA] Starting managed Hello\n");
    char runtime[] = "dna";
    char assembly[] = "/app_home/Hello.exe";
    char verbose[] = "-v";
    char* args[] = {runtime, verbose, assembly, 0};
    return dna_main(3, args);
}
