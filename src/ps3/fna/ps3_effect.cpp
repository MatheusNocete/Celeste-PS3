#include "mojoshader.h"

#include <Cg/cgGL.h>
#include <stdio.h>
#include <ctype.h>
#include <string>
#include <sys/tty.h>
#include <string.h>

struct Ps3Shader
{
    const MOJOSHADER_parseData* parsed;
    unsigned references;
    CGprogram program;
};

static void Log(const char* message)
{
    unsigned int written;
    sys_tty_write(SYS_TTYP_PPU_STDOUT, message, strlen(message), &written);
}

static CGcontext cgContext;
static std::string shaderError;

static void Replace(std::string& text, const std::string& oldText, const std::string& newText)
{
    size_t offset = 0;
    while ((offset = text.find(oldText, offset)) != std::string::npos) {
        text.replace(offset, oldText.size(), newText);
        offset += newText.size();
    }
}

static std::string ConvertHlsl(const char* hlsl)
{
    std::string source(hlsl);
    size_t offset = source.find("cbuffer ");
    if (offset != std::string::npos) {
        const size_t begin = source.find('{', offset);
        const size_t end = source.find("};", begin);
        if (begin != std::string::npos && end != std::string::npos) {
            source.erase(end, 2);
            source.erase(offset, begin - offset + 1);
            Replace(source, "float4 uniforms_", "uniform float4 uniforms_");
            Replace(source, "int4 uniforms_", "uniform int4 uniforms_");
            Replace(source, "bool uniforms_", "uniform bool uniforms_");
        }
    }

    offset = 0;
    while ((offset = source.find("Texture2D ", offset)) != std::string::npos) {
        const size_t end = source.find(';', offset);
        if (end == std::string::npos) break;
        source.erase(offset, end - offset + 1);
    }

    offset = 0;
    while ((offset = source.find("SamplerState s", offset)) != std::string::npos) {
        const size_t name = offset + strlen("SamplerState ");
        const size_t end = source.find(';', name);
        const size_t nameEnd = source.find(' ', name);
        if (end == std::string::npos || nameEnd == std::string::npos || nameEnd >= end) break;
        const std::string sampler = source.substr(name, nameEnd - name);
        const std::string binding = "uniform sampler2D " + sampler + " : TEXUNIT" + sampler.substr(1) + ";";
        source.replace(offset, end - offset + 1, binding);
        offset += binding.size();
    }

    offset = 0;
    while ((offset = source.find("_texture.Sample(", offset)) != std::string::npos) {
        size_t start = offset;
        while (start > 0 && (isalnum(static_cast<unsigned char>(source[start - 1])) ||
            source[start - 1] == '_')) --start;
        source.replace(start, offset + strlen("_texture.Sample(") - start, "tex2D(");
        offset = start + strlen("tex2D(");
    }

    Replace(source, "SV_Position", "POSITION");
    Replace(source, "SV_Target", "COLOR");
    offset = source.find(" output = (");
    if (offset != std::string::npos) {
        const size_t end = source.find(';', offset);
        if (end != std::string::npos)
            source.erase(offset + strlen(" output"), end - offset - strlen(" output"));
    }
    return source;
}

static CGprogram CompileProgram(const MOJOSHADER_parseData& shader, const char* entry)
{
    if (!cgContext) {
        cgRTCgcInit();
        cgContext = cgCreateContext();
        if (!cgContext) {
            shaderError = "Could not create the PSGL Cg context.";
            return 0;
        }
    }

    const std::string source = ConvertHlsl(shader.output);
    const CGprofile profile = shader.shader_type == MOJOSHADER_TYPE_VERTEX ?
        CG_PROFILE_SCE_VP_RSX : CG_PROFILE_SCE_FP_RSX;
    CGprogram program = cgCreateProgram(cgContext, CG_SOURCE, source.c_str(), profile, entry, 0);
    if (!program) {
        const char* listing = cgGetLastListing(cgContext);
        shaderError = listing ? listing : cgGetErrorString(cgGetError());
        return 0;
    }

    cgGLLoadProgram(program);
    if (cgGetError() != CG_NO_ERROR) {
        shaderError = "PSGL rejected the RSX program.";
        cgDestroyProgram(program);
        return 0;
    }

    return program;
}

static void* ParseShader(const void*, const char* entry, const unsigned char* bytecode,
    unsigned size, const MOJOSHADER_swizzle* swizzles, unsigned swizzleCount,
    const MOJOSHADER_samplerMap* samplers, unsigned samplerCount)
{
    Ps3Shader* shader = new Ps3Shader();
    shader->parsed = MOJOSHADER_parse("hlsl", entry, bytecode, size,
        swizzles, swizzleCount, samplers, samplerCount, 0, 0, 0);
    shader->program = 0;
    if (!shader->parsed->error_count && shader->parsed->output) {
        shader->program = CompileProgram(*shader->parsed, entry);
        if (!shader->program) {
            MOJOSHADER_freeParseData(shader->parsed);
            delete shader;
            return 0;
        }
    }
    shader->references = 1;
    return shader;
}

static MOJOSHADER_parseData* GetParsedShader(void* handle)
{
    return const_cast<MOJOSHADER_parseData*>(static_cast<Ps3Shader*>(handle)->parsed);
}

static void AddShaderReference(void* handle)
{
    ++static_cast<Ps3Shader*>(handle)->references;
}

static void DeleteShader(const void*, void* handle)
{
    Ps3Shader* shader = static_cast<Ps3Shader*>(handle);
    if (!shader || --shader->references) return;
    if (shader->program) cgDestroyProgram(shader->program);
    MOJOSHADER_freeParseData(shader->parsed);
    delete shader;
}

static const char* ShaderError(const void*)
{
    return shaderError.empty() ? "MojoShader could not allocate a PS3 shader record." : shaderError.c_str();
}

static MOJOSHADER_effectShaderContext ShaderContext()
{
    MOJOSHADER_effectShaderContext context = {};
    context.compileShader = ParseShader;
    context.getParseData = GetParsedShader;
    context.shaderAddRef = AddShaderReference;
    context.deleteShader = DeleteShader;
    context.getError = ShaderError;
    return context;
}

int ps3_effect_call(const char* name, const unsigned* args)
{
    if (!strcmp(name, "FNA3D_CreateEffect")) {
        unsigned* effectHandle = reinterpret_cast<unsigned*>(args[3]);
        unsigned* effectData = reinterpret_cast<unsigned*>(args[4]);
        const unsigned* managedArray = reinterpret_cast<const unsigned*>(args[1]);
        if (!effectHandle || !effectData || !managedArray || !args[2] || args[2] > *managedArray)
            return -1;

        const MOJOSHADER_effectShaderContext context = ShaderContext();
        const unsigned char* bytes = reinterpret_cast<const unsigned char*>(managedArray + 1);
        MOJOSHADER_effect* effect = MOJOSHADER_compileEffect(bytes, args[2], 0, 0, 0, 0, &context);
        if (effect->error_count) {
            for (int i = 0; i < effect->error_count; ++i) {
                Log("[PSGL] MojoShader: ");
                Log(effect->errors[i].error);
                Log("\n");
            }
            MOJOSHADER_deleteEffect(effect);
            return -1;
        }

        for (int i = 0; i < effect->param_count; ++i) {
            if (effect->params[i].value.name) {
                Log("[PSGL] Effect parameter: ");
                Log(effect->params[i].value.name);
                Log("\n");
            }
        }
        *effectHandle = *effectData = reinterpret_cast<unsigned>(effect);
        Log("[PSGL] FNA effect loaded with compiled RSX shaders\n");
        return 0;
    }

    if (!strcmp(name, "FNA3D_CloneEffect")) {
        const MOJOSHADER_effect* previous = reinterpret_cast<const MOJOSHADER_effect*>(args[1]);
        MOJOSHADER_effect* effect = MOJOSHADER_cloneEffect(previous);
        if (!effect || effect->error_count) {
            if (effect) MOJOSHADER_deleteEffect(effect);
            return -1;
        }
        *reinterpret_cast<unsigned*>(args[2]) = *reinterpret_cast<unsigned*>(args[3]) =
            reinterpret_cast<unsigned>(effect);
        return 0;
    }

    if (!strcmp(name, "FNA3D_SetEffectTechnique")) {
        MOJOSHADER_effect* effect = reinterpret_cast<MOJOSHADER_effect*>(args[1]);
        const MOJOSHADER_effectTechnique* technique =
            reinterpret_cast<const MOJOSHADER_effectTechnique*>(args[2]);
        if (!effect || !technique) return -1;
        MOJOSHADER_effectSetTechnique(effect, technique);
        return MOJOSHADER_effectGetCurrentTechnique(effect) == technique ? 0 : -1;
    }

    if (!strcmp(name, "FNA3D_AddDisposeEffect")) {
        MOJOSHADER_deleteEffect(reinterpret_cast<const MOJOSHADER_effect*>(args[1]));
        return 0;
    }

    return -1;
}
