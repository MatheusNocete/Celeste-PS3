param([string]$LogDirectory, [string]$Destination)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $LogDirectory) {
    $LogDirectory = Join-Path $root 'out\tools\rpcs3'
    if ($env:RPCS3_EXE) {
        $LogDirectory = Split-Path -Parent (Resolve-Path -LiteralPath $env:RPCS3_EXE).Path
    }
}
if (-not $Destination) {
    $Destination = Join-Path $root ('out\logs\' + [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss-fff'))
}
$logs = foreach ($name in @('RPCS3.log', 'RPCS3.log.gz', 'TTY.log')) {
    foreach ($location in @((Join-Path $LogDirectory 'log'), $LogDirectory)) {
        $path = Join-Path $location $name
        if (Test-Path -LiteralPath $path -PathType Leaf -ErrorAction SilentlyContinue) {
            $path
            break
        }
    }
}
if (-not $logs) { throw "No RPCS3 or TTY logs found in $LogDirectory." }
$directory = New-Item -Path $Destination -ItemType Directory -Force
foreach ($log in $logs) { Copy-Item -LiteralPath $log -Destination $directory.FullName }
Get-ChildItem -LiteralPath $directory.FullName -File
