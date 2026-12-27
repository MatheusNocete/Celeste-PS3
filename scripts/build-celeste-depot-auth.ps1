$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$source = Join-Path $root 'references\SteamKit2.WASM'
$staged = (New-Item -ItemType Directory -Force (Join-Path $root 'out\steamkit-standalone')).FullName
if (!(Test-Path -LiteralPath "$source\DepotDownloader\DepotDownloader.csproj")) {
    throw 'Clone MercuryWorkshop/SteamKit2.WASM with its dependencies under references'
}
& robocopy $source $staged /E /XD .git bin obj /NFL /NDL /NJH /NJS /NP
if ($LASTEXITCODE -ge 8) { throw 'Could not stage SteamKit2.WASM' }

$sdk = (dotnet --version).Trim()
foreach ($file in Get-ChildItem $staged -Recurse -Filter global.json) {
    $settings = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
    if ($settings.sdk) {
        $settings.sdk.version = $sdk
        [IO.File]::WriteAllText($file.FullName, ($settings | ConvertTo-Json -Depth 10))
    }
}

$project = "$staged\DepotDownloader\DepotDownloader.csproj"
$projectText = [IO.File]::ReadAllText($project).Replace('<TargetFramework>net9.0</TargetFramework>', '<TargetFramework>net10.0</TargetFramework><OutputType>Exe</OutputType>')
$projectText = $projectText.Replace('</Project>', '<ItemGroup><PackageReference Include="System.Security.Cryptography.ProtectedData" Version="10.0.0" /></ItemGroup></Project>')
[IO.File]::WriteAllText($project, $projectText)
$downloader = "$staged\DepotDownloader\ContentDownloader.cs"
$downloadSource = [IO.File]::ReadAllText($downloader).Replace('static async Task<bool> AccountHasAccess', 'internal static async Task<bool> AccountHasAccess')
[IO.File]::WriteAllText($downloader, $downloadSource)
$session = "$staged\DepotDownloader\Steam3Session.cs"
$sessionSource = [IO.File]::ReadAllText($session)
$sessionSource = $sessionSource.Replace('AccountSettingsStore.Save();', 'if (ContentDownloader.Config.RememberPassword) AccountSettingsStore.Save();')
$sessionSource = $sessionSource.Replace('if (qrCallback != null) qrCallback.Invoke(qrCodeData);', 'if (qrCallback != null) { qrCallback.Invoke(qrCodeData); return; }')
# Auth polling can outlive a disconnected CM. Cancel it before reconnecting.
$sessionSource = $sessionSource.Replace('bool bAborted;', 'bool bAborted; private CancellationTokenSource qrPolling;')
$sessionSource = $sessionSource.Replace('var result = await authSession.PollingWaitForResultAsync();',
    'var result = await authSession.PollingWaitForResultAsync((qrPolling = new CancellationTokenSource()).Token);')
$sessionSource = $sessionSource.Replace('bDidDisconnect = true;', 'qrPolling?.Cancel(); bDidDisconnect = true;')
[IO.File]::WriteAllText($session, $sessionSource)
Copy-Item "$root\src\steam-auth\CelestePs3Auth.cs" "$staged\DepotDownloader" -Force
& dotnet build $project -c Release -v:q
if ($LASTEXITCODE) { throw 'Standalone authentication build failed' }
Get-Item "$staged\DepotDownloader\bin\Release\net10.0\DepotDownloader.exe"
