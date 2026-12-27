param([Parameter(Mandatory)][string]$OutputDirectory, [switch]$DiagnosticNativeAtlas, [string]$GameDirectory = $env:CELESTE_GAME_DIR)
$OutputDirectory=[IO.Path]::GetFullPath($OutputDirectory)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$game=Join-Path $root 'references\Celeste_Decompiled\Celeste'
$dir=if ($GameDirectory) { $GameDirectory } else { 'E:\SteamLibrary\steamapps\common\Celeste' }
$dest=Join-Path $OutputDirectory 'source'
$null=New-Item -ItemType Directory -Force -Path $dest
function Write-Source($name,$value) {
    $path=Join-Path $dest $name
    if (!(Test-Path $path) -or [IO.File]::ReadAllText($path) -cne $value) { [IO.File]::WriteAllText($path,$value) }
}
$fna=Join-Path $root 'references\FNA-25'
$msbuild="${env:ProgramFiles(x86)}\MSBuild\12.0\Bin\MSBuild.exe"
& $msbuild "$fna\FNA.csproj" /p:Configuration=Release /p:TargetFrameworkVersion=v4.0 /nologo /v:q
if ($LASTEXITCODE) { throw 'FNA build failed' }
Copy-Item "$fna\bin\Release\FNA.dll" $OutputDirectory -Force
Copy-Item "$dir\Steamworks.NET.dll" $OutputDirectory -Force
# Inject only into the build copy. The method ID is resolved in trace.tsv.
$traceMethods=@{
    'Celeste.cs'=@('Main(string[] args)','Initialize()','LoadContent()','Update(GameTime gameTime)')
    'Monocle\Engine.cs'=@('RunWithLogging()','Initialize()','LoadContent()','Update(GameTime gameTime)','Draw(GameTime gameTime)')
    'GameLoader.cs'=@('Update()')
}
$traceIds=New-Object 'System.Collections.Generic.List[string]'
function Add-Trace([string]$file,[string]$source) {
    foreach ($sig in $traceMethods[$file]) {
        $pattern='(?ms)(^\t\t[^\r\n]* void '+[regex]::Escape($sig)+'\s*\{)(.*?)(^\t\t\})'
        $matchesFound=[regex]::Matches($source,$pattern)
        if ($matchesFound.Count -ne 1) { throw "Signature mismatch: $file $sig" }
        $m=$matchesFound[0]
        $id=$traceIds.Count+1
        $traceIds.Add("$id`t$file`t$sig")
        $state=if ($sig.StartsWith('Main(')) { 'Celeste._mainThreadId' } else { 'unchecked((long)Monocle.Engine.FrameCounter)' }
        $enter="global::Platform.PpuTrace.Emit($id, 0, $state);"
        $leave="global::Platform.PpuTrace.Emit($id, 1, $state);"
        $body=$m.Groups[2].Value.Replace('return;',"{ $leave return; }")
        foreach ($op in 'Celeste._mainThreadId = Thread.CurrentThread.ManagedThreadId;', 'Engine.FrameCounter += 1UL;') {
            $body=$body.Replace($op,"$op global::Platform.PpuTrace.Emit($id, 2, $state);")
        }
        $body=$body.Replace('this.scene = this.nextScene;', "this.scene = this.nextScene; global::Platform.PpuTrace.Emit($id, 3, this.scene == null ? 0L : 1L);")
        $instrumented=$m.Groups[1].Value+"`n`t`t`t$enter"+$body+"`t`t`t$leave`n"+$m.Groups[3].Value
        $source=$source.Remove($m.Index,$m.Length).Insert($m.Index,$instrumented)
    }
    return $source
}
$files=foreach ($item in ([xml](Get-Content "$game\Celeste.csproj" -Raw)).Project.ItemGroup.Compile) {
    if (!$item.Include) { continue }
    $path=Join-Path $game $item.Include
    $s=[IO.File]::ReadAllText($path)
    $original=$s
    if ($traceMethods.ContainsKey($item.Include)) { $s=Add-Trace $item.Include $s }
    # Repair decompiler syntax in build copies only. Leave all project members included.
    $s=$s.Replace('IntPtr raw = 0;', 'IntPtr raw = IntPtr.Zero;').Replace('-(Facings)','-(int)')
    if ($DiagnosticNativeAtlas) {
        $s = $s.Replace('type.GetCustomAttributes(typeof(Pooled), false)', 'global::Platform.GameAttributes.Pooled(type)')
        $s = $s.Replace('type.GetCustomAttributes(typeof(Tracked), false)', 'global::Platform.GameAttributes.Tracked(type)')
        $s = $s.Replace('method.GetCustomAttributes(typeof(Command), false)', 'global::Platform.GameAttributes.Command(method)')
    }
    $s=$s -creplace '= -([\w.]*[Ff]acings?);','= (Facings)(-(int)$1);'
    $s=$s -creplace 'this.Facing \* \(Facings\)', '(int)this.Facing * ' -creplace '\(Facings\)(\(-12\)|8) \* player.Facing', '$1 * (int)player.Facing'
    $s=$s -replace '(SteamUserStats\.Get\w+\(.*?, )ref ', '$1out '
    $s=$s.Replace('INITFLAGS studioFlags, INITFLAGS flags','INITFLAGS studioFlags, FMOD.INITFLAGS flags')
    $s=$s.Replace('this.adjacent[num++] = (flag2','this.adjacent[num++] = (byte)(flag2').Replace('xml.AttrEnum(attributeName)','xml.AttrEnum<T>(attributeName)')
    $s=$s.Replace('this.Version = new Version(', 'this.Version = new System.Version(').Replace('Celeste.Credits.', 'global::Celeste.Credits.')
    $s=$s.Replace('this.Session.Area.Mode * (AreaMode)999','(int)this.Session.Area.Mode * 999')
    $s=$s.Replace('ref Vector2 position = (base.Scene as Level).Camera.Position;', 'Vector2 position = (base.Scene as Level).Camera.Position;')
    $s=$s.Replace('Scene level = level;', '').Replace('TextMenu options = options;', '').Replace('int particleAt = particleAt;', '')
    $s=$s -replace '(?m)^(\s*)(value != Vector2.Zero;|edge.Parent.Position \+ edge.B;)', '$1_ = $2'
    $s=$s -replace 'using \((IEnumerator enumerator = .*\.GetEnumerator\(\))\)\s*\{', '{ $1;'
    switch ([IO.Path]::GetFileName($path)) {
        'VirtualTexture.cs' {
            if ($DiagnosticNativeAtlas) {
                $dataBranch = '(?s)if \(extension == "\.data"\).*?(?=if \(extension == "\.png"\))'
                if ($s -notmatch $dataBranch) { throw 'Unexpected atlas texture decode path' }
                $s = $s -replace $dataBranch, @'
if (extension == ".data")
            {
                int width, height;
                string file = System.IO.Path.Combine(Engine.ContentDirectory, this.Path);
                if (!global::Platform.AtlasTexture.Describe(file, out width, out height))
                    throw new IOException("Invalid atlas texture: " + file);
                base.Width = width;
                base.Height = height;
                this.pendingAtlas = file;
                return;
            }

'@
                $s = $s -replace '(?m)^\s*internal static readonly byte\[\] (buffer|bytes) = new byte\[\d+\];', ''
                $s = $s.Replace('return this.Texture == null || this.Texture.IsDisposed || this.Texture.GraphicsDevice.IsDisposed;',
                    'return this.pendingAtlas == null && (this.texture == null || this.texture.IsDisposed || this.texture.GraphicsDevice.IsDisposed);')
                $s = $s.Replace('if (this.Texture != null && !this.Texture.IsDisposed)', 'if (this.texture != null && !this.texture.IsDisposed)')
                $s = $s.Replace('this.Texture.Dispose();', 'this.texture.Dispose();')
                $s = $s.Replace('public Texture2D Texture;', @'
private string pendingAtlas;
        private Texture2D texture;

        public Texture2D Texture
        {
            get
            {
                if (this.pendingAtlas == null)
                    return this.texture;
                int width, height;
                byte[] pixels = global::Platform.AtlasTexture.Decode(this.pendingAtlas, out width, out height);
                if (pixels == null || width != base.Width || height != base.Height)
                    throw new IOException("Invalid atlas texture: " + this.pendingAtlas);
                Texture2D loaded = new Texture2D(Engine.Graphics.GraphicsDevice, width, height);
                try
                {
                    loaded.SetData<byte>(pixels, 0, pixels.Length);
                }
                catch
                {
                    loaded.Dispose();
                    throw;
                }
                this.Texture = loaded;
                return loaded;
            }
            set
            {
                this.pendingAtlas = null;
                this.texture = value;
            }
        }
'@)
            }
            $s = $s.Replace('BitConverter.ToInt32(', 'CompilerHelpers.ReadInt32LittleEndian(')
            $s=$s -replace '(Color|byte)\* (ptr\d*);', '$1[] $2;' -replace '= &(array\d)\[0\];','= $1;'
        }
        'PlaybackData.cs' {
            # Legacy playback starts with a binary count. Inspect the length-prefixed
            # TIMELINE marker before asking the UTF-8 reader to decode it.
            $s = $s.Replace('binaryReader.ReadString() == "TIMELINE"', 'CompilerHelpers.HasTimelineHeader(buffer)')
            $s = $s.Replace('num = binaryReader.ReadInt32();', 'binaryReader.BaseStream.Seek(9L, SeekOrigin.Begin); num = binaryReader.ReadInt32();')
        }
        'Atlas.cs' {
            # Compile the packed formats independently so the runtime resolves
            # XML dependencies only when an XML format is selected.
            $packedFormats = '(?s)IL_521:\s*(?<packed>.*?)\s*IL_6D8:\s*(?<separate>.*?)\s*IL_88F:'
            $parts = [regex]::Match($s, $packedFormats)
            if (!$parts.Success) { throw 'Unexpected packed atlas layout' }
            $s = $s.Remove($parts.Index, $parts.Length).Insert($parts.Index, "IL_88F:")
            $s = $s.Replace('goto IL_521;', 'ReadPackedAtlas(atlas, path); return;').Replace('goto IL_6D8;', 'ReadSeparateAtlas(atlas, path); return;')
            $entry = 'private static void ReadAtlasData(Atlas atlas, string path, Atlas.AtlasDataFormat format)'
            $s = $s.Replace($entry, @"
private static void ReadPackedAtlas(Atlas atlas, string path) {
                $($parts.Groups['packed'].Value)
            }

            private static void ReadSeparateAtlas(Atlas atlas, string path) {
                $($parts.Groups['separate'].Value)
            }

            $entry {
                if (format == AtlasDataFormat.Packer) ReadPackedAtlas(atlas, path);
                else if (format == AtlasDataFormat.PackerNoAtlas) ReadSeparateAtlas(atlas, path);
                else ReadOtherAtlas(atlas, path, format);
            }

            private static void ReadOtherAtlas(Atlas atlas, string path, Atlas.AtlasDataFormat format)
"@)
        }
        'WindSnowFG.cs' { $s=$s -replace 'foreach \(Vector2 vector in this.positions\)\s*\{','foreach (Vector2 sourcePosition in this.positions) { Vector2 vector = sourcePosition;' }
        'Commands.cs' { $s=$s.Replace('foreach (string text in stackTrace.Split','foreach (string sourceText in stackTrace.Split').Replace('int num = text.LastIndexOf(" in ")','string text = sourceText; int num = text.LastIndexOf(" in ")') }
        'SummitGemManager.cs' { $s=$s -replace '(?m)^\s*gem = null;', '' }
        'CS02_Mirror.cs' { $s=$s.Replace('List<Entity>.Enumerator enumerator = default(List<Entity>.Enumerator);','') }
        { $_ -in 'GFX.cs','SummitCheckpoint.cs','PlayerHair.cs' } { $s=$s.Replace('object obj = ', 'var obj = ').Replace('object obj2 = obj;', 'var obj2 = obj;') }
        'OuiAssistMode.cs' { $s=$s.Replace('goto IL_42B;', 'yield break;').Replace('IL_42B:', '') }
        'Level.cs' {
            $s=$s.Replace('TextMenu.Item item;', 'TextMenu.Item optionsItem;')
            $s=[regex]::Replace($s,'(?s)TextMenu.Item item = null;.{0,150}menu_pause_return".{0,440}?ConfirmSfx',{param($m) $m.Value -creplace '\bitem\b','returnItem'})
            $s=[regex]::Replace($s,'(?s)\n\t\t\titem = null;.{0,160}menu_pause_options.{0,240}?IndexOf\(item\)',{param($m) $m.Value -creplace '\bitem\b','optionsItem'})
        }
    }
    # Move the shared tail outside its nested branch to restore legal C# goto scope.
    foreach ($jump in @(@('CrumblePlatform.cs',109,179,185),@('OuiFileNaming.cs',222,246,250),@('Pico8\Classic.cs',400,405,410))) {
        if ($item.Include -ne $jump[0]) { continue }
        $a=$s -split '\r?\n'
        $start=$jump[1]-1
        $end=$jump[2]-1
        $target=$jump[3]-1
        if ($a[$target].Trim() -ne ('goto '+$a[$start].Trim().TrimEnd(':')+';')) { throw "Unexpected jump in $path" }
        $tail=$a[$start..$end] -join [Environment]::NewLine
        $a[$start]=$a[$target]
        for($i=$start+1;$i -le $end;$i++){ $a[$i]='' }
        $a[$target]=$tail
        $s=$a -join [Environment]::NewLine
    }
    if ($s -cne $original -or $s -match '<>|<PrivateImplementationDetails>') {
        $s=$s -replace '(?m)^.*CS\$<>8__locals1 = null;|^.*<>c__DisplayClass.*$|^.*CS\$<>8__locals\d\.(<>4__this|CS\$<>8__locals\d) = .*$', ''
        $s=$s -replace '(?:CS\$<>8__locals\d\.)+<>4__this','this' -replace '(?:CS\$<>8__locals\d\.)+<>9__9','cached9'
        $s=$s -replace '(?:CS\$<>8__locals\d\.)+(\w+)','captured_$1'
        $s=$s -replace '(?m)^(\s*)(captured_\w+) = ', '$1var $2 = '
        $s=$s.Replace('var captured_glassbg = GFX.Game["objects/mirror/glassbreak09"]','captured_glassbg = GFX.Game["objects/mirror/glassbreak09"]')
        $s=$s -replace '<>4__this','closureThis' -replace '<>9__','cached_'
        $s=$s -replace '(Action(?:<Tween>)? cached_\d+);','$1 = null;'
        $s=$s.Replace('var captured_minimal = minimal;', 'Action cached9 = null; var captured_minimal = minimal;')
        $s=$s.Replace('<PrivateImplementationDetails>.ComputeStringHash','CompilerHelpers.ComputeStringHash')
        # The two omitted array initializers were recovered from the local static data fields.
        $s=$s -replace 'new Keys\[3\];\s+RuntimeHelpers.InitializeArray\(array, fieldof\(<PrivateImplementationDetails>.66336979A2F1495881DE511DADF5E095C9571DCC\).FieldHandle\);','new Keys[] { (Keys)90, (Keys)86, (Keys)160 };'
        $s=$s -replace 'new Buttons\[4\];\s+RuntimeHelpers.InitializeArray\(array, fieldof\(<PrivateImplementationDetails>.43C95568B0DD539C3C647B8B9A44D6F5969D5C4C\).FieldHandle\);','new Buttons[] { (Buttons)8388608, (Buttons)4194304, (Buttons)256, (Buttons)512 };'
        $name=$item.Include.Replace('\','_')
        Write-Source $name $s
        $path=Join-Path $dest $name
    }
    '"'+$path+'"'
}
Write-Source 'CompilerHelpers.cs' @'
namespace Platform {
    internal static class AtlasTexture {
        [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern bool Describe(string path, out int width, out int height);
        [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern byte[] Decode(string path, out int width, out int height);
    }
    internal static class PpuTrace {
        [System.Runtime.InteropServices.DllImport("__Internal", EntryPoint="ppu_trace")]
        internal static extern void Emit(int method, int phase, long value);
    }
}
internal static class CompilerHelpers {
    internal static bool HasTimelineHeader(byte[] data) {
        const string marker = "TIMELINE";
        if (data.Length <= marker.Length || data[0] != marker.Length) return false;
        for (int i = 0; i < marker.Length; ++i)
            if (data[i + 1] != marker[i]) return false;
        return true;
    }

    internal static int ReadInt32LittleEndian(byte[] data, int offset) {
        return data[offset] | (data[offset + 1] << 8) |
            (data[offset + 2] << 16) | (data[offset + 3] << 24);
    }

    internal static uint ComputeStringHash(string value) {
        if (value == null) return 0;
        uint hash = 2166136261u;
        foreach (char c in value) hash = unchecked((hash ^ c) * 16777619u);
        return hash;
    }
}
'@
$files+='"'+$dest+'\CompilerHelpers.cs"'
if ($DiagnosticNativeAtlas) {
    $files += '"' + (Join-Path $root 'patches\dna\GameAttributes.cs') + '"'
}
Write-Source 'trace.tsv' ($traceIds -join [Environment]::NewLine)
Write-Source 'game.rsp' ($files -join [Environment]::NewLine)
& "$root\out\tools\roslyn\tasks\net472\csc.exe" /nologo /unsafe /optimize+ /target:exe /main:Celeste.Celeste /deterministic+ "/out:$OutputDirectory\Game.il.exe" "/r:$OutputDirectory\FNA.dll" "/r:$OutputDirectory\Steamworks.NET.dll" "@$dest\game.rsp"
if ($LASTEXITCODE) { throw 'Celeste source compilation failed' }
# Validate the compiled metadata independently of the C# source patches.
$null=[Reflection.Assembly]::LoadFrom("$root\out\tools\il2c\tasks\net46\Mono.Cecil.dll")
$module=[Mono.Cecil.ModuleDefinition]::ReadModule("$OutputDirectory\Game.il.exe")
try {
    if ($module.EntryPoint.FullName -cne 'System.Void Celeste.Celeste::Main(System.String[])') {
        throw 'Unexpected entry point'
    }
    $report=foreach ($row in $traceIds) {
        $id,$file,$sig=$row.Split([char]9)
        $typeName=@{'Celeste.cs'='Celeste.Celeste';'GameLoader.cs'='Celeste.GameLoader';'Monocle\Engine.cs'='Monocle.Engine'}[$file]
        $method=$module.GetType($typeName).Methods | Where-Object Name -eq ($sig.Split('(')[0])
        if (@($method).Count -ne 1) { throw "Ambiguous method $sig" }
        $ops=$method.Body.Instructions
        $calls=@($ops | Where-Object { $_.Operand -is [Mono.Cecil.MethodReference] -and $_.Operand.FullName.Contains('Platform.PpuTrace::Emit(') })
        if ($calls.Count -lt 2) { throw "Missing instrumentation in $sig" }
        "$id $($method.MetadataToken) $($method.FullName)"
        $ops | ForEach-Object { $_.ToString() }
    }
    Write-Source 'instrumented.il' ($report -join [Environment]::NewLine)
} finally { $module.Dispose() }
Write-Host "Celeste source files compiled: $($files.Count-1). Entry: Celeste.Celeste.Main"
