param([string]$RunName = 'validation-steam', [int]$Seconds = 14, [string]$Rpcs3 = $env:RPCS3_EXE, [string]$GameDirectory = 'E:\SteamLibrary\steamapps\common\Celeste', [string]$EmulatorConfig)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dir = Join-Path $root 'out\celeste-dna-corelib'
$boot = Join-Path $dir 'boot'
$destination = Join-Path $dir $RunName
if (Test-Path -LiteralPath $destination) { throw "Log directory already exists: $destination" }
# Provisioning is intentionally separate from runtime. The SELF uses the local
# Steamworks facade and does not need a Steam client, network, or steam-ipc.
$receipt = Join-Path $dir 'depot-ownership.dat'
if (!(Test-Path -LiteralPath $receipt)) {
    throw "No local depot authorization. Run start-celeste-depot-auth.ps1 -Provision once."
}
$null = New-Item -ItemType Directory $destination
try {
    $emulator = & "$PSScriptRoot\run-rpcs3.ps1" -Executable "$boot\Diagnostic.self" -Rpcs3 $Rpcs3 -EmulatorConfig $EmulatorConfig
    if (!$emulator.WaitForExit($Seconds * 1000)) {
        $null = $emulator.CloseMainWindow()
        if (!$emulator.WaitForExit(2000)) { Stop-Process -Id $emulator.Id }
    }
} finally { }
$logs = if ($Rpcs3) { Split-Path -Parent (Resolve-Path -LiteralPath $Rpcs3).Path }
& "$PSScriptRoot\collect-logs.ps1" -Destination $destination -LogDirectory $logs
