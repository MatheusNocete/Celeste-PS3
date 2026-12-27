param(
    [Parameter(Mandatory)][ValidateSet('TTY.log', 'RPCS3.log')][string]$Name,
    [string]$LogDirectory
)

$ErrorActionPreference = 'Stop'
if (-not $LogDirectory) {
    $LogDirectory = Join-Path (Split-Path -Parent $PSScriptRoot) 'out\tools\rpcs3'
    if ($env:RPCS3_EXE) {
        $LogDirectory = Split-Path -Parent (Resolve-Path -LiteralPath $env:RPCS3_EXE).Path
    }
}
$candidates = @((Join-Path (Join-Path $LogDirectory 'log') $Name), (Join-Path $LogDirectory $Name))
$Host.UI.RawUI.WindowTitle = "RPCS3 $Name"
Write-Host "RPCS3 $Name"
Write-Host $candidates[0]
$offset = 0
$previousPath = $null
$created = $null
$share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
while ($true) {
    $log = $candidates | ForEach-Object { Get-Item -LiteralPath $_ -ErrorAction SilentlyContinue } | Select-Object -First 1
    if ($log) {
        try {
            $stream = [IO.File]::Open($log.FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, $share)
            try {
                if ($null -eq $previousPath) {
                    $offset = [Math]::Max(0, $stream.Length - 8192)
                } elseif ($log.FullName -ne $previousPath -or $log.CreationTimeUtc -ne $created -or $stream.Length -lt $offset) {
                    $offset = 0
                }
                $previousPath = $log.FullName
                $created = $log.CreationTimeUtc
                $null = $stream.Seek($offset, [IO.SeekOrigin]::Begin)
                $reader = New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8)
                try {
                    while (-not $reader.EndOfStream) { $line = $reader.ReadLine(); Write-Output $line }
                    $offset = $stream.Position
                } finally {
                    $reader.Dispose()
                }
            } finally {
                $stream.Dispose()
            }
        } catch [IO.IOException] {
            # RPCS3 may rotate its logs between discovery and opening the file.
        }
    }
    Start-Sleep -Milliseconds 350
}
