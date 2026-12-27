#include <stdio.h>

static U32 atlasU32(const unsigned char *data) {
    return (U32)data[0] | ((U32)data[1] << 8) |
        ((U32)data[2] << 16) | ((U32)data[3] << 24);
}

static int readAtlasHeader(FILE *file, unsigned char *header, U32 *width, U32 *height) {
    if (fread(header, 1, 9, file) != 9) return 0;
    *width = atlasU32(header);
    *height = atlasU32(header + 4);
    return *width && *height && *width <= (64u * 1024 * 1024) / 4 / *height;
}

static tAsyncCall *Diagnostic_DescribeAtlas(PTR self, PTR parameters, PTR result) {
    char path[1024];
    *(U32*)result = 0;
    if (entryPath(((HEAP_PTR*)parameters)[0], path, sizeof(path))) return NULL;
    FILE *file = fopen(path, "rb");
    if (!file) return NULL;
    unsigned char header[9];
    U32 width, height;
    int valid = readAtlasHeader(file, header, &width, &height);
    fclose(file);
    if (valid) {
        *(((U32**)parameters)[1]) = width;
        *(((U32**)parameters)[2]) = height;
        *(U32*)result = 1;
    }
    return NULL;
}

typedef struct AtlasInput {
    FILE *file;
    unsigned char bytes[32768];
    U32 offset, length;
} AtlasInput;

static inline int atlasByte(AtlasInput *input) {
    if (input->offset == input->length) {
        input->length = fread(input->bytes, 1, sizeof(input->bytes), input->file);
        input->offset = 0;
        if (!input->length) return -1;
    }
    return input->bytes[input->offset++];
}

static tAsyncCall *Diagnostic_DecodeAtlas(PTR self, PTR parameters, PTR result) {
    char path[1024];
    *(HEAP_PTR*)result = NULL;
    if (entryPath(((HEAP_PTR*)parameters)[0], path, sizeof(path))) return NULL;
    FILE *file = fopen(path, "rb");
    if (!file) return NULL;
    unsigned char header[9];
    U32 width, height;
    if (!readAtlasHeader(file, header, &width, &height)) {
        fclose(file);
        return NULL;
    }
    U32 remaining = width * height;
    HEAP_PTR array = SystemArray_NewVector(types[TYPE_SYSTEM_ARRAY_BYTE], remaining * 4);
    unsigned char *pixels = SystemArray_GetElements(array);
    AtlasInput input;
    input.file = file;
    input.offset = input.length = 0;
    while (remaining) {
        int count = atlasByte(&input);
        int a = header[8] == 1 ? atlasByte(&input) : 255;
        int b = 0, g = 0, r = 0;
        if (a > 0) {
            b = atlasByte(&input);
            g = atlasByte(&input);
            r = atlasByte(&input);
        }
        if (count <= 0 || (U32)count > remaining || a < 0 || b < 0 || g < 0 || r < 0) {
            fclose(file);
            return NULL;
        }
        remaining -= count;
        for (int i = 0; i < count; ++i) {
            *pixels++ = r;
            *pixels++ = g;
            *pixels++ = b;
            *pixels++ = a;
        }
    }
    fclose(file);
    *(((U32**)parameters)[1]) = width;
    *(((U32**)parameters)[2]) = height;
    *(HEAP_PTR*)result = array;
    return NULL;
}
