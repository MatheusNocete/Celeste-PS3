#ifndef CELESTE_PS3_PNG_TEXTURE_H
#define CELESTE_PS3_PNG_TEXTURE_H

#include <PSGL/psgl.h>
#include <Cg/cg.h>

unsigned char* DecodePngBuffer(void* data, unsigned int size, unsigned int& width, unsigned int& height);

class PngTexture
{
public:
    PngTexture();
    ~PngTexture();

    bool Load(const char* path, unsigned char (&sourceCenter)[4]);
    void Draw(unsigned int screenWidth, unsigned int screenHeight) const;

private:
    PngTexture(const PngTexture&);
    PngTexture& operator=(const PngTexture&);

    GLuint texture_;
    GLuint quad_;
    CGcontext shaders_;
    CGprogram vertex_;
    CGprogram fragment_;
    CGparameter position_;
    CGparameter uv_;
    CGparameter sampler_;
    unsigned int width_;
    unsigned int height_;
};

#endif
