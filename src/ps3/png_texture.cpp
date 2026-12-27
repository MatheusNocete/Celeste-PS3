#include "png_texture.h"

#include <Cg/cgGL.h>
#include <cell/codec/pngdec.h>
#include <cell/sysmodule.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

namespace
{

void* Allocate(uint32_t size, void*)
{
    return malloc(size);
}

int32_t Free(void* memory, void*)
{
    free(memory);
    return 0;
}

unsigned char* Decode(CellPngDecMainHandle decoder, CellPngDecSubHandle stream,
                      unsigned int& width, unsigned int& height)
{
    CellPngDecInfo info = {};
    GLint maxTextureSize = 0;
    glGetIntegerv(GL_MAX_TEXTURE_SIZE, &maxTextureSize);
    const int32_t headerStatus = cellPngDecReadHeader(decoder, stream, &info);
    if (headerStatus != CELL_OK || maxTextureSize <= 0
        || info.imageWidth == 0 || info.imageHeight == 0
        || info.imageWidth > static_cast<unsigned int>(maxTextureSize)
        || info.imageHeight > static_cast<unsigned int>(maxTextureSize)) {
        fprintf(stderr, "[PNG] Header or dimensions rejected: %08x, %ux%u (limit %d)\n",
                static_cast<unsigned>(headerStatus), info.imageWidth, info.imageHeight, maxTextureSize);
        return 0;
    }

    CellPngDecInParam input = {};
    input.outputMode = CELL_PNGDEC_TOP_TO_BOTTOM;
    input.outputColorSpace = CELL_PNGDEC_RGBA;
    input.outputBitDepth = 8;
    input.outputPackFlag = CELL_PNGDEC_1BYTE_PER_1PIXEL;
    const unsigned transparencyChunk = 1u << 4; // tRNS in the PNG decoder's chunk flags.
    const bool hasAlpha = info.colorSpace == CELL_PNGDEC_RGBA ||
        info.colorSpace == CELL_PNGDEC_GRAYSCALE_ALPHA ||
        (info.chunkInformation & transparencyChunk) != 0;
    input.outputAlphaSelect = hasAlpha ? CELL_PNGDEC_STREAM_ALPHA : CELL_PNGDEC_FIX_ALPHA;
    input.outputColorAlpha = 255;
    CellPngDecOutParam output = {};
    const int32_t parameterStatus = cellPngDecSetParameter(decoder, stream, &input, &output);
    if (parameterStatus != CELL_OK
        || output.outputComponents != 4 || output.outputBitDepth != 8
        || output.outputWidth != info.imageWidth || output.outputHeight != info.imageHeight) {
        fprintf(stderr, "[PNG] Output format rejected: %08x, stride %llu, height %u\n",
                static_cast<unsigned>(parameterStatus), static_cast<unsigned long long>(output.outputWidthByte),
                output.outputHeight);
        return 0;
    }

    const uint64_t stride = static_cast<uint64_t>(output.outputWidth) * output.outputComponents;
    const uint64_t byteCount = stride * output.outputHeight;
    if (byteCount > static_cast<size_t>(-1)) {
        return 0;
    }
    unsigned char* pixels = static_cast<unsigned char*>(malloc(static_cast<size_t>(byteCount)));
    if (!pixels) {
        return 0;
    }
    CellPngDecDataCtrlParam control = { stride };
    CellPngDecDataOutInfo data = {};
    const int32_t decodeStatus = cellPngDecDecodeData(decoder, stream, pixels, &control, &data);
    if (decodeStatus != CELL_OK
        || data.status != CELL_PNGDEC_DEC_STATUS_FINISH) {
        fprintf(stderr, "[PNG] Decode failed: %08x, status %u\n",
                static_cast<unsigned>(decodeStatus), static_cast<unsigned>(data.status));
        free(pixels);
        return 0;
    }

    width = info.imageWidth;
    height = info.imageHeight;
    return pixels;
}

unsigned char* LoadPng(const CellPngDecSrc& source, unsigned int& width, unsigned int& height)
{
    const int32_t moduleStatus = cellSysmoduleLoadModule(CELL_SYSMODULE_PNGDEC);
    if (moduleStatus != CELL_OK) {
        fprintf(stderr, "[PNG] Module load failed: %08x\n", static_cast<unsigned>(moduleStatus));
        return 0;
    }

    CellPngDecThreadInParam input = {};
    input.spuThreadEnable = CELL_PNGDEC_SPU_THREAD_DISABLE;
    input.ppuThreadPriority = 1000;
    input.cbCtrlMallocFunc = Allocate;
    input.cbCtrlFreeFunc = Free;
    CellPngDecMainHandle decoder = 0;
    CellPngDecThreadOutParam output = {};
    unsigned char* pixels = 0;
    const int32_t createStatus = cellPngDecCreate(&decoder, &input, &output);
    if (createStatus == CELL_OK) {
        CellPngDecSubHandle stream = 0;
        CellPngDecOpnInfo openInfo = {};
        const int32_t openStatus = cellPngDecOpen(decoder, &stream, &source, &openInfo);
        if (openStatus == CELL_OK) {
            pixels = Decode(decoder, stream, width, height);
            cellPngDecClose(decoder, stream);
        } else {
            fprintf(stderr, "[PNG] Stream open failed: %08x\n", static_cast<unsigned>(openStatus));
        }
        cellPngDecDestroy(decoder);
    } else {
        fprintf(stderr, "[PNG] Decoder creation failed: %08x\n", static_cast<unsigned>(createStatus));
    }
    cellSysmoduleUnloadModule(CELL_SYSMODULE_PNGDEC);
    return pixels;
}

}

unsigned char* DecodePngBuffer(void* data, unsigned int size, unsigned int& width, unsigned int& height)
{
    CellPngDecSrc source = {};
    source.srcSelect = CELL_PNGDEC_BUFFER;
    source.streamPtr = data;
    source.streamSize = size;
    return LoadPng(source, width, height);
}

PngTexture::PngTexture()
    : texture_(0), quad_(0), shaders_(0), vertex_(0), fragment_(0), position_(0), uv_(0),
      sampler_(0), width_(0), height_(0)
{
}

PngTexture::~PngTexture()
{
    if (texture_) {
        glDeleteTextures(1, &texture_);
    }
    if (quad_) {
        glDeleteBuffers(1, &quad_);
    }
    if (shaders_) {
        cgDestroyContext(shaders_);
    }
}

bool PngTexture::Load(const char* path, unsigned char (&sourceCenter)[4])
{
    CellPngDecSrc source = {};
    source.srcSelect = CELL_PNGDEC_FILE;
    source.fileName = path;
    unsigned char* pixels = LoadPng(source, width_, height_);
    if (!pixels) {
        return false;
    }
    memcpy(sourceCenter, pixels + (static_cast<size_t>(height_ / 2) * width_ + width_ / 2) * 4,
           sizeof(sourceCenter));

    glGenTextures(1, &texture_);
    glBindTexture(GL_TEXTURE_2D, texture_);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, width_, height_, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    free(pixels);
    static const GLfloat vertices[][6] = {
        { -1.f, -1.f, 0.f, 1.f, 0.f, 1.f },
        {  1.f, -1.f, 0.f, 1.f, 1.f, 1.f },
        { -1.f,  1.f, 0.f, 1.f, 0.f, 0.f },
        {  1.f,  1.f, 0.f, 1.f, 1.f, 0.f }
    };
    glGenBuffers(1, &quad_);
    glBindBuffer(GL_ARRAY_BUFFER, quad_);
    glBufferData(GL_ARRAY_BUFFER, sizeof(vertices), vertices, GL_STATIC_DRAW);
    glBindBuffer(GL_ARRAY_BUFFER, 0);
    if (!texture_ || !quad_ || glGetError() != GL_NO_ERROR) {
        return false;
    }

    shaders_ = cgCreateContext();
    if (!shaders_) {
        return false;
    }
    vertex_ = cgCreateProgramFromFile(shaders_, CG_BINARY, "/app_home/texture_copy.vpo",
                                      CG_PROFILE_SCE_VP_RSX, 0, 0);
    fragment_ = cgCreateProgramFromFile(shaders_, CG_BINARY, "/app_home/texture_copy.fpo",
                                        CG_PROFILE_SCE_FP_RSX, 0, 0);
    if (!vertex_ || !fragment_) {
        return false;
    }
    cgGLLoadProgram(vertex_);
    cgGLLoadProgram(fragment_);
    position_ = cgGetNamedParameter(vertex_, "position");
    uv_ = cgGetNamedParameter(vertex_, "uv");
    sampler_ = cgGetNamedParameter(fragment_, "image");
    return position_ && uv_ && sampler_ && cgGetError() == CG_NO_ERROR;
}

void PngTexture::Draw(unsigned int screenWidth, unsigned int screenHeight) const
{
    const float imageAspect = static_cast<float>(width_) / height_;
    const float screenAspect = static_cast<float>(screenWidth) / screenHeight;
    const unsigned int width = imageAspect < screenAspect ? screenHeight * imageAspect : screenWidth;
    const unsigned int height = imageAspect > screenAspect ? screenWidth / imageAspect : screenHeight;
    glClearColor(0.f, 0.f, 0.f, 1.f);
    glClear(GL_COLOR_BUFFER_BIT);
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_CULL_FACE);
    glViewport((screenWidth - width) / 2, (screenHeight - height) / 2, width, height);
    cgGLEnableProfile(CG_PROFILE_SCE_VP_RSX);
    cgGLEnableProfile(CG_PROFILE_SCE_FP_RSX);
    cgGLBindProgram(vertex_);
    cgGLBindProgram(fragment_);
    cgGLSetTextureParameter(sampler_, texture_);
    cgGLEnableTextureParameter(sampler_);
    glBindBuffer(GL_ARRAY_BUFFER, quad_);
    cgGLSetParameterPointer(position_, 4, GL_FLOAT, 6 * sizeof(GLfloat), 0);
    cgGLSetParameterPointer(uv_, 2, GL_FLOAT, 6 * sizeof(GLfloat), reinterpret_cast<void*>(4 * sizeof(GLfloat)));
    cgGLEnableClientState(position_);
    cgGLEnableClientState(uv_);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
    cgGLDisableClientState(uv_);
    cgGLDisableClientState(position_);
    glBindBuffer(GL_ARRAY_BUFFER, 0);
    cgGLDisableTextureParameter(sampler_);
    cgGLDisableProfile(CG_PROFILE_SCE_FP_RSX);
    cgGLDisableProfile(CG_PROFILE_SCE_VP_RSX);
    glViewport(0, 0, screenWidth, screenHeight);
}
