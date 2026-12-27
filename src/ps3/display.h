#ifndef CELESTE_PS3_DISPLAY_H
#define CELESTE_PS3_DISPLAY_H

struct PSGLcontext;
struct PSGLdevice;

class PsglDisplay
{
public:
    PsglDisplay();
    ~PsglDisplay();

    bool Open();
    bool Present();
    unsigned int Width() const { return width_; }
    unsigned int Height() const { return height_; }

private:
    PsglDisplay(const PsglDisplay&);
    PsglDisplay& operator=(const PsglDisplay&);

    bool initialized_;
    PSGLcontext* context_;
    PSGLdevice* device_;
    unsigned int width_;
    unsigned int height_;
};

#endif
