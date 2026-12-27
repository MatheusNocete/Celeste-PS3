#include "display.h"

#include <PSGL/psgl.h>

PsglDisplay::PsglDisplay()
    : initialized_(false), context_(0), device_(0), width_(0), height_(0)
{
}

PsglDisplay::~PsglDisplay()
{
    if (context_) {
        psglMakeCurrent(0, 0);
        psglDestroyContext(context_);
    }
    if (device_) {
        psglDestroyDevice(device_);
    }
    if (initialized_) {
        psglExit();
    }
}

bool PsglDisplay::Open()
{
    PSGLinitOptions options = {};
    options.enable = PSGL_INIT_MAX_SPUS | PSGL_INIT_INITIALIZE_SPUS;
    options.maxSPUs = 1;
    options.initializeSPUs = GL_TRUE;
    psglInit(&options);
    initialized_ = true;

    device_ = psglCreateDeviceAuto(GL_ARGB_SCE, GL_DEPTH_COMPONENT24, GL_MULTISAMPLING_NONE_SCE);
    if (!device_) {
        return false;
    }

    context_ = psglCreateContext();
    if (!context_) {
        return false;
    }
    psglMakeCurrent(context_, device_);
    psglResetCurrentContext();
    psglGetDeviceDimensions(device_, &width_, &height_);
    glViewport(0, 0, width_, height_);
    return width_ > 0 && height_ > 0 && glGetError() == GL_NO_ERROR;
}

bool PsglDisplay::Present()
{
    psglSwap();
    return glGetError() == GL_NO_ERROR;
}
