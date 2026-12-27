param(
    [switch]$Provision,
    [string]$GameDirectory = 'E:\SteamLibrary\steamapps\common\Celeste'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dir = Join-Path $root 'out\celeste-dna-corelib'
$boot = (Resolve-Path -LiteralPath (Join-Path $dir 'boot')).Path
$ipc = Join-Path $boot 'steam-ipc'
$executable = (Resolve-Path -LiteralPath (Join-Path $root 'out\steamkit-standalone\DepotDownloader\bin\Release\net10.0\DepotDownloader.exe')).Path
$pidFile = Join-Path $dir 'depot-auth.pid'
if (Test-Path -LiteralPath $pidFile) {
    $active = Get-Process -Id ([int](Get-Content -LiteralPath $pidFile)) -ErrorAction SilentlyContinue
    if ($active -and $active.Path -eq $executable) { throw 'The DepotDownloader authorization is already running' }
}
if (Test-Path -LiteralPath $ipc) {
    if (!(Test-Path -LiteralPath (Join-Path $ipc 'stop'))) { throw 'Previous authorization directory has no stop marker' }
    Rename-Item -LiteralPath $ipc -NewName ('steam-ipc-' + [DateTime]::UtcNow.ToString('HHmmssfff'))
}
$mode = if ($Provision) { "--provision" } else { "--offline" }
$installation = (Resolve-Path -LiteralPath $GameDirectory).Path
$helper = Start-Process -FilePath $executable -ArgumentList ('{0} "{1}" "{2}"' -f $mode, $boot, $installation) -WorkingDirectory $dir -WindowStyle Hidden -PassThru -RedirectStandardOutput "$dir\depot-auth.log" -RedirectStandardError "$dir\depot-auth.err"
Set-Content -LiteralPath $pidFile $helper.Id
$helper
