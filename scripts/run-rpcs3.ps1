param(
    [string]$Executable,
    [string]$Rpcs3 = $env:RPCS3_EXE,
    [string]$EmulatorConfig
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $Executable) { $Executable = Join-Path $root 'out\Debug\CelestePS3.self' }
if (-not $Rpcs3) {
    $local = Join-Path $root 'out\tools\rpcs3\rpcs3.exe'
    if (Test-Path -LiteralPath $local -PathType Leaf) {
        $Rpcs3 = $local
    } else {
        $Rpcs3 = (Get-Command rpcs3.exe -CommandType Application -ErrorAction SilentlyContinue).Source
    }
}
if (-not $Rpcs3) { throw 'RPCS3 was not found. Set RPCS3_EXE or pass -Rpcs3.' }
$Rpcs3 = (Resolve-Path -LiteralPath $Rpcs3).Path
$Executable = (Resolve-Path -LiteralPath $Executable).Path
if (-not $EmulatorConfig) { $EmulatorConfig = Join-Path $PSScriptRoot 'rpcs3.yml' }
$arguments = @()
if ($EmulatorConfig) {
    $arguments += @('--config', ('"{0}"' -f (Resolve-Path -LiteralPath $EmulatorConfig).Path))
}
$arguments += ('"{0}"' -f $Executable)
$parameters = @{
    FilePath = $Rpcs3
    ArgumentList = $arguments
    WorkingDirectory = Split-Path -Parent $Rpcs3
    PassThru = $true
}
Start-Process @parameters
