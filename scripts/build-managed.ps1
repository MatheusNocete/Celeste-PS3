param(
    [string]$SourceDirectory,
    [string]$ContentDirectory
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $SourceDirectory) {
    $SourceDirectory = Join-Path $root 'references\Celeste_Decompiled\Celeste'
}
$source = (Resolve-Path -LiteralPath $SourceDirectory).Path
$stageRelative = 'out/managed/map-loader'
$stage = (New-Item -ItemType Directory -Path (Join-Path $root $stageRelative) -Force).FullName
$files = @('BinaryPacker.cs', 'RunLengthEncoding.cs')
foreach ($name in $files) {
    Copy-Item -LiteralPath (Join-Path $source $name) -Destination $stage -Force
}

$patch = Join-Path $root 'patches\binary-packer-enumerator.patch'
& git -C $root apply --ignore-space-change "--directory=$stageRelative" $patch
if ($LASTEXITCODE) { throw 'Could not apply the BinaryPacker source correction.' }

$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
$assembly = Join-Path $stage 'Celeste.MapLoader.dll'
$inputs = $files | ForEach-Object { Join-Path $stage $_ }
& $compiler /nologo /target:library /langversion:5 "/out:$assembly" @inputs
if ($LASTEXITCODE) { throw "Map-loader compilation failed with exit code $LASTEXITCODE." }
Get-Item -LiteralPath $assembly

if ($ContentDirectory) {
    $map = (Resolve-Path -LiteralPath (Join-Path $ContentDirectory 'Maps\0-Intro.bin')).Path
    Add-Type -Path $assembly
    $document = [Celeste.BinaryPacker]::FromBinary($map)
    $levels = @($document.Children | Where-Object Name -EQ 'levels')
    if ($document.Name -ne 'Map' -or $levels.Count -ne 1 -or -not $levels[0].Children) {
        throw "The original BinaryPacker returned an unexpected prologue map structure."
    }
    Write-Output "Original prologue map decoded: $($levels[0].Children.Count) rooms."
}
