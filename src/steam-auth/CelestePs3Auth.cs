using System;
using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
using System.Threading.Tasks;

namespace DepotDownloader;

internal static class CelestePs3Auth
{
    private const uint AppId = 504230;
    private const uint WindowsDepotId = 504233;
    private static readonly byte[] Purpose = "Celeste PS3 depot authorization v1"u8.ToArray();

    private sealed record Ownership(uint App, uint Depot, string Installation, string ExecutableHash,
        string SteamworksHash, DateTimeOffset ExpiresUtc);

    private static string HashFile(string path)
    {
        using var stream = File.OpenRead(path);
        return Convert.ToHexString(SHA256.HashData(stream));
    }

    private static async Task<bool> VerifyDepot(string boot)
    {
        var qrPath = Path.Combine(boot, "steam-authorization.png");
        AccountSettingsStore.LoadFromFile(Path.Combine(boot, "unused-account-config"));
        Steam3Session.qrCallback = data =>
        {
            using var qr = new QRCoder.PngByteQRCode(data);
            File.WriteAllBytes(qrPath, qr.GetGraphic(8));
            Console.WriteLine("Steam authorization QR available in the diagnostic directory.");
        };
        ContentDownloader.Config.UseQrCode = true;
        ContentDownloader.Config.RememberPassword = false;

        try
        {
            if (!ContentDownloader.InitializeSteam3(null, null))
                return false;

            var session = ContentDownloader.steam3;
            for (int attempt = 0; attempt < 100 && session.Licenses == null; attempt++)
                await Task.Delay(100);

            return session.IsLoggedOn && session.steamClient.IsConnected && session.Licenses != null &&
                await ContentDownloader.AccountHasAccess(AppId, AppId) &&
                await ContentDownloader.AccountHasAccess(AppId, WindowsDepotId);
        }
        finally
        {
            ContentDownloader.ShutdownSteam3();
            if (File.Exists(qrPath))
                File.Delete(qrPath);
        }
    }

    private static async Task<int> Main(string[] args)
    {
        if (args.Length != 3 || (args[0] != "--provision" && args[0] != "--offline"))
        {
            Console.Error.WriteLine("Expected: --provision|--offline <diagnostic boot directory> <Steam installation>");
            return 2;
        }

        string boot = Path.GetFullPath(args[1]);
        string install = Path.TrimEndingDirectorySeparator(Path.GetFullPath(args[2]));
        string ipc = Path.Combine(boot, "steam-ipc");
        if (!Directory.Exists(boot) || Directory.Exists(ipc))
        {
            Console.Error.WriteLine("The diagnostic directory is missing or contains an earlier session.");
            return 2;
        }

        var content = new DirectoryInfo(Path.Combine(boot, "Content")).ResolveLinkTarget(true);
        if (content == null || !string.Equals(content.FullName, Path.Combine(install, "Content"), StringComparison.OrdinalIgnoreCase))
        {
            Console.Error.WriteLine("The diagnostic Content mount does not point to the selected Steam installation.");
            return 2;
        }

        string executableHash = HashFile(Path.Combine(install, "Celeste.exe"));
        string steamworksHash = HashFile(Path.Combine(install, "Steamworks.NET.dll"));
        string receipt = Path.Combine(Path.GetDirectoryName(boot)!, "depot-ownership.dat");
        if (args[0] == "--provision")
        {
            if (!await VerifyDepot(boot))
            {
                Console.Error.WriteLine("No access to the required Celeste app and depot.");
                return 3;
            }

            var verified = new Ownership(AppId, WindowsDepotId, install, executableHash, steamworksHash,
                DateTimeOffset.UtcNow.AddDays(30));
            var sealedReceipt = ProtectedData.Protect(JsonSerializer.SerializeToUtf8Bytes(verified),
                Purpose, DataProtectionScope.CurrentUser);
            File.WriteAllBytes(receipt + ".tmp", sealedReceipt);
            File.Move(receipt + ".tmp", receipt, true);
        }

        Ownership? grant;
        try
        {
            grant = JsonSerializer.Deserialize<Ownership>(
                ProtectedData.Unprotect(File.ReadAllBytes(receipt), Purpose, DataProtectionScope.CurrentUser));
        }
        catch (Exception error) when (error is IOException or CryptographicException or JsonException)
        {
            Console.Error.WriteLine("No usable local depot authorization. Provision this installation first.");
            return 3;
        }

        if (grant == null || grant.App != AppId || grant.Depot != WindowsDepotId ||
            !string.Equals(grant.Installation, install, StringComparison.OrdinalIgnoreCase) ||
            grant.ExecutableHash != executableHash || grant.SteamworksHash != steamworksHash ||
            grant.ExpiresUtc <= DateTimeOffset.UtcNow)
        {
            Console.Error.WriteLine("The local depot authorization is expired or belongs to another installation.");
            return 3;
        }

        Directory.CreateDirectory(ipc);
        Console.WriteLine("Verified local depot authorization. Start the RPCS3 diagnostic.");
        string stop = Path.Combine(ipc, "stop");
        for (uint next = 1; !File.Exists(stop); next++)
        {
            string request = Path.Combine(ipc, next + ".request");
            while (!File.Exists(request))
            {
                if (File.Exists(stop)) return 0;
                await Task.Delay(25);
            }

            string operation = File.ReadAllText(request).Trim();
            string response = grant.ExpiresUtc <= DateTimeOffset.UtcNow ? "ERROR" : operation switch
            {
                "RestartAppIfNecessary 504230" => "0",
                "Init 0" or "SteamClient_ 0" => "1",
                "ISteamApps_GetCurrentGameLanguage 0" => "english",
                "RunCallbacks 0" => "0",
                "ISteamUserStats_RequestCurrentStats 0" => "0",
                "ISteamUserStats_RequestGlobalStats 0" => "0",
                _ => "ERROR"
            };
            string temporary = Path.Combine(ipc, next + ".upload");
            File.WriteAllText(temporary, response + "\n");
            File.Move(temporary, Path.Combine(ipc, next + ".reply"));
        }
        return 0;
    }
}
