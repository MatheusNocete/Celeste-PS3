param(
    [string]$Unity = 'C:\Program Files\Uinty',
    [string]$DnaSources,
    [string]$DnaRuntime
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$sdk = & (Join-Path $PSScriptRoot 'configure.ps1')
if (!$DnaSources) { $DnaSources = Join-Path $root 'out\Debug\dna' }
if (!$DnaRuntime) { $DnaRuntime = Join-Path $root 'out\retired-dna' }
$DnaSources = (Resolve-Path -LiteralPath $DnaSources).Path
$DnaRuntime = (Resolve-Path -LiteralPath $DnaRuntime).Path
$sample = Join-Path $root 'samples\fna-hello'
$math = Join-Path $root 'references\FNA-25\src\MathHelper.cs'
$mono = Join-Path $Unity 'Editor\Data\PlaybackEngines\PS3Player\Tools\MonoPS3'
$output = (New-Item -ItemType Directory -Force (Join-Path $root 'out\fna-hello\sample')).FullName

function Update-BuildCopy([string]$Name, [string]$Original, [string]$Replacement) {
    $source = [IO.File]::ReadAllText((Join-Path $DnaSources $Name))
    if (!$source.Contains($Original)) { throw "Incompatible PS3 DotNetAnywhere source in $Name" }
    $updated = $source.Replace($Original, $Replacement)
    $target = Join-Path $output $Name
    if (!(Test-Path -LiteralPath $target) -or [IO.File]::ReadAllText($target) -cne $updated) {
        [IO.File]::WriteAllText($target, $updated)
    }
}

Update-BuildCopy 'PInvoke.c' 'pLib = GetLib(libName);' @'
extern int Show(const char*, int, int, int);
    if (!strcmp(libName, "FnaHello") && !strcmp(pImplMap->importName, "Show")) {
        return (fnPInvoke)Show;
    }
    pLib = GetLib(libName);
'@

# Decode CLI UTF-16LE into native 16-bit character units.
Update-BuildCopy 'System.String.c' 'memcpy(pSystemString->chars, string, stringLen);' @'
for (unsigned i = 0; i < (stringLen >> 1); ++i) {
        pSystemString->chars[i] = le16((const char*)string + 2 * i);
    }
'@

$hello = Join-Path $output 'Hello.exe'
$managedInputs = @((Join-Path $sample 'Hello.cs'), $math, (Join-Path $mono 'gmcs.exe'))
$latestInput = ($managedInputs | Get-Item | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1).LastWriteTimeUtc
$previousMonoPath = $env:MONO_PATH
$previousSdkRoot = $env:SCE_PS3_ROOT
try {
    $env:MONO_PATH = $mono
    $env:SCE_PS3_ROOT = $sdk.SdkRoot
    if (!(Test-Path -LiteralPath $hello) -or (Get-Item -LiteralPath $hello).LastWriteTimeUtc -lt $latestInput) {
        & "$mono\mono.exe" "$mono\gmcs.exe" "-out:$hello" $managedInputs[0] $math
        if ($LASTEXITCODE) { throw "C# compilation failed with exit code $LASTEXITCODE" }
    }
    Copy-Item -LiteralPath (Join-Path $DnaRuntime 'corlib.dll') -Destination $output -Force
    $buildArgs = @(
        (Join-Path $sample 'FnaHello.vcxproj')
        '/nologo', '/p:Platform=PS3', '/p:Configuration=Debug', '/v:minimal'
        "/p:OutDir=$output/", "/p:DnaSources=$DnaSources", "/p:DnaLibrary=$DnaRuntime\libdna.a"
    )
    & $sdk.MSBuild @buildArgs
    if ($LASTEXITCODE) { throw "FnaHello native build failed with exit code $LASTEXITCODE" }
} finally {
    $env:MONO_PATH = $previousMonoPath
    $env:SCE_PS3_ROOT = $previousSdkRoot
}
Get-Item -LiteralPath (Join-Path $output 'FnaHello.self')
