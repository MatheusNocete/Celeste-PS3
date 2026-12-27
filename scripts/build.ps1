param(
    [ValidateSet('Debug', 'Release')][string]$Configuration = 'Debug',
    [switch]$SourceOnly,
    [string]$SdkRoot = $env:SCE_PS3_ROOT
)

$ErrorActionPreference = 'Stop'
$toolchain = & (Join-Path $PSScriptRoot 'configure.ps1') -SdkRoot $SdkRoot
$root = Split-Path -Parent $PSScriptRoot
$output = Join-Path $root "out\$Configuration"
$previousSdk = $env:SCE_PS3_ROOT
try {
    $env:SCE_PS3_ROOT = $toolchain.SdkRoot
    if ($SourceOnly) {
        & $toolchain.MSBuild (Join-Path $root 'CelestePS3.vcxproj') /nologo /t:CompileGameSources "/p:Configuration=$Configuration" /p:Platform=PS3 /v:minimal
        if ($LASTEXITCODE) { throw "C# compilation failed." }
        Get-Item "$output\Game.il.exe","$output\FNA.dll"
        return
    }
    & $toolchain.MSBuild (Join-Path $root 'CelestePS3.sln') /nologo /m /t:Build "/p:Configuration=$Configuration" /p:Platform=PS3 /v:minimal
    if ($LASTEXITCODE) { throw "MSBuild failed with exit code $LASTEXITCODE." }
} finally {
    $env:SCE_PS3_ROOT = $previousSdk
}

foreach ($name in @('CelestePS3.elf', 'CelestePS3.self', 'texture_copy.vpo', 'texture_copy.fpo')) {
    $artifact = Join-Path $output $name
    if (-not (Test-Path -LiteralPath $artifact -PathType Leaf)) { throw "Missing build output $artifact" }
    Get-Item -LiteralPath $artifact
}
