param([string]$Unity = 'C:\Program Files\Uinty', [switch]$DiagnosticPng)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$source = Join-Path $root 'references\FNA-25'
$profile = Join-Path $Unity 'Editor\Data\PlaybackEngines\PS3Player\Tools\MonoPS3'
$outputName = if ($DiagnosticPng) { 'fna-diagnostic-profile' } else { 'fna-mono-profile' }
$output = (New-Item -ItemType Directory -Force (Join-Path $root "out\$outputName")).FullName
$project = [xml](Get-Content "$source\FNA.csproj" -Raw)
$flags = @('/nologo','/unsafe','/nostdlib','/target:library','/langversion:7.3','/define:FNA_PS3',"/out:`"$output\FNA.dll`"")
$refs = foreach ($name in 'mscorlib','System','System.Core','System.Xml','System.Xml.Linq','System.Runtime.Serialization') {
    "/reference:`"$profile\$name.dll`""
}
$files = foreach ($item in $project.Project.ItemGroup.Compile) {
    if (!$item.Include) { continue }
    $original = Join-Path $source $item.Include
    $code = [IO.File]::ReadAllText($original)
    $adapted = $code
    if ($DiagnosticPng -and $item.Include -eq 'src\Graphics\FNA3D.cs') {
        $streamEntry = '(?s)(public static IntPtr ReadImageStream\(.*?\)\s*\{)'
        if ($adapted -notmatch $streamEntry) { throw 'Unexpected FNA image stream entry point' }
        $adapted = $adapted -creplace $streamEntry, @'
$1
            if (stream.CanSeek && forceW == -1 && forceH == -1 && !zoom)
                return Ps3ImageLoader.Decode(stream, out width, out height, out len);
'@
    }
    if ($item.Include -like '*\Texture2DReader.cs') {
        # Use the existing stream-read path on PS3. It also handles private buffers.
        $fastPath = '(?s)if \(\s*reader.BaseStream is MemoryStream.*?levelData = reader.ReadBytes\(levelDataSizeInBytes\);\s*\}'
        if ($adapted -notmatch $fastPath) { throw 'Unexpected XNB texture stream path' }
        $adapted = $adapted -replace $fastPath, 'levelData = reader.ReadBytes(levelDataSizeInBytes);'
    }
    if ($item.Include -like '*\ContentTypeReaderManager.cs') {
        # Use FNA's static-reader approach for the XNB readers available on PPU.
        $begin = $adapted.IndexOf('// Need to resolve namespace differences')
        $end = $adapted.IndexOf('if (newReaders[i].TargetType != null)', $begin)
        if ($begin -lt 0 -or $end -lt 0) { throw 'Unexpected XNB reader lookup' }
        $factory = @'
newReaders[i] = Ps3ContentReaders.Create(originalReaderTypeString);
                        needsInitialize[i] = true;
                    }

                    if (newReaders[i].TargetType != null)
'@
        $adapted = $adapted.Substring(0, $begin) + $factory + $adapted.Substring($end + 'if (newReaders[i].TargetType != null)'.Length)
        $fallback = '(?s)/\* If you got here,.*?return null;'
        $adapted = $adapted -replace $fallback, 'return null;'
        $adapted = $adapted.Replace('assemblyName = typeof(ContentTypeReaderManager).Assembly.FullName;', 'assemblyName = "FNA";')
    }
    $adapted = $adapted -replace '(?m)handle\.AddrOfPinnedObject\(\) \+ (\(?startIndex \* (?:elementSize(?:InBytes)?|MarshalHelper\.SizeOf<T>\(\))\)?)','new IntPtr(handle.AddrOfPinnedObject().ToInt64() + $1)'
    $adapted = $adapted.Replace('formatPtr + MarshalHelper.SizeOf<FAudio.FAudioWaveFormatEx>()','new IntPtr(formatPtr.ToInt64() + MarshalHelper.SizeOf<FAudio.FAudioWaveFormatEx>())')
    if ($item.Include -like '*\Effect.cs') {
        $adapted = $adapted.Replace('Marshal.PtrToStringAnsi(objectPtr[*index].mapping.name)', 'MarshalHelper.PtrToInternedStringAnsi(objectPtr[*index].mapping.name)')
        $adapted = $adapted.Replace('textureName.Equals(parameters[j].Name)', 'String.Equals(textureName, parameters[j].Name)')
        $adapted = $adapted.Replace('parameter.values + curOffset.ToInt32()', 'new IntPtr(parameter.values.ToInt64() + curOffset.ToInt32())').Replace('curOffset += (int) memSize * 4;', 'curOffset = new IntPtr(curOffset.ToInt64() + (long) memSize * 4);')
    }
    if ($item.Include -like '*\EffectParameter.cs') {
        $adapted = $adapted.Replace('values + j', 'new IntPtr(values.ToInt64() + j)')
    }
    if ($item.Include -like '*\GraphicsDevice.cs') {
        $adapted = $adapted.Replace('vertexData + offset,','new IntPtr(vertexData.ToInt64() + offset),').Replace('indexData + (indexOffset * indexElementSizeInBytes),','new IntPtr(indexData.ToInt64() + (indexOffset * indexElementSizeInBytes)),')
    }
    if ($item.Include -eq 'src\Utilities\MarshalHelper.cs') {
        # Effect names are used for display and value comparison.
        $adapted = $adapted.Replace('result = string.Intern(result);', 'return result;')
    }
    if ($item.Include -eq 'src\Graphics\Effect\Resources.cs') {
        $pattern = '(?s)(private static byte\[\] GetResource\(string name\)\s*\{).*?(\r?\n\t\t\}\s*\r?\n\s*#endregion)'
        if ($adapted -notmatch $pattern) { throw 'Unexpected stock effect resource loader' }
        $adapted = $adapted -creplace $pattern, '$1 return Ps3EffectResources.Get(name); $2'
    }
    if ($item.Include -like '*\SDL?_FNAPlatform.cs') {
        $adapted = $adapted -replace 'Path\.Combine\((\s*)(Environment\.GetFolderPath\(Environment\.SpecialFolder\.MyDocuments\)|osConfigDir),(\s*)("(?:SavedGames|Library/Application Support)"),', 'Path.Combine(Path.Combine($1$2,$3$4),'
    }
    if ($item.Include -like '*\StorageContainer.cs') {
        $adapted = $adapted -replace 'Path.Combine\((\s*)rootPath,([^\r\n]*\r?\n\s*)name,', 'Path.Combine(Path.Combine($1rootPath,$2name),'
    }
    if ($item.Include -match '^lib\\(?:FAudio|Theorafile|SDL2-CS|SDL3-CS)\\') {
        # The PS3 AOT compiler aborts on the generated pinned-string IL.
        $adapted = $adapted -replace '(?s)fixed \(char\* strPtr = str\)\s*\{\s*Encoding\.UTF8\.GetBytes\(\s*strPtr,\s*str\.Length \+ 1,\s*buffer,\s*(bufferSize|size)\s*\);\s*\}', @'
byte[] bytes = Encoding.UTF8.GetBytes(str);
        if (bytes.Length >= $1)
            throw new ArgumentException("UTF-8 buffer is too small.", "$1");
        Marshal.Copy(bytes, 0, (IntPtr) buffer, bytes.Length);
        buffer[bytes.Length] = 0;
'@
    }
    if ($item.Include -eq 'src\FNAPlatform\FNAPlatform.cs') {
        $pattern = '(?s)(static FNAPlatform\(\)\s*\{)(.*?)(\r?\n\t\t\}\s*\r?\n\s*#endregion)'
        if ($adapted -notmatch $pattern) { throw 'Unexpected FNA platform constructor' }
        $platform = @'
$1
#if FNA_PS3
            TitleLocation = "/app_home/";
            Malloc = Ps3FnaPlatform.Allocate;
            Free = Ps3FnaPlatform.Free;
            CreateWindow = Ps3FnaPlatform.CreateWindow;
            DisposeWindow = Ps3FnaPlatform.DisposeWindow;
            ApplyWindowChanges = Ps3FnaPlatform.ApplyWindowChanges;
            ScaleForWindow = Ps3FnaPlatform.ScaleForWindow;
            GetWindowBounds = Ps3FnaPlatform.GetWindowBounds;
            GetWindowResizable = Ps3FnaPlatform.IsWindowResizable;
            SetWindowResizable = Ps3FnaPlatform.SetWindowResizable;
            GetWindowBorderless = Ps3FnaPlatform.IsWindowBorderless;
            SetWindowBorderless = Ps3FnaPlatform.SetWindowBorderless;
            SetWindowTitle = Ps3FnaPlatform.SetWindowTitle;
            OnIsMouseVisibleChanged = Ps3FnaPlatform.SetMouseVisible;
            GetGraphicsAdapters = Ps3FnaPlatform.GetGraphicsAdapters;
            GetCurrentDisplayMode = Ps3FnaPlatform.GetCurrentDisplayMode;
            RegisterGame = Ps3FnaPlatform.RegisterGame;
            UnregisterGame = Ps3FnaPlatform.UnregisterGame;
            GetStorageRoot = Ps3FnaPlatform.GetStorageRoot;
            NeedsPlatformMainLoop = Ps3FnaPlatform.NeedsPlatformMainLoop;
            SupportsOrientationChanges = Ps3FnaPlatform.SupportsOrientationChanges;
            PollEvents = Ps3FnaPlatform.PollEvents;
            GetTouchCapabilities = Ps3FnaPlatform.GetTouchCapabilities;
            GetMouseState = Ps3FnaPlatform.GetMouseState;
            GetGamePadState = Ps3FnaPlatform.GetGamePadState;
            GetGamePadCapabilities = Ps3FnaPlatform.GetGamePadCapabilities;
#else
$2
#endif
$3
'@
        $adapted = $adapted -creplace $pattern, $platform
    }
    if ($item.Include -eq 'src\GameWindow.cs') {
        # Use monitor-protected accessors on this runtime, which lacks generic CAS.
        $eventDeclaration = 'public event EventHandler<EventArgs> ClientSizeChanged;'
        $case = @"
private readonly object clientSizeChangedLock = new object();
        private EventHandler<EventArgs> clientSizeChanged;
        public event EventHandler<EventArgs> ClientSizeChanged {
            add { lock (clientSizeChangedLock) { clientSizeChanged += value; } }
            remove { lock (clientSizeChangedLock) { clientSizeChanged -= value; } }
        }
"@
        $adapted = $adapted.Replace($eventDeclaration, $case)
        $adapted = $adapted.Replace('if (ClientSizeChanged != null)', 'EventHandler<EventArgs> callback; lock (clientSizeChangedLock) { callback = clientSizeChanged; } if (callback != null)')
        $adapted = $adapted.Replace('ClientSizeChanged(this, EventArgs.Empty);', 'callback(this, EventArgs.Empty);')
    }
    if ($item.Include -in 'src\GraphicsDeviceManager.cs','src\Graphics\GraphicsDevice.cs') {
        $eventNames = if ($item.Include -like '*GraphicsDeviceManager.cs') {
            'DeviceReset','DeviceCreated','DeviceDisposing'
        } else {
            'Disposing','DeviceResetting','DeviceReset'
        }
        foreach ($eventName in $eventNames) {
            $eventDeclaration = "public event EventHandler<EventArgs> $eventName;"
            $fieldName = "ps3$eventName"
            $lockName = "ps3$($eventName)Lock"
            $accessors = @"
private readonly object $lockName = new object();
        private EventHandler<EventArgs> $fieldName;
        public event EventHandler<EventArgs> $eventName {
            add { lock ($lockName) { $fieldName += value; } }
            remove { lock ($lockName) { $fieldName -= value; } }
        }
"@
            $adapted = $adapted.Replace($eventDeclaration, $accessors)
            $callback = "invoke$eventName"
            $adapted = $adapted.Replace("if ($eventName != null)", "EventHandler<EventArgs> $callback; lock ($lockName) { $callback = $fieldName; } if ($callback != null)")
            $adapted = $adapted -creplace ("(?<!\w)" + $eventName + "(?=\((?:this|sender), (?:args|EventArgs\.Empty)\);)"), $callback
        }
    }
    $path = $original
    if ($adapted -cne $code) {
        $path = Join-Path "$output\source" $item.Include
        $null = New-Item -ItemType Directory -Force (Split-Path $path)
        if (!(Test-Path -LiteralPath $path) -or [IO.File]::ReadAllText($path) -cne $adapted) {
            [IO.File]::WriteAllText($path, $adapted)
        }
    }
    "`"$path`""
}
$files += '"' + (Join-Path $root 'src\ps3\fna\Ps3FnaPlatform.cs') + '"'
$files += '"' + (Join-Path $root 'src\ps3\fna\Ps3ContentReaders.cs') + '"'
if ($DiagnosticPng) {
    $files += '"' + (Join-Path $root 'src\ps3\fna\Ps3ImageLoader.cs') + '"'
}
# The diagnostic corlib lacks manifest resource streams. Preserve the stock FXB bytes
# as compiler-initialized arrays in the same managed assembly.
$cases = foreach ($resource in $project.Project.ItemGroup.EmbeddedResource) {
    if (!$resource.Include) { continue }
    $asset = Join-Path $source $resource.Include
    $name = [IO.Path]::GetFileNameWithoutExtension($asset)
    $bytes = [IO.File]::ReadAllBytes($asset)
    '                case "' + $name + '": return new byte[] { ' + ($bytes -join ',') + ' };'
}
$effectResourceSource = @"
using System;

namespace Microsoft.Xna.Framework.Graphics
{
    internal static class Ps3EffectResources
    {
        public static byte[] Get(string name)
        {
            switch (name)
            {
$($cases -join [Environment]::NewLine)
                default: throw new ArgumentException("Unknown FNA stock effect.", "name");
            }
        }
    }
}
"@
$effects = Join-Path $output 'Ps3EffectResources.cs'
if (!(Test-Path -LiteralPath $effects) -or [IO.File]::ReadAllText($effects) -cne $effectResourceSource) {
    [IO.File]::WriteAllText($effects, $effectResourceSource)
}
$files += '"' + $effects + '"'
$rsp = Join-Path $output 'fna.rsp'
[IO.File]::WriteAllLines($rsp,[string[]]($flags + $refs + $files))
& "$root\out\tools\roslyn\tasks\net472\csc.exe" /noconfig "@$rsp"
if ($LASTEXITCODE) { throw "FNA profile build failed ($LASTEXITCODE)" }
Get-Item "$output\FNA.dll"
