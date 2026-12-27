#include "../display.h"
#include "../png_texture.h"
#include <string.h>
#include <stdlib.h>
#include <stdio.h>
#include <PSGL/psgl.h>
#include <sys/tty.h>
#include <cell/pad.h>
#include <sysutil/sysutil_common.h>

static PsglDisplay* display;
static GLuint renderFramebuffer;
static unsigned renderHeight;
static unsigned referenceTextureBytes;
static const unsigned ReferenceTextureBudget = 224u * 1024 * 1024;
static bool padsInitialized;

struct PadSnapshot
{
    unsigned buttons, axes, packet;
};

static PadSnapshot pads[4];

struct Ps3Texture
{
    GLuint handle;
    GLuint referenceBuffer;
    unsigned referenceBytes;
    unsigned width, height, levels;
    bool renderTarget;
};

struct DecodedPng
{
    const void* pixels;
    DecodedPng* next;
};

static DecodedPng* decodedPngs;

struct Ps3RenderTargetBinding
{
    unsigned char type;
    int width, height, levels, samples;
    Ps3Texture* texture;
    unsigned colorBuffer;
};

struct Ps3PresentationParameters
{
    int width, height, surfaceFormat, samples;
    void* window;
    unsigned char fullscreen;
    int depthFormat, interval, orientation;
};

extern "C" int ps3_open_display()
{
    if (display == 0) {
        display = new PsglDisplay();
        if (!display->Open()) {
            delete display;
            display = 0;
            return 0;
        }
        const char message[] = "[PSGL] FNA opened a PS3 display\n";
        unsigned written;
        sys_tty_write(SYS_TTYP_PPU_STDOUT, message, sizeof(message) - 1, &written);
    }
    return static_cast<int>((display->Width() << 16) | display->Height());
}

extern "C" void ps3_close_display()
{
    if (padsInitialized) {
        cellPadEnd();
        padsInitialized = false;
        memset(pads, 0, sizeof(pads));
    }
    if (renderFramebuffer) glDeleteFramebuffersOES(1, &renderFramebuffer);
    renderFramebuffer = 0;
    renderHeight = 0;
    referenceTextureBytes = 0;
    delete display;
    display = 0;
}

extern "C" void* ps3_fna_allocate(int size)
{
    return size > 0 ? malloc(size) : 0;
}

extern "C" void ps3_fna_free(void* memory)
{
    free(memory);
}

struct FnaViewport
{
    int x, y, width, height;
    float minDepth, maxDepth;
};

struct FnaRectangle
{
    int x, y, width, height;
};

struct FnaColor
{
    float r, g, b, a;
};

static void Trace(const char* message)
{
    unsigned written;
    sys_tty_write(SYS_TTYP_PPU_STDOUT, message, strlen(message), &written);
}

static bool ReadPad(unsigned port, PadSnapshot& snapshot)
{
    if (port >= sizeof(pads) / sizeof(pads[0])) return false;
    if (!padsInitialized) padsInitialized = cellPadInit(4) == 0;
    if (!padsInitialized) return false;
    CellPadInfo2 info = {};
    if (cellPadGetInfo2(&info) != 0 ||
        !(info.port_status[port] & CELL_PAD_STATUS_CONNECTED)) {
        pads[port] = PadSnapshot();
        return false;
    }
    CellPadData data = {};
    if (cellPadGetData(port, &data) != 0) return false;
    PadSnapshot& current = pads[port];
    if (data.len >= 8) {
        const unsigned digital1 = data.button[CELL_PAD_BTN_OFFSET_DIGITAL1];
        const unsigned digital2 = data.button[CELL_PAD_BTN_OFFSET_DIGITAL2];
        // XNA Buttons bit flags.
        const unsigned buttons =
            ((digital1 & CELL_PAD_CTRL_UP) ? 0x0001 : 0) |
            ((digital1 & CELL_PAD_CTRL_DOWN) ? 0x0002 : 0) |
            ((digital1 & CELL_PAD_CTRL_LEFT) ? 0x0004 : 0) |
            ((digital1 & CELL_PAD_CTRL_RIGHT) ? 0x0008 : 0) |
            ((digital1 & CELL_PAD_CTRL_START) ? 0x0010 : 0) |
            ((digital1 & CELL_PAD_CTRL_SELECT) ? 0x0020 : 0) |
            ((digital1 & CELL_PAD_CTRL_L3) ? 0x0040 : 0) |
            ((digital1 & CELL_PAD_CTRL_R3) ? 0x0080 : 0) |
            ((digital2 & CELL_PAD_CTRL_L1) ? 0x0100 : 0) |
            ((digital2 & CELL_PAD_CTRL_R1) ? 0x0200 : 0) |
            ((digital2 & CELL_PAD_CTRL_CROSS) ? 0x1000 : 0) |
            ((digital2 & CELL_PAD_CTRL_CIRCLE) ? 0x2000 : 0) |
            ((digital2 & CELL_PAD_CTRL_SQUARE) ? 0x4000 : 0) |
            ((digital2 & CELL_PAD_CTRL_TRIANGLE) ? 0x8000 : 0) |
            ((digital2 & CELL_PAD_CTRL_L2) ? 0x00800000 : 0) |
            ((digital2 & CELL_PAD_CTRL_R2) ? 0x00400000 : 0);
        const unsigned axes =
            static_cast<unsigned>(data.button[CELL_PAD_BTN_OFFSET_ANALOG_LEFT_X]) |
            (static_cast<unsigned>(data.button[CELL_PAD_BTN_OFFSET_ANALOG_LEFT_Y]) << 8) |
            (static_cast<unsigned>(data.button[CELL_PAD_BTN_OFFSET_ANALOG_RIGHT_X]) << 16) |
            (static_cast<unsigned>(data.button[CELL_PAD_BTN_OFFSET_ANALOG_RIGHT_Y]) << 24);
        if (current.packet == 0 || buttons != current.buttons || axes != current.axes) {
            ++current.packet;
            current.buttons = buttons;
            current.axes = axes;
        }
    }
    snapshot = current;
    if (!snapshot.packet) snapshot.axes = 0x80808080;
    return true;
}

static int DecodePng(const unsigned* args, unsigned* result)
{
    unsigned& width = *reinterpret_cast<unsigned*>(args[2]);
    unsigned& height = *reinterpret_cast<unsigned*>(args[3]);
    unsigned& byteCount = *reinterpret_cast<unsigned*>(args[4]);
    width = height = byteCount = 0;
    unsigned char* pixels = DecodePngBuffer(reinterpret_cast<void*>(args[0]), args[1], width, height);
    *result = reinterpret_cast<unsigned>(pixels);
    if (pixels) {
        DecodedPng* entry = static_cast<DecodedPng*>(malloc(sizeof(DecodedPng)));
        if (!entry) {
            free(pixels);
            *result = width = height = 0;
            return 4;
        }
        entry->pixels = pixels;
        entry->next = decodedPngs;
        decodedPngs = entry;
        byteCount = width * height * 4;
        Trace("[PSGL] Decoded PNG image with CellOS\n");
    }
    return 4;
}

static DecodedPng** FindDecodedPng(const void* pixels)
{
    DecodedPng** entry = &decodedPngs;
    while (*entry && (*entry)->pixels != pixels) entry = &(*entry)->next;
    return entry;
}

static int CreateBuffer(GLenum target, bool dynamic, int size, unsigned* result)
{
    if (size <= 0) return -1;

    GLuint buffer = 0;
    glGenBuffers(1, &buffer);
    glBindBuffer(target, buffer);
    glBufferData(target, size, 0, dynamic ? GL_DYNAMIC_DRAW : GL_STATIC_DRAW);
    glBindBuffer(target, 0);
    if (!buffer || glGetError() != GL_NO_ERROR) {
        if (buffer) glDeleteBuffers(1, &buffer);
        return -1;
    }

    *result = buffer;
    return 4;
}

static bool UploadReferenceTexture(Ps3Texture& texture, unsigned x, unsigned y,
    unsigned width, unsigned height, const unsigned char* pixels)
{
    const GLenum target = GL_TEXTURE_REFERENCE_BUFFER_SCE;
    const unsigned pitch = (texture.width * 4 + 127) & ~127u;
    const unsigned bytes = pitch * texture.height;
    GLuint buffer = texture.referenceBuffer;
    const bool creating = buffer == 0;
    if (creating) {
        if (bytes > ReferenceTextureBudget - referenceTextureBytes) return false;
        glGenBuffers(1, &buffer);
        if (!buffer) return false;
    }
    glBindBuffer(target, buffer);
    if (creating) glBufferData(target, bytes, 0, GL_STATIC_DRAW);
    unsigned char* destination = static_cast<unsigned char*>(glMapBuffer(target, GL_WRITE_ONLY));
    bool success = destination != 0;
    if (success) {
        for (unsigned row = 0; row < height; ++row) {
            unsigned char* output = destination + (y + row) * pitch + x * 4;
            for (unsigned column = 0; column < width; ++column, pixels += 4, output += 4) {
                output[0] = pixels[3];
                output[1] = pixels[0];
                output[2] = pixels[1];
                output[3] = pixels[2];
            }
        }
        success = glUnmapBuffer(target) == GL_TRUE;
    }
    if (success && creating) {
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_ALLOCATION_HINT_SCE, GL_TEXTURE_LINEAR_GPU_SCE);
        glTextureReferenceSCE(GL_TEXTURE_2D, 1, texture.width, texture.height, 1, GL_ARGB_SCE, pitch, 0);
    }
    glBindBuffer(target, 0);
    if (glGetError() != GL_NO_ERROR) success = false;
    if (creating) {
        if (success) {
            texture.referenceBuffer = buffer;
            texture.referenceBytes = bytes;
            referenceTextureBytes += bytes;
        }
        else glDeleteBuffers(1, &buffer);
    }
    return success;
}

static bool ReadReferenceTexture(const Ps3Texture& texture, unsigned x, unsigned y,
    unsigned width, unsigned height, unsigned char* pixels)
{
    const GLenum target = GL_TEXTURE_REFERENCE_BUFFER_SCE;
    const unsigned pitch = (texture.width * 4 + 127) & ~127u;
    glBindBuffer(target, texture.referenceBuffer);
    const unsigned char* source = static_cast<const unsigned char*>(glMapBuffer(target, GL_READ_ONLY));
    bool success = source != 0;
    if (source) {
        for (unsigned row = 0; row < height; ++row) {
            const unsigned char* input = source + (y + row) * pitch + x * 4;
            for (unsigned column = 0; column < width; ++column, input += 4, pixels += 4) {
                pixels[0] = input[1];
                pixels[1] = input[2];
                pixels[2] = input[3];
                pixels[3] = input[0];
            }
        }
        success = glUnmapBuffer(target) == GL_TRUE;
    }
    glBindBuffer(target, 0);
    return glGetError() == GL_NO_ERROR && success;
}

int ps3_effect_call(const char* name, const unsigned* args);

extern "C" int ps3_fna3d_call(const char* name, const unsigned* args, unsigned* result)
{
    if (!strcmp(name, "FNA3D_Ps3PollSystem")) {
        cellSysutilCheckCallback();
        return 0;
    }
    if (!strcmp(name, "FNA3D_Ps3ReadPad")) {
        PadSnapshot snapshot = {};
        *result = ReadPad(args[0], snapshot);
        *reinterpret_cast<unsigned*>(args[1]) = snapshot.buttons;
        *reinterpret_cast<unsigned*>(args[2]) = snapshot.axes;
        *reinterpret_cast<unsigned*>(args[3]) = snapshot.packet;
        return 4;
    }
    if (!strcmp(name, "FNA3D_DecodePng")) return DecodePng(args, result);
    if (!strcmp(name, "FNA3D_Image_Free")) {
        void* pixels = reinterpret_cast<void*>(args[0]);
        DecodedPng** link = FindDecodedPng(pixels);
        if (*link) {
            DecodedPng* entry = *link;
            *link = entry->next;
            free(entry);
        }
        free(pixels);
        return 0;
    }
    if (!display) return -1;

    if (!strcmp(name, "FNA3D_CreateDevice")) {
        *result = reinterpret_cast<unsigned>(display);
        Trace("[PSGL] FNA3D created a device on the PS3 display\n");
        return 4;
    }

    if (reinterpret_cast<PsglDisplay*>(args[0]) != display) return -1;

    if (!strcmp(name, "FNA3D_SupportsDXT1") || !strcmp(name, "FNA3D_SupportsS3TC")) {
        *result = 0; // FNA decompresses XNB textures to Color for this backend.
        return 4;
    }

    if (!strcmp(name, "FNA3D_CreateTexture2D")) {
        const unsigned width = args[2], height = args[3], levels = args[4];
        GLint maximum = 0;
        glGetIntegerv(GL_MAX_TEXTURE_SIZE, &maximum);
        if (args[1] != 0 || !width || !height || !levels || levels > 16 ||
            maximum <= 0 || width > static_cast<unsigned>(maximum) || height > static_cast<unsigned>(maximum)) return -1;
        GLuint handle = 0;
        glGenTextures(1, &handle);
        if (!handle) return -1;
        glBindTexture(GL_TEXTURE_2D, handle);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        for (unsigned level = 0; level < levels; ++level) {
            const unsigned w = width >> level, h = height >> level;
            glTexImage2D(GL_TEXTURE_2D, level, GL_RGBA, w ? w : 1, h ? h : 1, 0,
                GL_RGBA, GL_UNSIGNED_BYTE, 0);
        }
        glBindTexture(GL_TEXTURE_2D, 0);
        if (glGetError() != GL_NO_ERROR) {
            glDeleteTextures(1, &handle);
            return -1;
        }
        Ps3Texture* texture = new Ps3Texture();
        texture->handle = handle;
        texture->referenceBuffer = 0;
        texture->width = width;
        texture->height = height;
        texture->levels = levels;
        texture->renderTarget = args[5] != 0;
        *result = reinterpret_cast<unsigned>(texture);
        Trace("[PSGL] FNA3D created a Color texture\n");
        return 4;
    }

    const bool readTexture = !strcmp(name, "FNA3D_GetTextureData2D");
    if (readTexture || !strcmp(name, "FNA3D_SetTextureData2D")) {
        Ps3Texture* texture = reinterpret_cast<Ps3Texture*>(args[1]);
        const unsigned x = args[2], y = args[3], w = args[4], h = args[5], level = args[6];
        if (!texture || level >= texture->levels || !w || !h || !args[7]) return -1;
        unsigned width = texture->width >> level, height = texture->height >> level;
        if (!width) width = 1;
        if (!height) height = 1;
        if (x > width || y > height || w > width - x || h > height - y ||
            static_cast<unsigned long long>(w) * h * 4 > args[8]) return -1;
        if (readTexture) {
            if (texture->referenceBuffer) {
                if (!ReadReferenceTexture(*texture, x, y, w, h,
                        reinterpret_cast<unsigned char*>(args[7]))) return -1;
                Trace("[PSGL] FNA3D read Color texture pixels from RSX memory\n");
                return 0;
            }
            GLint previous = 0;
            GLuint framebuffer = 0;
            glGetIntegerv(GL_FRAMEBUFFER_BINDING_OES, &previous);
            glGenFramebuffersOES(1, &framebuffer);
            if (!framebuffer) return -1;
            glBindFramebufferOES(GL_FRAMEBUFFER_OES, framebuffer);
            glFramebufferTexture2DOES(GL_FRAMEBUFFER_OES, GL_COLOR_ATTACHMENT0_EXT,
                GL_TEXTURE_2D, texture->handle, level);
            const bool complete = glCheckFramebufferStatusOES(GL_FRAMEBUFFER_OES) == GL_FRAMEBUFFER_COMPLETE_OES;
            if (complete) glReadPixels(x, y, w, h, GL_RGBA, GL_UNSIGNED_BYTE, reinterpret_cast<void*>(args[7]));
            glBindFramebufferOES(GL_FRAMEBUFFER_OES, previous);
            glDeleteFramebuffersOES(1, &framebuffer);
            const GLenum error = glGetError();
            if (!complete || error != GL_NO_ERROR) return -1;
            Trace("[PSGL] FNA3D read Color texture pixels\n");
            return 0;
        }
        glBindTexture(GL_TEXTURE_2D, texture->handle);
        const bool fullUpload = x == 0 && y == 0 && w == width && h == height;
        const void* pixels = reinterpret_cast<const void*>(args[7]);
        if (texture->referenceBuffer || (!texture->renderTarget && texture->levels == 1 &&
            fullUpload && (static_cast<unsigned long long>(w) * h * 4 >= 1024 * 1024 ||
                *FindDecodedPng(pixels)))) {
            const bool uploaded = UploadReferenceTexture(*texture, x, y, w, h,
                static_cast<const unsigned char*>(pixels));
            if (uploaded || texture->referenceBuffer) {
                glBindTexture(GL_TEXTURE_2D, 0);
                if (!uploaded) return -1;
                Trace("[PSGL] FNA3D uploaded Color texture to RSX memory\n");
                return 0;
            }
        }
        glTexSubImage2D(GL_TEXTURE_2D, level, x, y, w, h, GL_RGBA, GL_UNSIGNED_BYTE,
            reinterpret_cast<const void*>(args[7]));
        glBindTexture(GL_TEXTURE_2D, 0);
        if (glGetError() != GL_NO_ERROR) return -1;
        Trace("[PSGL] FNA3D uploaded Color texture pixels\n");
        return 0;
    }

    if (!strcmp(name, "FNA3D_AddDisposeTexture")) {
        Ps3Texture* texture = reinterpret_cast<Ps3Texture*>(args[1]);
        if (texture) {
            glDeleteTextures(1, &texture->handle);
            if (texture->referenceBuffer) {
                glDeleteBuffers(1, &texture->referenceBuffer);
                referenceTextureBytes -= texture->referenceBytes;
            }
            delete texture;
        }
        return 0;
    }

    if (!strcmp(name, "FNA3D_GenDepthStencilRenderbuffer")) {
        if (!args[1] || !args[2] || args[4]) return -1;
        GLenum format;
        switch (args[3]) {
            case 1: format = GL_DEPTH_COMPONENT16; break;
            case 2: format = GL_DEPTH_COMPONENT24; break;
            case 3: format = GL_DEPTH24_STENCIL8_SCE; break;
            default: return -1;
        }
        GLuint buffer = 0;
        glGenRenderbuffersOES(1, &buffer);
        glBindRenderbufferOES(GL_RENDERBUFFER_OES, buffer);
        glRenderbufferStorageOES(GL_RENDERBUFFER_OES, format, args[1], args[2]);
        glBindRenderbufferOES(GL_RENDERBUFFER_OES, 0);
        if (!buffer || glGetError() != GL_NO_ERROR) {
            if (buffer) glDeleteRenderbuffersOES(1, &buffer);
            return -1;
        }
        *result = buffer;
        return 4;
    }

    if (!strcmp(name, "FNA3D_AddDisposeRenderbuffer")) {
        const GLuint buffer = args[1];
        glDeleteRenderbuffersOES(1, &buffer);
        return glGetError() == GL_NO_ERROR ? 0 : -1;
    }

    if (!strcmp(name, "FNA3D_SetRenderTargets")) {
        if (!args[2]) {
            glBindFramebufferOES(GL_FRAMEBUFFER_OES, 0);
            renderHeight = 0;
            return glGetError() == GL_NO_ERROR ? 0 : -1;
        }
        if (args[2] != 1 || !args[1]) return -1;
        const Ps3RenderTargetBinding& target = *reinterpret_cast<const Ps3RenderTargetBinding*>(args[1]);
        if (target.type || target.samples || target.colorBuffer || !target.texture || !target.texture->renderTarget) return -1;
        if (!renderFramebuffer) glGenFramebuffersOES(1, &renderFramebuffer);
        if (!renderFramebuffer) return -1;
        glBindFramebufferOES(GL_FRAMEBUFFER_OES, renderFramebuffer);
        glFramebufferTexture2DOES(GL_FRAMEBUFFER_OES, GL_COLOR_ATTACHMENT0_EXT, GL_TEXTURE_2D, target.texture->handle, 0);
        glFramebufferRenderbufferOES(GL_FRAMEBUFFER_OES, GL_DEPTH_ATTACHMENT_OES, GL_RENDERBUFFER_OES, args[3]);
        glFramebufferRenderbufferOES(GL_FRAMEBUFFER_OES, GL_STENCIL_ATTACHMENT_OES, GL_RENDERBUFFER_OES, args[4] == 3 ? args[3] : 0);
        const GLenum status = glCheckFramebufferStatusOES(GL_FRAMEBUFFER_OES);
        if (status != GL_FRAMEBUFFER_COMPLETE_OES || glGetError() != GL_NO_ERROR) {
            glBindFramebufferOES(GL_FRAMEBUFFER_OES, 0);
            renderHeight = 0;
            return -1;
        }
        renderHeight = target.texture->height;
        return 0;
    }

    if (!strcmp(name, "FNA3D_ResolveTarget")) {
        if (!args[1]) return -1;
        const Ps3RenderTargetBinding& target = *reinterpret_cast<const Ps3RenderTargetBinding*>(args[1]);
        // Drawing goes directly into the only mip level of this texture.
        return !target.samples && target.levels == 1 ? 0 : -1;
    }

    if (!strcmp(name, "FNA3D_GenVertexBuffer")) {
        return CreateBuffer(GL_ARRAY_BUFFER, args[1] != 0, args[3], result);
    }

    if (!strcmp(name, "FNA3D_GenIndexBuffer")) {
        return CreateBuffer(GL_ELEMENT_ARRAY_BUFFER, args[1] != 0, args[3], result);
    }

    if (!strcmp(name, "FNA3D_SetIndexBufferData")) {
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, args[1]);
        GLint allocation = 0;
        glGetBufferParameteriv(GL_ELEMENT_ARRAY_BUFFER, GL_BUFFER_SIZE, &allocation);
        const unsigned capacity = allocation < 0 ? 0 : static_cast<unsigned>(allocation);
        const unsigned offset = args[2];
        const unsigned length = args[4];
        char details[160];
        snprintf(details, sizeof(details), "[PSGL] Index upload: buffer=%u capacity=%u offset=%u length=%u address=0x%08x options=%u\n",
            args[1], capacity, offset, length, args[3], args[5]);
        Trace(details);
        if (offset > capacity || length > capacity - offset || (length && args[3] < 0x10000)) {
            glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, 0);
            return -1;
        }
        if (args[5] == 1) { // SetDataOptions.Discard
            glBufferData(GL_ELEMENT_ARRAY_BUFFER, allocation, 0, GL_DYNAMIC_DRAW);
        }
        glBufferSubData(GL_ELEMENT_ARRAY_BUFFER, offset, length, reinterpret_cast<const void*>(args[3]));
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, 0);
        return glGetError() == GL_NO_ERROR ? 0 : -1;
    }

    if (!strcmp(name, "FNA3D_AddDisposeVertexBuffer") ||
        !strcmp(name, "FNA3D_AddDisposeIndexBuffer")) {
        const GLuint buffer = args[1];
        glDeleteBuffers(1, &buffer);
        return glGetError() == GL_NO_ERROR ? 0 : -1;
    }

    if (!strcmp(name, "FNA3D_DestroyDevice")) {
        // The GameWindow owns the PSGL surface and closes it after the GraphicsDevice.
        return 0;
    }

    if (!strcmp(name, "FNA3D_ResetBackbuffer")) {
        Ps3PresentationParameters* parameters = reinterpret_cast<Ps3PresentationParameters*>(args[1]);
        if (!parameters) return -1;
        glBindFramebufferOES(GL_FRAMEBUFFER_OES, 0);
        glViewport(0, 0, display->Width(), display->Height());
        glScissor(0, 0, display->Width(), display->Height());
        if (glGetError() != GL_NO_ERROR) return -1;
        renderHeight = 0;
        parameters->width = display->Width();
        parameters->height = display->Height();
        parameters->surfaceFormat = 0; // Color
        parameters->samples = 0;
        parameters->depthFormat = 2; // Depth24
        Trace("[PSGL] FNA3D reset the display backbuffer\n");
        return 0;
    }

    if (!strcmp(name, "FNA3D_GetBackbufferSize")) {
        *reinterpret_cast<int*>(args[1]) = display->Width();
        *reinterpret_cast<int*>(args[2]) = display->Height();
        return 0;
    }

    if (!strcmp(name, "FNA3D_GetBackbufferSurfaceFormat")) {
        *result = 0; // SurfaceFormat.Color
        return 4;
    }

    if (!strcmp(name, "FNA3D_GetBackbufferDepthFormat")) {
        *result = 2; // DepthFormat.Depth24, as selected by PsglDisplay.
        return 4;
    }

    if (!strcmp(name, "FNA3D_SupportsNoOverwrite")) {
        *result = 0; // Buffer updates use PSGL synchronization.
        return 4;
    }

    if (!strcmp(name, "FNA3D_GetMaxMultiSampleCount")) {
        *result = 0;
        return 4;
    }

    if (!strcmp(name, "FNA3D_GetMaxTextureSlots")) {
        GLint textures = 0;
        glGetIntegerv(GL_MAX_TEXTURE_IMAGE_UNITS_ARB, &textures);
        *reinterpret_cast<int*>(args[1]) = textures;
        *reinterpret_cast<int*>(args[2]) = 0; // Vertex texture sampling is outside this backend.
        return glGetError() == GL_NO_ERROR ? 0 : -1;
    }

    if (!strcmp(name, "FNA3D_SetViewport")) {
        const FnaViewport& viewport = *reinterpret_cast<const FnaViewport*>(args[1]);
        glViewport(viewport.x, static_cast<int>(renderHeight ? renderHeight : display->Height()) - viewport.y - viewport.height,
            viewport.width, viewport.height);
        glDepthRangef(viewport.minDepth, viewport.maxDepth);
        return glGetError() == GL_NO_ERROR ? 0 : -1;
    }

    if (!strcmp(name, "FNA3D_SetScissorRect")) {
        const FnaRectangle& scissor = *reinterpret_cast<const FnaRectangle*>(args[1]);
        glScissor(scissor.x, static_cast<int>(renderHeight ? renderHeight : display->Height()) - scissor.y - scissor.height,
            scissor.width, scissor.height);
        return glGetError() == GL_NO_ERROR ? 0 : -1;
    }

    if (!strcmp(name, "FNA3D_Clear")) {
        GLbitfield mask = 0;
        if (args[1] & 1) {
            const FnaColor& color = *reinterpret_cast<const FnaColor*>(args[2]);
            glClearColor(color.r, color.g, color.b, color.a);
            mask |= GL_COLOR_BUFFER_BIT;
        }
        if (args[1] & 2) {
            float depth;
            memcpy(&depth, args + 3, sizeof(depth));
            glClearDepthf(depth);
            mask |= GL_DEPTH_BUFFER_BIT;
        }
        if (args[1] & 4) {
            glClearStencil(static_cast<GLint>(args[4]));
            mask |= GL_STENCIL_BUFFER_BIT;
        }
        glClear(mask);
        return glGetError() == GL_NO_ERROR ? 0 : -1;
    }

    if (!strcmp(name, "FNA3D_SwapBuffers") && !args[1] && !args[2] && !args[3]) {
        static bool firstFrame = true;
        if (!display->Present()) return -1;
        if (firstFrame) {
            Trace("[PSGL] FNA3D presented its first frame\n");
            firstFrame = false;
        }
        return 0;
    }

    return ps3_effect_call(name, args);
}
