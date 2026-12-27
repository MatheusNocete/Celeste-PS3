param([string]$SdkRoot = $env:SCE_PS3_ROOT)

$ErrorActionPreference = 'Stop'
if (-not $SdkRoot) { $SdkRoot = 'C:\usr\local\cell' }
$SdkRoot = (Resolve-Path -LiteralPath $SdkRoot).Path
$sdkVersion = (Get-Content -LiteralPath (Join-Path $SdkRoot 'version-SDK') -Raw).Trim()
if ($sdkVersion -notmatch '^475\.') { throw "Expected SDK 4.75. Found $sdkVersion." }

$programFilesX86 = [Environment]::GetFolderPath('ProgramFilesX86')
$msbuild = Join-Path $programFilesX86 'MSBuild\12.0\Bin\MSBuild.exe'
$ps3Targets = Join-Path $programFilesX86 'MSBuild\Microsoft.Cpp\v4.0\V120\Platforms\PS3\PlatformToolsets\SNC\Microsoft.Cpp.PS3.SNC.props'
$compiler = Join-Path $SdkRoot 'host-win32\sn\bin\ps3ppusnc.exe'
$linker = Join-Path $SdkRoot 'host-win32\sn\bin\ps3ppuld64.exe'
$makeSelf = Join-Path $SdkRoot 'host-win32\bin\make_fself.exe'
$shaderCompiler = Join-Path $SdkRoot 'host-win32\Cg\bin\sce-cgc.exe'
$objdump = Join-Path $SdkRoot 'host-win32\ppu\bin\ppu-lv2-objdump.exe'
foreach ($file in @($msbuild, $ps3Targets, $compiler, $linker, $makeSelf, $shaderCompiler, $objdump)) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing $file" }
}

[pscustomobject]@{
    SdkRoot = $SdkRoot
    SdkVersion = $sdkVersion
    MSBuild = $msbuild
    Compiler = $compiler
    Linker = $linker
    ShaderCompiler = $shaderCompiler
    Objdump = $objdump
}
