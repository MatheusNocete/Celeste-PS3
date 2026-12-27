param([string]$Unity = 'C:\Program Files\Uinty', [string]$GameDirectory = $env:CELESTE_GAME_DIR)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$sdk = & "$PSScriptRoot\configure.ps1"
if (!$GameDirectory) { $GameDirectory = 'E:\SteamLibrary\steamapps\common\Celeste' }
$content = (Resolve-Path -LiteralPath (Join-Path $GameDirectory 'Content')).Path
$profile = Join-Path $Unity 'Editor\Data\PlaybackEngines\PS3Player\Tools\MonoPS3'
$prepared = Join-Path $root 'out\Debug\dna'
$runtime = Join-Path $root 'out\retired-dna'
$dir = (New-Item -ItemType Directory -Force (Join-Path $root 'out\celeste-dna-corelib')).FullName
$boot = (New-Item -ItemType Directory -Force "$dir\boot").FullName

& robocopy (Join-Path $root 'references\DotNetAnywhere\corlib') "$dir\src" /E /XD bin obj /NFL /NDL /NJH /NJS /NP
if ($LASTEXITCODE -ge 8) { throw 'Unable to stage DotNetAnywhere corlib' }
Copy-Item "$root\patches\dna\CoreTypes.cs" "$dir\src\System\EventHandler.cs" -Force
Copy-Item "$root\patches\dna\HashSet.cs" "$dir\src\System.Collections.Generic\DiagnosticHashSet.cs" -Force
Copy-Item "$root\patches\dna\Reflection.cs" "$dir\src\System.Reflection\DiagnosticReflection.cs" -Force
Copy-Item "$root\patches\dna\BinaryReader.cs" "$dir\src\System.IO\BinaryReader.cs" -Force
Copy-Item "$root\patches\dna\MemoryStream.cs" "$dir\src\System.IO\MemoryStream.cs" -Force
Copy-Item "$root\patches\dna\BitArray.cs" "$dir\src\System.Collections\BitArray.cs" -Force
Copy-Item "$root\patches\dna\Hashtable.cs" "$dir\src\System.Collections\Hashtable.cs" -Force
Copy-Item "$root\patches\dna\TextWriter.cs" "$dir\src\System.IO\TextWriter.cs" -Force
Copy-Item "$root\patches\dna\Stack.cs" "$dir\src\System.Collections\Stack.cs" -Force
$project = "$dir\src\corlib.csproj"
$interlockedPath = "$dir\src\System.Threading\Interlocked.cs"
$interlockedSource = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System.Threading\Interlocked.cs")
$interlockedSource = $interlockedSource.Replace('public static class Interlocked {', @'
public static class Interlocked {
        [MethodImpl(MethodImplOptions.InternalCall)]
        public static extern T CompareExchange<T>(ref T location, T value, T comparand) where T : class;
'@)
[IO.File]::WriteAllText($interlockedPath, $interlockedSource)
$managedThreadPath = "$dir\src\System.Threading\Thread.cs"
$managedThread = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System.Threading\Thread.cs")
$threadSleep = [regex]::Match($managedThread, '(?m)^\s*\[MethodImpl\(MethodImplOptions.InternalCall\)\][\r\n\t ]*extern public static void Sleep\(int')
if (!$threadSleep.Success) { throw 'Unexpected managed Thread.Sleep declaration' }
$managedThread = $managedThread.Insert($threadSleep.Index,
    "`n        [MethodImpl(MethodImplOptions.InternalCall)]`n        public static extern void SpinWait(int iterations);`n")
[IO.File]::WriteAllText($managedThreadPath, $managedThread)
Copy-Item "$root\patches\dna\ExceptionSerialization.cs" "$dir\src\System\DiagnosticExceptionSerialization.cs" -Force
Copy-Item "$root\patches\dna\Buffer.cs" "$dir\src\System\DiagnosticBuffer.cs" -Force
foreach ($type in 'Exception','SystemException','ArgumentOutOfRangeException','Random') {
    $path = "$dir\src\System\$type.cs"
    $source = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System\$type.cs")
    $declaration = "public class $type"
    if (!$source.Contains($declaration)) { throw "Unexpected corlib declaration for $type" }
    [IO.File]::WriteAllText($path, $source.Replace($declaration, "public partial class $type"))
}
$culturePath = "$dir\src\System.Globalization\CultureInfo.cs"
$cultureSource = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System.Globalization\CultureInfo.cs")
$listPath = "$dir\src\System.Collections.Generic\List.cs"
$listSource = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System.Collections.Generic\List.cs")
[IO.File]::WriteAllText($listPath, $listSource.Replace('public class List<T>', 'public partial class List<T>'))
[IO.File]::WriteAllText($culturePath, $cultureSource.Replace('public class CultureInfo {', 'public partial class CultureInfo {'))
$directoryPath = "$dir\src\System.IO\Directory.cs"
$directorySource = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System.IO\Directory.cs")
[IO.File]::WriteAllText($directoryPath, $directorySource.Replace('public static class Directory {', 'public static partial class Directory {'))
$xml = [IO.File]::ReadAllText($project)
$entry = '<Compile Include="System\Nullable.cs" />'
if (!$xml.Contains($entry)) { throw 'Unexpected DotNetAnywhere corlib project' }
Copy-Item "$root\patches\dna\StringReader.cs" "$dir\src\System.IO\StringReader.cs" -Force
foreach ($file in 'System\EventHandler.cs','System\DiagnosticExceptionSerialization.cs','System\DiagnosticBuffer.cs','System.IO\BinaryReader.cs','System.IO\MemoryStream.cs','System.IO\TextWriter.cs','System.IO\StringReader.cs','System.Collections\Stack.cs','System.Collections\BitArray.cs','System.Collections\Hashtable.cs','System.Reflection\DiagnosticReflection.cs','System.Collections.Generic\DiagnosticHashSet.cs') {
    $include = '<Compile Include="' + $file + '" />'
    if (!$xml.Contains($include)) { $xml = $xml.Replace($entry, $entry + $include) }
}
[IO.File]::WriteAllText($project, $xml)
$encoding = "$dir\src\System.Text\Encoding.cs"
$encodingSource = [IO.File]::ReadAllText($encoding)
$encodingSource = $encodingSource.Replace('new UnicodeEncoding(true, false)', 'new UnicodeEncoding(false, true)')
$encodingAnchor = 'public abstract Decoder GetDecoder();'
if (!$encodingSource.Contains('public virtual string GetString(byte[] bytes)')) {
    if (!$encodingSource.Contains($encodingAnchor)) { throw 'Unexpected corlib Encoding source' }
    $implementation = @"
$encodingAnchor

        private static readonly Encoding bigEndianUnicode = new UnicodeEncoding(true, true);
        private static readonly Encoding ascii = new DiagnosticAsciiEncoding();
        public static Encoding BigEndianUnicode { get { return bigEndianUnicode; } }
        public static Encoding ASCII { get { return ascii; } }

        public static Encoding GetEncoding(string name) {
            if (name == null) throw new ArgumentNullException("name");
            switch (name.ToLowerInvariant()) {
                case "utf-8": case "utf8": return UTF8;
                case "utf-16": case "utf-16le": case "unicode": return Unicode;
                case "utf-16be": case "unicodefffe": return BigEndianUnicode;
                case "ascii": case "us-ascii": return ASCII;
                default: throw new ArgumentException("Unsupported encoding: " + name, "name");
            }
        }

        private sealed class DiagnosticAsciiEncoding : Encoding {
            public override int GetMaxCharCount(int byteCount) { return byteCount; }
            public override Decoder GetDecoder() { return new DiagnosticAsciiDecoder(); }
        }

        private sealed class DiagnosticAsciiDecoder : Decoder {
            protected override int GetCharsSafe(byte[] bytes, int index, int count, char[] chars, int offset, bool flush) {
                if (count > chars.Length - offset) throw new ArgumentException("Destination buffer is too small.");
                for (int i = 0; i < count; ++i) {
                    byte value = bytes[index + i];
                    chars[offset + i] = value < 128 ? (char)value : '?';
                }
                return count;
            }
        }

        public virtual string GetString(byte[] bytes) {
            if (bytes == null) throw new ArgumentNullException("bytes");
            return GetString(bytes, 0, bytes.Length);
        }

        public virtual string GetString(byte[] bytes, int index, int length) {
            if (bytes == null) throw new ArgumentNullException("bytes");
            if (index < 0 || length < 0 || index > bytes.Length - length) throw new ArgumentOutOfRangeException("index");
            if (length == 0) return String.Empty;
            char[] chars = new char[GetMaxCharCount(length)];
            int count = GetDecoder().GetChars(bytes, index, length, chars, 0, true);
            return new string(chars, 0, count);
        }
"@
    [IO.File]::WriteAllText($encoding, $encodingSource.Replace($encodingAnchor, $implementation))
}
$unicodePath = "$dir\src\System.Text\UnicodeEncoding.cs"
$unicode = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System.Text\UnicodeEncoding.cs")
$unicode = $unicode.Replace('private class UnicodeDecoder : Decoder {', 'private class UnicodeDecoder : Decoder { private int pending = -1;')
$unicode = $unicode.Replace('throw new Exception("The method or operation is not implemented.");', @'
int start = charIndex;
                for (int end = byteIndex + byteCount; byteIndex < end; ++byteIndex) {
                    int next = bytes[byteIndex];
                    if (pending < 0) { pending = next; continue; }
                    if (charIndex >= chars.Length) throw new ArgumentException("Destination buffer is too small.");
                    chars[charIndex++] = (char)(bigEndian ? (pending << 8) | next : pending | (next << 8));
                    pending = -1;
                }
                if (flush && pending >= 0) {
                    if (charIndex >= chars.Length) throw new ArgumentException("Destination buffer is too small.");
                    chars[charIndex++] = '\ufffd';
                    pending = -1;
                }
                return charIndex - start;
'@).Replace('return byteCount / 2;', 'return byteCount / 2 + 1;')
[IO.File]::WriteAllText($unicodePath, $unicode)
$timeSpan = "$dir\src\System\TimeSpan.cs"
$timeSource = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System\TimeSpan.cs")
if (!$timeSource.Contains('public static TimeSpan FromMilliseconds(double value)')) {
    $timeAnchor = 'public const long TicksPerMillisecond = 10000L;'
    if (!$timeSource.Contains($timeAnchor)) { throw 'Unexpected corlib TimeSpan source' }
    $interval = @"
$timeAnchor

        private static TimeSpan FromInterval(double value, double scale) {
            if (Double.IsNaN(value)) throw new ArgumentException("NaN duration.", "value");
            double milliseconds = value * scale + (value < 0 ? -0.5 : 0.5);
            if (milliseconds < Int64.MinValue / TicksPerMillisecond ||
                milliseconds > Int64.MaxValue / TicksPerMillisecond)
                throw new OverflowException("Duration outside the TimeSpan range.");
            return new TimeSpan((long)milliseconds * TicksPerMillisecond);
        }

        public static TimeSpan FromMilliseconds(double value) { return FromInterval(value, 1); }
        public static TimeSpan FromSeconds(double value) { return FromInterval(value, 1000); }
        public static TimeSpan FromTicks(long value) { return new TimeSpan(value); }
"@
    [IO.File]::WriteAllText($timeSpan, $timeSource.Replace($timeAnchor, $interval))
}
$environment = "$dir\src\System\Environment.cs"
$environmentSource = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System\Environment.cs")
$environmentAnchor = 'class Environment {'
if (!$environmentSource.Contains($environmentAnchor)) { throw 'Unexpected corlib Environment source' }
$environmentShim = @"
$environmentAnchor
        private static readonly Collections.Generic.Dictionary<string, string> variables =
            new Collections.Generic.Dictionary<string, string>();

        public static string GetEnvironmentVariable(string variable) {
            if (variable == null) throw new ArgumentNullException("variable");
            string value;
            return variables.TryGetValue(variable, out value) ? value : null;
        }

        public static void SetEnvironmentVariable(string variable, string value) {
            if (variable == null) throw new ArgumentNullException("variable");
            if (variable.Length == 0 || variable.IndexOf('=') >= 0)
                throw new ArgumentException("Invalid environment variable name.", "variable");
            if (String.IsNullOrEmpty(value)) variables.Remove(variable);
            else variables[variable] = value;
        }

        public static string[] GetCommandLineArgs() {
            // The diagnostic launches /app_home/Celeste.exe with no game arguments.
            return new string[] { AppDomain.CurrentDomain.BaseDirectory + AppDomain.CurrentDomain.FriendlyName };
        }
"@
[IO.File]::WriteAllText($environment, $environmentSource.Replace($environmentAnchor, $environmentShim))
$typeFile = "$dir\src\System\Type.cs"
$typeCode = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System\Type.cs")
$typeAnchor = 'public abstract Type BaseType {'
$typeShim = @"
[MethodImpl(MethodImplOptions.InternalCall)]
        public extern bool IsAssignableFrom(Type other);

        public static bool operator ==(Type left, Type right) {
            return Object.ReferenceEquals(left, right);
        }

        public static bool operator !=(Type left, Type right) {
            return !Object.ReferenceEquals(left, right);
        }

        public override bool Equals(object other) {
            return Object.ReferenceEquals(this, other);
        }

        public override int GetHashCode() {
            return base.GetHashCode();
        }

        public ConstructorInfo GetConstructor(Type[] types) {
            if (types == null) throw new ArgumentNullException("types");
            for (int i = 0; i < types.Length; ++i)
                if (types[i] == null) throw new ArgumentNullException("types");
            IntPtr handle = DiagnosticReflection.FindConstructor(this, types);
            return handle == IntPtr.Zero ? null : new ConstructorInfo(handle);
        }

        public FieldInfo[] GetFields(BindingFlags flags) {
            int[] handles = DiagnosticReflection.FieldHandles(this, (int)flags);
            FieldInfo[] fields = new FieldInfo[handles.Length];
            for (int index = 0; index < handles.Length; index++)
                fields[index] = new FieldInfo(new IntPtr(handles[index]));
            return fields;
        }

        public bool IsAbstract { get { return (DiagnosticReflection.TypeFlags(this) & 128) != 0; } }

        public MethodInfo[] GetMethods() {
            return GetMethods(BindingFlags.Public | BindingFlags.Static | BindingFlags.Instance);
        }

        public MethodInfo GetMethod(string name, Type[] parameters) {
            if (name == null) throw new ArgumentNullException("name");
            if (parameters == null) throw new ArgumentNullException("parameters");
            MethodInfo[] methods = GetMethods(BindingFlags.Public | BindingFlags.Instance | BindingFlags.Static | BindingFlags.FlattenHierarchy);
            for (int i = 0; i < methods.Length; ++i) {
                MethodInfo method = methods[i];
                if (method.Name == name && DiagnosticReflection.MatchesParameters(method.Handle, parameters))
                    return method;
            }
            return null;
        }

        public MethodInfo[] GetMethods(BindingFlags flags) {
            int[] handles = DiagnosticReflection.MethodHandles(this, (int)flags);
            MethodInfo[] methods = new MethodInfo[handles.Length];
            for (int index = 0; index < handles.Length; ++index)
                methods[index] = new MethodInfo(new IntPtr(handles[index]));
            return methods;
        }

        $typeAnchor
"@
[IO.File]::WriteAllText($typeFile, $typeCode.Replace($typeAnchor, $typeShim))
$memberInfoPath = "$dir\src\System.Reflection\MemberInfo.cs"
$memberInfo = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System.Reflection\MemberInfo.cs")
$memberInfo = $memberInfo.Replace('public abstract string Name { get;}', 'public abstract string Name { get;} public virtual Type DeclaringType { get { return null; } }')
[IO.File]::WriteAllText($memberInfoPath, $memberInfo)
$intptr = "$dir\src\System\IntPtr.cs"
$intptrSource = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System\IntPtr.cs")
$intptrAnchor = 'public int ToInt32() {'
$intptrSource = $intptrSource.Replace($intptrAnchor,
    'public static explicit operator void*(IntPtr pointer) { return pointer.value; } ' +
    'public static explicit operator IntPtr(int value) { return new IntPtr(value); } ' +
    'public static explicit operator IntPtr(void* pointer) { return new IntPtr(pointer); } ' + $intptrAnchor)
[IO.File]::WriteAllText($intptr, $intptrSource)
$stringPath = "$dir\src\System\String.cs"
$stringSource = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System\String.cs")
$stringSource = $stringSource.Replace('public class String :', 'public partial class String :')
$stringSource = $stringSource.Replace('return this.Substring(0, str.length) == str;', @'
if (str == null) throw new ArgumentNullException("str");
            return str.length <= this.length && this.Substring(0, str.length) == str;
'@)
$stringSource = $stringSource -replace '(?s)public string Replace\(char oldChar, char newChar\)\s*\{.*?\}', @"
[System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        public extern string Replace(char oldChar, char newChar);
"@
[IO.File]::WriteAllText($stringPath, $stringSource)
$fileStreamPath = "$dir\src\System.IO\FileStream.cs"
$fileStream = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System.IO\FileStream.cs")
$fileStream = $fileStream.Replace('private string filename;', 'private string filename; public string Name { get { return Path.GetFullPath(filename); } }')
$fileStream = $fileStream -replace '(?s)public override long Seek\(long offset, SeekOrigin origin\)\s*\{[^}]*\}', @'
        public override long Seek(long offset, SeekOrigin origin) {
            if (handle == IntPtr.Zero) throw new ObjectDisposedException("FileStream");
            if ((int)origin < 0 || (int)origin > 2) throw new ArgumentException("Invalid seek origin.");
            long position = SeekNative(handle, offset, (int)origin);
            if (position < 0) throw new IOException("Unable to seek in " + filename);
            return position;
        }

        [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        private static extern long SeekNative(IntPtr handle, long offset, int origin);
'@
$fileStream = $fileStream -replace '(?s)public override long Length\s*\{.*?(?=public override long Position)', @'
public override long Length {
            get {
                long saved = Position;
                try { return Seek(0, SeekOrigin.End); }
                finally { Position = saved; }
            }
        }

'@
$fileStream = $fileStream -replace '(?s)public override long Position\s*\{\s*get\s*\{[^}]*\}\s*set\s*\{[^}]*\}\s*\}', @'
public override long Position {
            get { return Seek(0, SeekOrigin.Current); }
            set {
                if (value < 0) throw new ArgumentOutOfRangeException("value");
                Seek(value, SeekOrigin.Begin);
            }
        }
'@
[IO.File]::WriteAllText($fileStreamPath, $fileStream)
$filePath = "$dir\src\System.IO\File.cs"
$fileSource = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System.IO\File.cs")
$fileSource = $fileSource.Replace('public static class File {', @'
public static class File {
        public static byte[] ReadAllBytes(string path) {
            using (FileStream input = OpenRead(path)) {
                long length = input.Seek(0, SeekOrigin.End);
                if (length > Int32.MaxValue) throw new IOException("File is too large.");
                input.Seek(0, SeekOrigin.Begin);
                byte[] data = new byte[(int)length];
                int offset = 0;
                while (offset < data.Length) {
                    int count = input.Read(data, offset, data.Length - offset);
                    if (count == 0) throw new EndOfStreamException();
                    offset += count;
                }
                return data;
            }
        }
'@)
[IO.File]::WriteAllText($filePath, $fileSource)
$dictionaryFile = "$dir\src\System.Collections.Generic\Dictionary.cs"
$dictionary = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System.Collections.Generic\Dictionary.cs")
$dictionary = $dictionary.Replace('uint hash = (uint)key.GetHashCode();', 'uint hash = (uint)this.comparer.GetHashCode(key);')
$rehash = 'this.Add(currentKeySlot[listIdx], currentValueSlot[listIdx], false);'
if (!$dictionary.Contains($rehash)) { throw 'Unexpected dictionary resize path' }
$dictionary = $dictionary.Replace($rehash, @'
TKey oldKey = currentKeySlot[listIdx];
                            int destination = this.GetSlot(oldKey);
                            if (this.keys[destination] == null) {
                                this.keys[destination] = new List<TKey>(1);
                                this.values[destination] = new List<TValue>(1);
                            }
                            this.keys[destination].Add(oldKey);
                            this.values[destination].Add(currentValueSlot[listIdx]);
                            this.count++;
'@)
$dictionary = $dictionary.Replace('slot = key.GetHashCode() % this.capacity;', 'this.count++; slot = this.GetSlot(key);')
[IO.File]::WriteAllText($dictionaryFile, $dictionary)
$pathSourceFile = "$dir\src\System.IO\Path.cs"
$pathSource = [IO.File]::ReadAllText("$root\references\DotNetAnywhere\corlib\System.IO\Path.cs")
$pathSource = $pathSource -replace '(public\s+static\s+string\s+Combine\(string\s+\w+,\s*string\s+\w+\))', @'
public static string Combine(string first, string second, string third) {
            return Combine(Combine(first, second), third);
        }

        $1
'@
[IO.File]::WriteAllText($pathSourceFile, $pathSource)
& $sdk.MSBuild $project /p:Configuration=Release /p:PostBuildEvent= /nologo /v:q
if ($LASTEXITCODE) { throw 'Corlib build failed' }

# MemberRefParent tag 0 represents TypeDef.
$meta = [IO.File]::ReadAllText("$prepared\MetaData.c")
$old = '"z\x01\x1A\x06\x1Bzzz"'
if (!$meta.Contains($old)) { throw 'Unexpected MemberRefParent table encoding' }
$meta = $meta.Replace($old, '"\x02\x01\x1A\x06\x1Bzzz"')
[IO.File]::WriteAllText("$dir\MetaData.c", $meta)
& "$($sdk.SdkRoot)\host-win32\ppu\bin\ppu-lv2-gcc.exe" -std=gnu99 -fno-strict-aliasing "-I$prepared" -c "$dir\MetaData.c" -o "$dir\MetaData.o"
if ($LASTEXITCODE) { throw 'Metadata object build failed' }
$search = [IO.File]::ReadAllText("$prepared\MetaData_Search.c")
$lookup = 'pTypeRef = (tMD_TypeRef*)pTableEntry;'
$redirect = @"
$lookup
                if (strcmp(pTypeRef->nameSpace, "System.Collections.Generic") == 0 &&
                    strcmp(pTypeRef->name, "HashSet``1") == 0) {
                    pTypeRef->pTypeDef = MetaData_GetTypeDefFromFullName("corlib", pTypeRef->nameSpace, pTypeRef->name);
                    return pTypeRef->pTypeDef;
                }
"@
$search = $search.Replace($lookup, $redirect)
[IO.File]::WriteAllText("$dir\MetaData_Search.c", $search)
& "$($sdk.SdkRoot)\host-win32\ppu\bin\ppu-lv2-gcc.exe" -std=gnu99 "-I$prepared" -c "$dir\MetaData_Search.c" -o "$dir\MetaData_Search.o"
if ($LASTEXITCODE) { throw 'Metadata type resolution build failed' }
$generics = [IO.File]::ReadAllText("$prepared\Generics.c")
$instantiate = 'pMethod = Generics_GetMethodDefFromCoreMethod(pCoreMethod, pCoreMethod->pParentType, argCount, ppTypeArgs);'
$owner = @"
    tMD_TypeDef* parent = pCoreMethod->pParentType;
    if (parent == NULL) {
        parent = MetaData_GetTypeDefFromMethodDef(pCoreMethod);
        MetaData_Fill_TypeDef(parent, NULL, NULL);
    }
    pMethod = Generics_GetMethodDefFromCoreMethod(pCoreMethod, parent, argCount, ppTypeArgs);
"@
if (!$generics.Contains($instantiate)) { throw 'Unexpected generic method construction' }
[IO.File]::WriteAllText("$dir\Generics.c", $generics.Replace($instantiate, $owner))
& "$($sdk.SdkRoot)\host-win32\ppu\bin\ppu-lv2-gcc.exe" -std=gnu99 "-I$prepared" -c "$dir\Generics.c" -o "$dir\Generics.o"
if ($LASTEXITCODE) { throw 'Generic method construction build failed' }
$pinvoke = [IO.File]::ReadAllText("$prepared\PInvoke.c")
$libraryLookup = 'pLib = GetLib(libName);'
$invoke = 'if (pReturnType != NULL) {'
if (!$pinvoke.Contains($libraryLookup) -or !$pinvoke.Contains($invoke)) {
    throw 'Unexpected prepared P/Invoke source'
}
$pinvoke = $pinvoke.Replace($libraryLookup, @"
    extern void ppu_trace(int, int, long long);
    if (!strcmp((const char*)libName, "__Internal") &&
        !strcmp((const char*)pImplMap->importName, "ppu_trace")) {
        return (fnPInvoke)ppu_trace;
    }
    extern void* ps3_fna_allocate(int);
    extern void ps3_fna_free(void*);
    extern int ps3_fna3d_call(const char*, const unsigned*, unsigned*);
    extern int ps3_open_display(void);
    extern void ps3_close_display(void);
    if (!strcmp((const char*)libName, "__Internal")) {
        const char* name = (const char*)pImplMap->importName;
        if (!strcmp(name, "ps3_fna_allocate")) return (fnPInvoke)ps3_fna_allocate;
        if (!strcmp(name, "ps3_fna_free")) return (fnPInvoke)ps3_fna_free;
        if (!strcmp(name, "ps3_open_display")) return (fnPInvoke)ps3_open_display;
        if (!strcmp(name, "ps3_close_display")) return (fnPInvoke)ps3_close_display;
    }
    extern int steam_host_call(const char*, unsigned int, char*, unsigned int);
    if (!strcmp((const char*)libName, "FNA3D")) return (fnPInvoke)ps3_fna3d_call;
    if (!strcmp((const char*)libName, "CSteamworks")) {
        const char* operation = (const char*)pImplMap->importName;
        if (!strcmp(operation, "RestartAppIfNecessary") ||
            !strcmp(operation, "Init") ||
            !strcmp(operation, "ISteamApps_GetCurrentGameLanguage") ||
            !strcmp(operation, "SteamClient_") ||
            !strcmp(operation, "ISteamUserStats_RequestCurrentStats") ||
            !strcmp(operation, "ISteamUserStats_RequestGlobalStats") ||
            !strcmp(operation, "RunCallbacks")) {
            return (fnPInvoke)steam_host_call;
        }
        log_f(0, "[Steamworks] Unsupported PS3 host operation: %s.\n", operation);
        exit(3);
    }
    $libraryLookup
"@)
$pinvoke = $pinvoke.Replace($invoke, @"
    extern void ppu_trace(int, int, long long);
    if (pFn == (void*)ppu_trace) {
        long long value;
        memcpy(&value, pParams + 8, sizeof(value));
        ppu_trace(*(I32*)pParams, *(I32*)(pParams + 4), value);
        return 0;
    }
    extern int steam_host_call(const char*, unsigned int, char*, unsigned int);
    extern void* ps3_fna_allocate(int);
    extern void ps3_fna_free(void*);
    extern int ps3_fna3d_call(const char*, const unsigned*, unsigned*);
    extern int ps3_open_display(void);
    extern void ps3_close_display(void);
    if (pFn == (void*)ps3_fna_allocate) {
        *(void**)pReturnValue = ps3_fna_allocate(*(I32*)pParams);
        return sizeof(void*);
    }
    if (pFn == (void*)ps3_fna_free) {
        ps3_fna_free(*(void**)pParams);
        return 0;
    }
    if (pFn == (void*)ps3_fna3d_call) {
        const char* operation = (const char*)pImplMap->importName;
        int bytes = ps3_fna3d_call(operation, (const unsigned*)pParams, (unsigned*)pReturnValue);
        if (bytes < 0) {
            log_f(0, "[PSGL] FNA3D operation unavailable: %s.\n", operation);
            exit(4);
        }
        return bytes;
    }
    if (pFn == (void*)ps3_open_display) {
        *(I32*)pReturnValue = ps3_open_display();
        return 4;
    }
    if (pFn == (void*)ps3_close_display) {
        ps3_close_display();
        return 0;
    }
    if (pFn == (void*)steam_host_call) {
        static char reply[64];
        const char* operation = (const char*)pImplMap->importName;
        const int restart = !strcmp(operation, "RestartAppIfNecessary");
        const int ok = steam_host_call(operation, restart ? *(U32*)pParams : 0, reply, sizeof(reply));
        if (!ok || !strcmp(reply, "ERROR")) {
            log_f(0, "[Steamworks] Offline facade unavailable for %s. Startup stopped.\n", operation);
            exit(3);
        }
        if (!strcmp(operation, "ISteamApps_GetCurrentGameLanguage")) {
            *(void**)pReturnValue = reply;
            return sizeof(void*);
        }
        if (!strcmp(operation, "SteamClient_")) {
            static char clientAvailable;
            *(void**)pReturnValue = !strcmp(reply, "1") ? &clientAvailable : NULL;
            return sizeof(void*);
        }
        if (!strcmp(operation, "RunCallbacks")) return 0;
        if (!strcmp(operation, "ISteamUserStats_RequestGlobalStats") && !strcmp(reply, "0")) {
            memset(pReturnValue, 0, sizeof(U64));
            return sizeof(U64);
        }
        if (strcmp(reply, "0") && strcmp(reply, "1")) exit(3);
        *(U32*)pReturnValue = !strcmp(reply, "1");
        log_f(0, "[Steamworks] %s returned %s from the offline facade.\n", operation, reply);
        return 4;
    }
    $invoke
"@)
[IO.File]::WriteAllText("$dir\PInvoke.c", $pinvoke)
& "$($sdk.SdkRoot)\host-win32\ppu\bin\ppu-lv2-gcc.exe" -std=gnu99 "-I$prepared" -c "$dir\PInvoke.c" -o "$dir\PInvoke.o"
if ($LASTEXITCODE) { throw 'Trace binding build failed' }
$jitSources = 'out/celeste-dna-corelib/jit'
$jitDir = (New-Item -ItemType Directory -Force (Join-Path $root $jitSources)).FullName
foreach ($name in 'JIT','JIT_Execute','JIT_OpCodes') {
    $extension = if ($name -eq 'JIT_OpCodes') { 'h' } else { 'c' }
    $sourceText = [IO.File]::ReadAllText("$prepared\$name.$extension").Replace([string][char]13, '')
    [IO.File]::WriteAllText("$jitDir\$name.$extension", $sourceText)
}
& git -C $root apply "--directory=$jitSources" "$root\patches\dna\ldvirtftn.patch"
if ($LASTEXITCODE) { throw 'Could not apply the virtual delegate opcode patch' }
Add-Content -LiteralPath "$jitDir\JIT_OpCodes.h" -Value '#define JIT_CONV_CHECKED_NATIVE 0x165'
Add-Content -LiteralPath "$jitDir\JIT_OpCodes.h" -Value '#define JIT_NEG_F32 0x166','#define JIT_NEG_F64 0x167'
# The JIT operand stream stores native U64 values, unlike the on-disk CIL stream.
$jitPath = "$jitDir\JIT.c"
$jit = [IO.File]::ReadAllText($jitPath)
$jit = $jit -replace '(?s)(case CIL_NOT:\s*pTypeA = PopStackType\(\);\s*)if \(pTypeA->stackType == EVALSTACK_INT32\)', @'
$1if (op == CIL_NEG && (pTypeA->stackType == EVALSTACK_F32 || pTypeA->stackType == EVALSTACK_F64)) {
                    PushOp(pTypeA->stackType == EVALSTACK_F32 ? JIT_NEG_F32 : JIT_NEG_F64);
                    PushStackType(pTypeA);
                } else if (pTypeA->stackType == EVALSTACK_INT32)
'@
$jit = $jit.Replace('case CIL_STIND_REF:', @'
case 0x56: // stind.r4
                PopStackTypeMulti(2);
                PushOp(JIT_STOREINDIRECT_U32);
                break;

            case CIL_STIND_REF:
'@)
$pattern = '(?s)case CIL_LDC_I8:.*?case CIL_LDC_R4:'
$integer = @"
case CIL_LDC_I8:
                PushOp(JIT_LOAD_I64);
                u32Value = GetUnalignedU32(pCIL, &cilOfs);
                u32Value2 = GetUnalignedU32(pCIL, &cilOfs);
                PushU32(u32Value2);
                PushU32(u32Value);
                PushStackType(types[TYPE_SYSTEM_INT64]);
                break;

            case CIL_LDC_R4:
"@
if ($jit -notmatch $pattern) { throw 'Unexpected CIL integer literal loader' }
$jit = $jit -replace $pattern, $integer
$pattern = '(?s)case CIL_LDC_R8:.*?case CIL_LDARG_0:'
$double = @"
case CIL_LDC_R8:
                u32Value = GetUnalignedU32(pCIL, &cilOfs);
                u32Value2 = GetUnalignedU32(pCIL, &cilOfs);
                PushStackType(types[TYPE_SYSTEM_DOUBLE]);
                PushOp(JIT_LOAD_F64);
                PushU32(u32Value2);
                PushU32(u32Value);
                break;

            case CIL_LDARG_0:
"@
if ($jit -notmatch $pattern) { throw 'Unexpected CIL double literal loader' }
$jit = $jit -replace $pattern, $double
$sizeof = @"
case 0x1c: // sizeof
                {
                    U32 token = GetUnalignedU32(pCIL, &cilOfs);
                    tMD_TypeDef *type = MetaData_GetTypeDefFromDefRefOrSpec(
                        pMetaData, token, pMethodDef->pParentType->ppClassTypeArgs, pMethodDef->ppMethodTypeArgs);
                    MetaData_Fill_TypeDef(type, NULL, NULL);
                    PushOpParam(JIT_LOAD_I32, type->isValueType ? type->arrayElementSize : sizeof(void*));
                    PushStackType(types[TYPE_SYSTEM_INT32]);
                }
                break;

            case CILX_READONLY:
"@
$jit = $jit.Replace('case CILX_READONLY:', $sizeof)
$jit = $jit.Replace('#define PushStackType(type) PushStackType_(&typeStack, type);',
    '#define PushStackType(type) do { tMD_TypeDef* stackType = (type); if (stackType == NULL) Crash("Missing evaluation stack type in %s for CIL opcode 0x%02x at byte %u", Sys_GetMethodDesc(pMethodDef), op, cilOfs); PushStackType_(&typeStack, stackType); } while (0);')
$binaryArith = '(cilBinaryArithOp:\s+pTypeB = PopStackType\(\);\s+pTypeA = PopStackType\(\);\s*)if \('
$pointerArith = '$1' + @"
if ((op == CIL_ADD || op == CIL_SUB) &&
                    pTypeA->stackType == EVALSTACK_PTR && pTypeB->stackSize == sizeof(void*) &&
                    (pTypeB->stackType == EVALSTACK_INT32 || pTypeB->stackType == EVALSTACK_INTNATIVE)) {
                    PushOp(JIT_ADD_I32I32 + (op - CIL_ADD));
                    PushStackType(pTypeA);
                } else if (op == CIL_ADD && pTypeB->stackType == EVALSTACK_PTR &&
                    (pTypeA->stackType == EVALSTACK_INT32 || pTypeA->stackType == EVALSTACK_INTNATIVE)) {
                    PushOp(JIT_ADD_I32I32);
                    PushStackType(pTypeB);
                } else if (
"@
$jit = $jit -replace $binaryArith, $pointerArith
$jit = $jit -replace 'JIT_BOX_TYPEID \+ pStackType->stackType', 'JIT_BOX_TYPEID + (pStackType->stackType == EVALSTACK_PTR ? EVALSTACK_INT32 : pStackType->stackType)'
$jit = $jit.Replace('pJITted = (genCombinedOpcodes)?TMALLOC(tJITted):TMALLOCFOREVER(tJITted);',
    'pJITted = (genCombinedOpcodes)?TMALLOC(tJITted):TMALLOCFOREVER(tJITted); memset(pJITted, 0, sizeof(*pJITted));')
$jit = $jit.Replace('case CIL_CONV_I4:', @"
            case 0xd4: // conv.ovf.i
                pStackType = PopStackType();
                PushOpParam(JIT_CONV_CHECKED_NATIVE, pStackType->stackType);
                PushStackType(types[TYPE_SYSTEM_INTPTR]);
                break;

            case CIL_CONV_I4:
"@)
$fieldOwner = '// Pop the object/valuetype on which to load the field.'
$resolveFieldOwner = @"
                    if (pFieldDef->pType == NULL) {
                        tMD_TypeDef* owner = MetaData_GetTypeDefFromFieldDef(pFieldDef);
                        MetaData_Fill_TypeDef(owner, NULL, NULL);
                    }
                    $fieldOwner
"@
$jit = $jit.Replace($fieldOwner, $resolveFieldOwner)
$executorPath = "$jitDir\JIT_Execute.c"
$executor = [IO.File]::ReadAllText($executorPath)
$executor = $executor.Replace('GET_LABELS_DYNAMIC(JIT_NEG_I32, 0);', "GET_LABELS(JIT_NEG_F32);`nGET_LABELS(JIT_NEG_F64);`nGET_LABELS_DYNAMIC(JIT_NEG_I32, 0);")
$executor = $executor.Replace('JIT_NEG_I32_start:', @'
JIT_NEG_F32_start:
    OPCODE_USE(JIT_NEG_F32);
    UNARY_OP(float, -);
JIT_NEG_F32_end:
    GO_NEXT();
JIT_NEG_F64_start:
    OPCODE_USE(JIT_NEG_F64);
    UNARY_OP(double, -);
JIT_NEG_F64_end:
    GO_NEXT();
JIT_NEG_I32_start:
'@)
$executor = $executor.Replace('GET_LABELS_DYNAMIC(JIT_CONV_I32_I32, 4);',
    "GET_LABELS(JIT_CONV_CHECKED_NATIVE);`n`t`tGET_LABELS_DYNAMIC(JIT_CONV_I32_I32, 4);")
$executor = $executor.Replace('JIT_CONV_U32_U32_start:', @'
JIT_CONV_CHECKED_NATIVE_start:
    OPCODE_USE(JIT_CONV_CHECKED_NATIVE);
    {
        U32 source = GET_OP();
        I32 result;
        if (source == EVALSTACK_INT64) {
            I64 value = (I64)POP_U64();
            if (value < (-2147483647LL - 1) || value > 2147483647LL)
                THROW(types[TYPE_SYSTEM_OVERFLOWEXCEPTION]);
            result = (I32)value;
        } else if (source == EVALSTACK_F32 || source == EVALSTACK_F64) {
            double value;
            if (source == EVALSTACK_F32) value = POP_FLOAT();
            else value = POP_DOUBLE();
            if (!(value > -2147483649.0 && value < 2147483648.0))
                THROW(types[TYPE_SYSTEM_OVERFLOWEXCEPTION]);
            result = (I32)value;
        } else if (source == EVALSTACK_INT32 || source == EVALSTACK_INTNATIVE || source == EVALSTACK_PTR) {
            result = (I32)POP_U32();
        } else {
            Crash("Unsupported conv.ovf.i source %u", source);
        }
        PUSH_U32(result);
    }
JIT_CONV_CHECKED_NATIVE_end:
    GO_NEXT();

JIT_CONV_U32_U32_start:
'@)
$executor = '#include "Generics.h"' + [Environment]::NewLine + $executor
$executor = $executor.Replace('GET_LABELS(JIT_BGE_I64I64);', @'
GET_LABELS(JIT_BGE_I64I64);
        GET_LABELS(JIT_BGE_UN_I64I64);
'@)
$executor = $executor.Replace('JIT_BGE_I64I64_start:', @'
JIT_BGE_UN_I64I64_start:
    OPCODE_USE(JIT_BGE_UN_I64I64);
    {
        U64 left, right;
        POP_U64_U64(left, right);
        U32 target = GET_OP();
        if (left >= right) pCurOp = pOps + target;
    }
JIT_BGE_UN_I64I64_end:
    GO_NEXT_CHECK();

JIT_BGE_I64I64_start:
'@)
$virtualTarget = 'pCallMethod = pThisType->pVTable[pCallMethod->vTableOfs];'
$executor = $executor.Replace('pThisType = Heap_GetType(heapPtr);', @'
{
                extern tMD_TypeDef *Diagnostic_HeapObjectType(HEAP_PTR);
                pThisType = Diagnostic_HeapObjectType(heapPtr);
                if (!pThisType) {
                    tMethodState *frame = pCurrentMethodState;
                    log_f(0, "[CIL] Invalid receiver %p for %s at word %u\n",
                        heapPtr, Sys_GetMethodDesc(pCallMethod), (U32)(pCurOp - pOps));
                    for (U32 depth = 0; frame && depth < 8; ++depth, frame = frame->pCaller)
                        log_f(0, "[CIL] Caller %u: %s\n", depth, Sys_GetMethodDesc(frame->pMethod));
                    Crash("Invalid managed receiver");
                }
            }
'@)
if (!$executor.Contains($virtualTarget)) { throw 'Unexpected virtual call dispatch' }
$executor = $executor.Replace($virtualTarget, @'
if (pCallMethod->vTableOfs >= pThisType->numVirtualMethods)
                    Crash("Virtual slot %u out of range on %s.%s for %s.%s from %s",
                        pCallMethod->vTableOfs, pThisType->nameSpace, pThisType->name,
                        pCallMethod->pParentType->name, pCallMethod->name,
                        Sys_GetMethodDesc(pCurrentMethodState->pMethod));
tMD_MethodDef *target = pThisType->pVTable[pCallMethod->vTableOfs];
                if (target->isGenericDefinition && pCallMethod->ppMethodTypeArgs != NULL) {
                    SIG signature = MetaData_GetBlob(target->signature, NULL);
                    MetaData_DecodeSigEntry(&signature);
                    U32 count = MetaData_DecodeSigEntry(&signature);
                    target = Generics_GetMethodDefFromCoreMethod(target, target->pParentType,
                        count, pCallMethod->ppMethodTypeArgs);
                }
                pCallMethod = target;
'@)
$executor = $executor.Replace('Assert(vIndex != 0xffffffff);', @'
if (vIndex >= pThisType->numVirtualMethods)
                Crash("Interface slot %u out of range on %s.%s for %s.%s from %s",
                    vIndex, pThisType->nameSpace, pThisType->name, pInterface->name, pCallMethod->name,
                    Sys_GetMethodDesc(pCurrentMethodState->pMethod));
'@)
# The checked F64 handler copies raw 64-bit values and preserves type initialization.
$staticLoad = 'PushOp(JIT_LOADSTATICFIELD_CHECKTYPEINIT_TYPEID + pStackType->stackType);'
if (!$jit.Contains($staticLoad)) { throw 'Unexpected checked static load dispatch' }
$jit = $jit.Replace($staticLoad, 'PushOp(pStackType->stackType == EVALSTACK_INT64 ? JIT_LOADSTATICFIELD_CHECKTYPEINIT_F64 : JIT_LOADSTATICFIELD_CHECKTYPEINIT_TYPEID + pStackType->stackType);')
$localLayout = '(?m)^(\s*)MetaData_Fill_TypeDef\(pTypeDef, NULL, NULL\);(?=\s*pLocals\[i\].pTypeDef)'
if ($jit -notmatch $localLayout) { throw 'Unexpected CIL local layout calculation' }
$jit = $jit -replace $localLayout, @'
$1
if (pTypeDef == NULL) {
    Crash("Cannot resolve local %u in %s", i, Sys_GetMethodDesc(pMethodDef));
}
MetaData_Fill_TypeDef(pTypeDef, NULL, NULL);
'@
[IO.File]::WriteAllText($jitPath, $jit)
$executor = $executor.Replace('GET_LABELS(JIT_LOADSTATICFIELD_CHECKTYPEINIT_F64);',
    'GET_LABELS(JIT_LOADSTATICFIELD_CHECKTYPEINIT_F64); GET_LABELS(JIT_LOADSTATICFIELD_CHECKTYPEINIT_INT64);')
$executor = $executor.Replace('JIT_LOADSTATICFIELD_CHECKTYPEINIT_F64_start:', @"
JIT_LOADSTATICFIELD_CHECKTYPEINIT_INT64_start:
    op = JIT_LOADSTATICFIELD_CHECKTYPEINIT_INT64;
    goto loadStaticFieldStart;
JIT_LOADSTATICFIELD_CHECKTYPEINIT_F64_start:
"@)
$executor = $executor.Replace('op == JIT_LOADSTATICFIELD_CHECKTYPEINIT_F64)', 'op == JIT_LOADSTATICFIELD_CHECKTYPEINIT_F64 || op == JIT_LOADSTATICFIELD_CHECKTYPEINIT_INT64)')
$executor = $executor.Replace('JIT_LOADSTATICFIELD_CHECKTYPEINIT_F64_end:', "JIT_LOADSTATICFIELD_CHECKTYPEINIT_INT64_end:" + [Environment]::NewLine + 'JIT_LOADSTATICFIELD_CHECKTYPEINIT_F64_end:')
$byValueField = '(?s)pCurrentMethodState->stackOfs -= u32Value;\s*//pMem = pEvalStack.*?PUSH_VALUETYPE\(pMem, pFieldDef->memSize, pFieldDef->memSize\);'
$fieldLoad = @"
pCurEvalStack -= u32Value;
        pMem = pCurEvalStack + pFieldDef->memOffset;
        u32Value = pFieldDef->pType->stackSize;
        memmove(pCurEvalStack, pMem, pFieldDef->memSize);
        if (u32Value > pFieldDef->memSize) {
            memset(pCurEvalStack + pFieldDef->memSize, 0, u32Value - pFieldDef->memSize);
        }
        pCurEvalStack += u32Value;
"@
if ($executor -notmatch $byValueField) { throw 'Unexpected interpreter field load' }
$executor = $executor -replace $byValueField, $fieldLoad
$storeWord = '(?s)(OPCODE_USE\(JIT_STOREFIELD_INT32\);.*?heapPtr = POP_O\(\);)'
$executor = $executor -replace $storeWord, '$1
        if ((size_t)heapPtr < 0x10000) Crash("Invalid field receiver %p for %s in %s at word %u", heapPtr, pFieldDef->name, Sys_GetMethodDesc(pCurrentMethodState->pMethod), (U32)(pCurOp - pOps));'
$executor = $executor.Replace('if (pCurrentMethodState->pCaller == NULL) {',
    'if (pCurrentMethodState->pCaller == NULL) { log_f(0, "[CIL] Root return: %s\n", Sys_GetMethodDesc(pCurrentMethodState->pMethod));')
$next = '#define GO_NEXT() goto **(void**)(pCurOp++)'
$checkedNext = @"
#define GO_NEXT() do { if (pCurEvalStack < pCurrentMethodState->pEvalStack || (U32)(pCurEvalStack - pCurrentMethodState->pEvalStack) > pJIT->maxStack) { Crash("Evaluation stack escaped in %s at word %u: %d bytes (max %u)", Sys_GetMethodDesc(pCurrentMethodState->pMethod), (U32)(pCurOp - pOps), (I32)(pCurEvalStack - pCurrentMethodState->pEvalStack), pJIT->maxStack); } goto **(void**)(pCurOp++); } while (0)
"@
if (!$executor.Contains($next)) { throw 'Unexpected PPU dispatcher' }
$executor = $executor.Replace($next, $checkedNext)
$executor = $executor -replace '(OPCODE_USE\(JIT_SUB_F32F32\);\s*)BINARY_OP\(double, double, double, -\);', '$1BINARY_OP(float, float, float, -);'
$executor = $executor.Replace('pCatchMethodState->pMethod->pJITted->', 'pCatchMethodState->pJIT->')
$executor = $executor.Replace('i<pCurrentMethodState->pMethod->pJITted->numExceptionHandlers', 'i<pCurrentMethodState->pJIT->numExceptionHandlers')
$executor = $executor.Replace('&pCurrentMethodState->pMethod->pJITted->pExceptionHeaders[i]', '&pCurrentMethodState->pJIT->pExceptionHeaders[i]')
$executor = $executor.Replace('pCurrentMethodState = pPrevState;', 'pCurrentMethodState = pThread->pCurrentMethodState = pPrevState;')
$executor = $executor.Replace('pExType = Heap_GetType(heapPtr);',
    'pExType = Heap_GetType(heapPtr); log_f(0, "[CIL] %s thrown in %s at word %u\n", pExType->name, Sys_GetMethodDesc(pCurrentMethodState->pMethod), (U32)(pCurOp - pOps));')
$leaveStart = $executor.IndexOf('JIT_LEAVE_start:')
$leaveEnd = $executor.IndexOf('JIT_LEAVE_end:', $leaveStart)
$leaveBody = $executor.Substring($leaveStart, $leaveEnd - $leaveStart)
$leaveBody = $leaveBody.Replace('pCurrentMethodState->ipOffset - 1', '(U32)(pCurOp - pOps - 1)')
$executor = $executor.Substring(0, $leaveStart) + $leaveBody + $executor.Substring($leaveEnd)
$executor = $executor.Replace('pCurOp = pCurrentMethodState->pOpEndFinally;',
    'pCurOp = pCurrentMethodState->pOpEndFinally; if (pCurOp < pOps) Crash("Invalid finally target in %s", Sys_GetMethodDesc(pCurrentMethodState->pMethod));')
foreach ($load in 'I8','U8','I16','U16') {
    $width = if ($load.EndsWith('16')) { 'U16' } else { 'U8' }
    $instruction = '(?s)(JIT_LOAD_ELEMENT_' + $load + '_start:.*?\{\s*)U32 value, idx'
    $executor = $executor -replace $instruction, ('$1' + $width + ' value; U32 idx')
}
$start = $executor.IndexOf('JIT_STORE_ELEMENT_32_start:')
$end = $executor.IndexOf('JIT_STORE_ELEMENT_32_end:', $start)
$store32 = $executor.Substring($start, $end - $start)
$store32 = $store32.Replace('SystemArray_StoreElement(heapPtr, idx, (PTR)&value);', @"
U32 width = Heap_GetType(heapPtr)->pArrayElementType->arrayElementSize;
        SystemArray_StoreElement(heapPtr, idx, (PTR)&value + sizeof(value) - width);
"@)
$executor = $executor.Substring(0, $start) + $store32 + $executor.Substring($end)
$genericLoad = 'SystemArray_LoadElement(heapPtr, idx, pCurEvalStack);'
$executor = $executor.Replace($genericLoad, @'
tMD_TypeDef *element = Heap_GetType(heapPtr)->pArrayElementType;
        if (element->stackType == EVALSTACK_INT32 && element->arrayElementSize < sizeof(U32)) {
            PTR address = SystemArray_LoadElementAddress(heapPtr, idx);
            U32 value;
            if (element->arrayElementSize == 1)
                value = element == types[TYPE_SYSTEM_SBYTE] ? (U32)*(I8*)address : *(U8*)address;
            else
                value = element == types[TYPE_SYSTEM_INT16] ? (U32)*(I16*)address : *(U16*)address;
            memcpy(pCurEvalStack, &value, sizeof(value));
        } else {
            SystemArray_LoadElement(heapPtr, idx, pCurEvalStack);
        }
'@)
$executor = $executor.Replace('SystemArray_StoreElement(heapPtr, idx, pMem);', @'
tMD_TypeDef *element = Heap_GetType(heapPtr)->pArrayElementType;
        if (element->stackType == EVALSTACK_INT32 && element->arrayElementSize < sizeof(U32))
            pMem += sizeof(U32) - element->arrayElementSize;
        SystemArray_StoreElement(heapPtr, idx, pMem);
'@)
[IO.File]::WriteAllText($executorPath, $executor)
foreach ($name in 'JIT','JIT_Execute') {
    & "$($sdk.SdkRoot)\host-win32\ppu\bin\ppu-lv2-gcc.exe" -g -std=gnu99 -fno-strict-aliasing "-I$prepared" -include "$jitDir\JIT_OpCodes.h" -c "$jitDir\$name.c" -o "$jitDir\$name.o"
    if ($LASTEXITCODE) { throw "Could not compile $name" }
}

$helpers = [IO.File]::ReadAllText("$prepared\System.Runtime.CompilerServices.RuntimeHelpers.c")
$copy = 'memcpy(pElements, pRawData, pArrayTypeDef->pArrayElementType->arrayElementSize * arrayLength);'
if (!$helpers.Contains($copy)) { throw 'Unexpected RuntimeHelpers.InitializeArray source' }
$endianCopy = @'
    tMD_TypeDef *element = pArrayTypeDef->pArrayElementType;
    const U32 width = element->arrayElementSize;
    if (element == types[TYPE_SYSTEM_CHAR] || element == types[TYPE_SYSTEM_INT16] ||
        element == types[TYPE_SYSTEM_UINT16] || element == types[TYPE_SYSTEM_INT32] ||
        element == types[TYPE_SYSTEM_UINT32] || element == types[TYPE_SYSTEM_SINGLE] ||
        element == types[TYPE_SYSTEM_INT64] || element == types[TYPE_SYSTEM_UINT64] ||
        element == types[TYPE_SYSTEM_DOUBLE]) {
        for (U32 i = 0; i < arrayLength; ++i) {
            for (U32 b = 0; b < width; ++b) {
                pElements[i * width + b] = pRawData[i * width + (width - 1 - b)];
            }
        }
    } else {
        memcpy(pElements, pRawData, width * arrayLength);
    }
'@
[IO.File]::WriteAllText("$dir\RuntimeHelpers.c", $helpers.Replace($copy, $endianCopy))
& "$($sdk.SdkRoot)\host-win32\ppu\bin\ppu-lv2-gcc.exe" -std=gnu99 "-I$prepared" -c "$dir\RuntimeHelpers.c" -o "$dir\RuntimeHelpers.o"
if ($LASTEXITCODE) { throw 'Primitive array decoding build failed' }

$runtimeType = [IO.File]::ReadAllText("$prepared\System.Type.c")
$typeMethod = @"
tAsyncCall* System_Type_IsAssignableFrom(PTR pThis, PTR pParams, PTR pReturnValue) {
    const tRuntimeType* target = (const tRuntimeType*)pThis;
    const tRuntimeType* source = *(tRuntimeType**)pParams;
    *(U32*)pReturnValue = source != NULL && Type_IsAssignableFrom(target->pTypeDef, source->pTypeDef);
    return NULL;
}
"@
[IO.File]::WriteAllText("$dir\System.Type.c", $runtimeType + [Environment]::NewLine + $typeMethod)
$icalls = [IO.File]::ReadAllText("$prepared\InternalCall.c")
$valueTypeNative = [IO.File]::ReadAllText("$prepared\System.ValueType.c")
$valueTypeNative = 'extern HEAP_PTR* Diagnostic_SwapNativeRoot(HEAP_PTR*);' + [Environment]::NewLine + $valueTypeNative
$valueTypeNative = $valueTypeNative.Replace('retOfs = 0;', 'HEAP_PTR* previousRoot = Diagnostic_SwapNativeRoot(&ret); retOfs = 0;')
$valueTypeNative = $valueTypeNative.Replace('*(HEAP_PTR*)pReturnValue = ret;',
    '*(HEAP_PTR*)pReturnValue = ret; Diagnostic_SwapNativeRoot(previousRoot);')
[IO.File]::WriteAllText("$dir\DiagnosticValueType.c", $valueTypeNative)
$icalls = '#include "DiagnosticValueType.c"' + [Environment]::NewLine + $icalls
$icalls = $icalls.Replace('fnInternalCall InternalCall_Map(tMD_MethodDef *pMethod) {', @'
static tAsyncCall* Diagnostic_CompareExchangeReference(PTR self, PTR parameters, PTR result) {
    U32* location = *(U32**)parameters;
    const U32 value = ((U32*)parameters)[1];
    const U32 comparand = ((U32*)parameters)[2];
    *(U32*)result = __sync_val_compare_and_swap(location, comparand, value);
    return NULL;
}

fnInternalCall InternalCall_Map(tMD_MethodDef *pMethod) {
    if (pMethod->ppMethodTypeArgs && !strcmp(pMethod->name, "CompareExchange") &&
        !strcmp(pMethod->pParentType->name, "Interlocked") &&
        !strcmp(pMethod->pParentType->nameSpace, "System.Threading"))
        return Diagnostic_CompareExchangeReference;
'@)
$arrayNative = [IO.File]::ReadAllText("$prepared\System.Array.c")
$arrayNative = $arrayNative.Replace(
    'memcpy(pDst->elements + dstIndex * elementSize, pSrc->elements + srcIndex * elementSize, length * elementSize);',
    'memmove(pDst->elements + dstIndex * elementSize, pSrc->elements + srcIndex * elementSize, length * elementSize);')
$arrayNative = $arrayNative.Replace('memcpy(boxedValue, pElement, elementSize);', @'
if (pElementType->stackType == EVALSTACK_INT32 && elementSize < sizeof(U32)) {
                U32 value;
                if (elementSize == 1)
                    value = pElementType == types[TYPE_SYSTEM_SBYTE] ? (U32)*(I8*)pElement : *(U8*)pElement;
                else
                    value = pElementType == types[TYPE_SYSTEM_INT16] ? (U32)*(I16*)pElement : *(U16*)pElement;
                memcpy(boxedValue, &value, sizeof(value));
            } else {
                memcpy(boxedValue, pElement, elementSize);
            }
'@)
$arrayNative = $arrayNative.Replace('memcpy(pElement, obj, elementSize);', @'
if (pElementType->stackType == EVALSTACK_INT32 && elementSize < sizeof(U32))
                memcpy(pElement, obj + sizeof(U32) - elementSize, elementSize);
            else
                memcpy(pElement, obj, elementSize);
'@)
[IO.File]::WriteAllText("$dir\DiagnosticArray.c", $arrayNative)
$icalls = '#include "DiagnosticArray.c"' + [Environment]::NewLine + $icalls
$icalls = $icalls.Replace('static tInternalCall internalCalls[] = {', @'
#include <unistd.h>
#include <sys/random_number.h>
#include <sys/sys_time.h>
#include "FileEntries.c"
#include "AtlasTexture.c"
static tAsyncCall* Diagnostic_SpinWait(PTR self, PTR parameters, PTR result) {
    I32 iterations = *(I32*)parameters;
    for (I32 index = 0; index < iterations; ++index)
        __asm__ volatile("nop" ::: "memory");
    return NULL;
}
static tAsyncCall* Diagnostic_Guid_FillRandomBytes(PTR self, PTR parameters, PTR result) {
    HEAP_PTR bytes = *(HEAP_PTR*)parameters;
    *(I32*)result = sys_get_random_number(SystemArray_GetElements(bytes), SystemArray_GetLength(bytes));
    return NULL;
}
static tAsyncCall* Diagnostic_Stopwatch_Timestamp(PTR self, PTR parameters, PTR result) {
    I64 ticks = (I64)sys_time_get_system_time() * 10; // Microseconds to Mono's 100 ns ticks.
    memcpy(result, &ticks, sizeof(ticks));
    return NULL;
}
static tAsyncCall* Diagnostic_FileStream_Seek(PTR self, PTR parameters, PTR result) {
    I64 offset;
    memcpy(&offset, parameters + 4, sizeof(offset));
    off_t nativeOffset = (off_t)offset;
    I64 position = -1;
    if ((I64)nativeOffset == offset)
        position = lseek(*(I32*)parameters, nativeOffset, *(I32*)(parameters + 12));
    memcpy(result, &position, sizeof(position));
    return NULL;
}
static tInternalCall internalCalls[] = {
    {"System.Threading", "Thread", "SpinWait", Diagnostic_SpinWait, TYPE_SYSTEM_VOID, 1, {TYPE_SYSTEM_INT32}},
    {"System", "Guid", "FillRandomBytes", Diagnostic_Guid_FillRandomBytes, TYPE_SYSTEM_INT32, 1, {TYPE_SYSTEM_ARRAY_BYTE}},
    {"Platform", "AtlasTexture", "Decode", Diagnostic_DecodeAtlas, TYPE_SYSTEM_ARRAY_BYTE, 3, {TYPE_SYSTEM_STRING, TYPE_SYSTEM_INTPTR, TYPE_SYSTEM_INTPTR}},
    {"Platform", "AtlasTexture", "Describe", Diagnostic_DescribeAtlas, TYPE_SYSTEM_BOOLEAN, 3, {TYPE_SYSTEM_STRING, TYPE_SYSTEM_INTPTR, TYPE_SYSTEM_INTPTR}},
    {"System.IO", "FileInternal", "GetFileSystemEntries", Diagnostic_FileEntries, TYPE_SYSTEM_ARRAY_STRING, 5, {TYPE_SYSTEM_STRING, TYPE_SYSTEM_STRING, TYPE_SYSTEM_IO_FILESYSTEMATTRIBUTES, TYPE_SYSTEM_IO_FILESYSTEMATTRIBUTES, TYPE_SYSTEM_INTPTR}},
    {"System.Diagnostics", "Stopwatch", "GetTimestamp", Diagnostic_Stopwatch_Timestamp, TYPE_SYSTEM_INT64, 0},
    {"System.IO", "FileStream", "SeekNative", Diagnostic_FileStream_Seek, TYPE_SYSTEM_INT64, 3, {TYPE_SYSTEM_INTPTR, TYPE_SYSTEM_INT64, TYPE_SYSTEM_INT32}},
'@)
$icalls = $icalls.Replace('static tInternalCall internalCalls[]', 'extern tAsyncCall* System_Type_IsAssignableFrom(PTR, PTR, PTR);' + [Environment]::NewLine + 'static tInternalCall internalCalls[]')
$icallAnchor = '{NULL, NULL,   "get_IsValueType"'
if (!$icalls.Contains($icallAnchor)) { throw 'Unexpected native Type registration' }
$methodEntry = '{NULL, NULL, "IsAssignableFrom", System_Type_IsAssignableFrom, TYPE_SYSTEM_BOOLEAN, 1, {TYPE_SYSTEM_TYPE}},'
$icalls = $icalls.Replace($icallAnchor, $methodEntry + [Environment]::NewLine + $icallAnchor)
$decl = 'static tInternalCall internalCalls[]'
$icalls = $icalls.Replace($decl, 'extern tAsyncCall* Diagnostic_Assembly_GetEntryLocation(PTR, PTR, PTR);' + [Environment]::NewLine + 'extern tAsyncCall* Diagnostic_Assembly_GetEntryTypes(PTR, PTR, PTR);' + [Environment]::NewLine + $decl)
$record = '{NULL, "Type", "GetTypeFromHandle"'
$icalls = $icalls.Replace($record, '{"System.Reflection", "Assembly", "GetEntryLocation", Diagnostic_Assembly_GetEntryLocation, TYPE_SYSTEM_STRING, 0},' + [Environment]::NewLine + '{NULL, NULL, "GetEntryTypes", Diagnostic_Assembly_GetEntryTypes, TYPE_SYSTEM_ARRAY_TYPE, 0},' + [Environment]::NewLine + ($record.Replace('{NULL,', '{"System",')))
$pinDeclaration = 'static tInternalCall internalCalls[]'
$pinArray = @"
tAsyncCall* Diagnostic_GCHandle_GetPinnedArrayAddress(PTR self, PTR parameters, PTR result) {
    HEAP_PTR array = *(HEAP_PTR*)parameters;
    if (array == NULL) Crash("GetPinnedArrayAddress received a null array");
    if (!TYPE_ISARRAY(Heap_GetType(array))) { *(PTR*)result = NULL; return NULL; }
    *(PTR*)result = SystemArray_GetElements(array);
    log_f(0, "[CIL] Pin array %p, length %u, elements %p\n", array, SystemArray_GetLength(array), *(PTR*)result);
    return NULL;
}
$pinDeclaration
"@
$icalls = $icalls.Replace($pinDeclaration, $pinArray)
$pinEntry = '{"System.Runtime.InteropServices", "GCHandle", "GetPinnedArrayAddress", Diagnostic_GCHandle_GetPinnedArrayAddress, TYPE_SYSTEM_INTPTR, 1, {TYPE_SYSTEM_OBJECT}},'
$icalls = $icalls.Replace('{"System.Reflection", "Assembly", "GetEntryLocation"', $pinEntry + [Environment]::NewLine + '{"System.Reflection", "Assembly", "GetEntryLocation"')
$reflectionNative = [IO.File]::ReadAllText("$root\patches\dna\Reflection.c")
$icalls = $icalls.Replace($pinDeclaration, $reflectionNative + [Environment]::NewLine + $pinDeclaration)
$icalls = $icalls.Replace('static tInternalCall internalCalls[] = {', 'static tInternalCall internalCalls[] = {' + [Environment]::NewLine + 'DIAGNOSTIC_REFLECTION_CALLS')
$icalls = $icalls.Replace('static tInternalCall internalCalls[] = {', @"
extern tAsyncCall* DiagnosticString_ReplaceCharacter(PTR, PTR, PTR);
static tInternalCall internalCalls[] = {
    {"System", "String", "Replace", DiagnosticString_ReplaceCharacter, TYPE_SYSTEM_STRING, 2, {TYPE_SYSTEM_CHAR, TYPE_SYSTEM_CHAR}},
"@)
[IO.File]::WriteAllText("$dir\InternalCall.c", $icalls)
Copy-Item "$root\patches\dna\FileEntries.c" "$dir\FileEntries.c" -Force
Copy-Item "$root\patches\dna\AtlasTexture.c" "$dir\AtlasTexture.c" -Force
$cli = [IO.File]::ReadAllText("$prepared\CLIFile.c")
$cliAnchor = 'I32 CLIFile_Execute(tCLIFile *pThis, int argc, char **argp) {'
$assemblyNative = @"
static tCLIFile* entryFile;

tAsyncCall* Diagnostic_Assembly_GetEntryLocation(PTR pThis, PTR pParams, PTR pResult) {
    *(HEAP_PTR*)pResult = SystemString_FromCharPtrASCII(entryFile->pFileName);
    return NULL;
}

tAsyncCall* Diagnostic_Assembly_GetEntryTypes(PTR pThis, PTR pParams, PTR pResult) {
    tMetaData* metadata = entryFile->pMetaData;
    U32 rows = metadata->tables.numRows[MD_TABLE_TYPEDEF];
    HEAP_PTR result = SystemArray_NewVector(types[TYPE_SYSTEM_ARRAY_TYPE], rows > 0 ? rows - 1 : 0);
    Heap_MakeUndeletable(result);
    for (U32 row = 2; row <= rows; ++row) {
        tMD_TypeDef* definition = MetaData_GetTableRow(metadata, MAKE_TABLE_INDEX(MD_TABLE_TYPEDEF, row));
        HEAP_PTR type = Type_GetTypeObject(definition);
        SystemArray_StoreElement(result, row - 2, (PTR)&type);
    }
    *(HEAP_PTR*)pResult = result;
    Heap_MakeDeletable(result);
    return NULL;
}

$cliAnchor
"@
$cli = $cli.Replace($cliAnchor, $assemblyNative)
$cli = $cli.Replace('int i;' + [Environment]::NewLine + [Environment]::NewLine + '   // Create a string array', 'int i;' + [Environment]::NewLine + '    entryFile = pThis;' + [Environment]::NewLine + '   // Create a string array')
$cli = $cli -replace '(?m)(^\s*// Create a string array for the program arguments)', ('    entryFile = pThis;' + [Environment]::NewLine + '$1')
[IO.File]::WriteAllText("$dir\CLIFile.c", $cli)
foreach ($name in 'System.Type','InternalCall','CLIFile') {
    & "$($sdk.SdkRoot)\host-win32\ppu\bin\ppu-lv2-gcc.exe" -std=gnu99 "-I$prepared" -c "$dir\$name.c" -o "$dir\$name.o"
    if ($LASTEXITCODE) { throw "Could not compile $name" }
}
$strings = [IO.File]::ReadAllText("$prepared\System.String.c")
$stringCopy = 'memcpy(pSystemString->chars, string, stringLen);'
if (!$strings.Contains($stringCopy)) { throw 'Unexpected corlib user string loader' }
$strings = $strings.Replace($stringCopy, 'for (unsigned i = 0; i < (stringLen >> 1); ++i) pSystemString->chars[i] = le16((const char*)string + 2 * i);')
$strings = $strings.Replace('U16 value = ((U16*)pParams)[0];', 'U16 value = (U16)((U32*)pParams)[0];')
$characterReplace = @"
tAsyncCall* DiagnosticString_ReplaceCharacter(PTR self, PTR parameters, PTR result) {
    const tSystemString* input = (tSystemString*)self;
    U16 before = (U16)((U32*)parameters)[0];
    U16 after = (U16)((U32*)parameters)[1];
    if (before == after) { *(HEAP_PTR*)result = self; return NULL; }
    tSystemString* output = CreateStringHeapObj(input->length);
    for (U32 i = 0; i < input->length; ++i)
        output->chars[i] = input->chars[i] == before ? after : input->chars[i];
    *(HEAP_PTR*)result = (HEAP_PTR)output;
    return NULL;
}
"@
[IO.File]::WriteAllText("$dir\System.String.c", $strings + [Environment]::NewLine + $characterReplace)
& "$($sdk.SdkRoot)\host-win32\ppu\bin\ppu-lv2-gcc.exe" -std=gnu99 "-I$prepared" -c "$dir\System.String.c" -o "$dir\System.String.o"
if ($LASTEXITCODE) { throw 'User string decoding build failed' }
$typeNative = [IO.File]::ReadAllText("$prepared\Type.c")
$typePattern = '(case ELEMENT_TYPE_PTR:\s*)(return types\[TYPE_SYSTEM_UINTPTR\];)'
if ($typeNative -notmatch $typePattern) { throw 'Unexpected pointer type parser' }
$typeNative = $typeNative -replace $typePattern, '$1Type_GetTypeFromSig(pMetaData, pSig, ppClassTypeArgs, ppMethodTypeArgs); $2'
$typeEntry = 'tMD_TypeDef* Type_GetTypeFromSig('
$typeNative = $typeNative.Replace($typeEntry, @'
// Cache rectangular array identities separately from vectors. No rectangular
// storage is exposed through the vector allocator or vector-specific interfaces.
typedef struct RectangularArrayType {
    struct RectangularArrayType *next;
    tMD_TypeDef *element;
    U32 rank;
    tMD_TypeDef type;
} RectangularArrayType;

static tMD_TypeDef *RectangularArraySignature(tMetaData *metadata, SIG *signature,
    tMD_TypeDef **classArgs, tMD_TypeDef **methodArgs) {
    static RectangularArrayType *cache;
    tMD_TypeDef *element = Type_GetTypeFromSig(metadata, signature, classArgs, methodArgs);
    U32 rank = MetaData_DecodeSigEntry(signature);
    U32 sizes = MetaData_DecodeSigEntry(signature);
    for (U32 i = 0; i < sizes; ++i) MetaData_DecodeSigEntry(signature);
    U32 bounds = MetaData_DecodeSigEntry(signature);
    for (U32 i = 0; i < bounds; ++i) MetaData_DecodeSigEntry(signature);
    if (!element) return NULL;
    if (!rank || rank > 32 || sizes > rank || bounds > rank) Crash("Invalid array shape");
    for (RectangularArrayType *entry = cache; entry; entry = entry->next)
        if (entry->element == element && entry->rank == rank) return &entry->type;
    tMD_TypeDef *base = types[TYPE_SYSTEM_ARRAY_NO_TYPE];
    MetaData_Fill_TypeDef(base, NULL, NULL);
    RectangularArrayType *entry = mallocForever(sizeof(*entry));
    entry->element = element;
    entry->rank = rank;
    memcpy(&entry->type, base, sizeof(entry->type));
    U32 length = strlen(element->name);
    char *name = mallocForever(length + rank + 3);
    memcpy(name, element->name, length);
    name[length++] = '[';
    if (rank == 1) name[length++] = '*';
    else for (U32 i = 1; i < rank; ++i) name[length++] = ',';
    name[length++] = ']';
    name[length] = 0;
    entry->type.name = name;
    entry->type.nameSpace = element->nameSpace;
    entry->type.pParent = base;
    entry->next = cache;
    cache = entry;
    return &entry->type;
}

tMD_TypeDef* Type_GetTypeFromSig(
'@)
$typeNative = $typeNative.Replace('case ELEMENT_TYPE_SZARRAY:', "case 0x14: // ELEMENT_TYPE_ARRAY`n            return RectangularArraySignature(pMetaData, pSig, ppClassTypeArgs, ppMethodTypeArgs);`n        case ELEMENT_TYPE_SZARRAY:")
[IO.File]::WriteAllText("$dir\Type.c", $typeNative)
& "$($sdk.SdkRoot)\host-win32\ppu\bin\ppu-lv2-gcc.exe" -std=gnu99 "-I$prepared" -c "$dir\Type.c" -o "$dir\Type.o"
if ($LASTEXITCODE) { throw 'Pointer signature parser build failed' }
$mojoSource = Join-Path $root 'references\MojoShader'
if (!(Test-Path "$mojoSource\mojoshader_effects.c")) {
    throw 'Missing references/MojoShader. Clone https://github.com/icculus/mojoshader.git at d4b40d8.'
}
$mojoOutput = (New-Item -ItemType Directory -Force "$dir\mojoshader").FullName
$mojoFlags = @('-std=gnu99','-O1','-Dalloca=__builtin_alloca','-DMOJOSHADER_NO_VERSION_INCLUDE','-DMOJOSHADER_EFFECT_SUPPORT',"-I$mojoSource")
foreach ($shaderProfile in 'D3D','BYTECODE','GLSL','GLSL120','GLSLES','GLSLES3','ARB1','ARB1_NV','METAL','SPIRV','GLSPIRV') {
    $mojoFlags += "-DSUPPORT_PROFILE_${shaderProfile}=0"
}
$mojoParser = [IO.File]::ReadAllText((Join-Path $mojoSource 'mojoshader.c'))
foreach ($entry in 'output_map[(i*2)]', 'output_map[(i*2)+1]') {
    $anchor = "$entry * 4;"
    if (!$mojoParser.Contains($anchor)) { throw 'Unexpected MojoShader preshader output map' }
    $mojoParser = $mojoParser.Replace($anchor, "SWAP32($entry) * 4;")
}
$ppuMojoParser = Join-Path $mojoOutput 'mojoshader.c'
if (!(Test-Path -LiteralPath $ppuMojoParser) -or [IO.File]::ReadAllText($ppuMojoParser) -cne $mojoParser) {
    [IO.File]::WriteAllText($ppuMojoParser, $mojoParser)
}
$mojoEffects = [IO.File]::ReadAllText((Join-Path $mojoSource 'mojoshader_effects.c'))
$startAnchor = 'const uint32 start = *((uint32 *) *ptr) + 4;'
if (!$mojoEffects.Contains($startAnchor)) { throw 'Unexpected MojoShader standalone preshader layout' }
$mojoEffects = $mojoEffects.Replace($startAnchor, @'
if (length < 4 || length > *len)
                {
                    errorlist_add(errors, NULL, 0, "Truncated standalone preshader.");
                    return;
                }
                const uint32 nameLength = SWAP32(*((const uint32 *) *ptr));
                if (nameLength == 0 || nameLength >= length - 4 || (*ptr)[3 + nameLength] != 0)
                {
                    errorlist_add(errors, NULL, 0, "Invalid standalone preshader name.");
                    return;
                }
                const uint32 start = nameLength + 4;
'@)
$mojoEffects = $mojoEffects.Replace('MOJOSHADER_parsePreshader(*ptr + start, length,',
    'MOJOSHADER_parsePreshader(*ptr + start, length - start,')
$mojoEffects = $mojoEffects.Replace('object->shader.preshader_param_count = object->shader.preshader->symbol_count;', @'
if (!object->shader.preshader)
                {
                    errorlist_add(errors, NULL, 0, "Invalid standalone preshader.");
                    return;
                }
                object->shader.preshader_param_count = object->shader.preshader->symbol_count;
'@)
$ppuMojoEffects = Join-Path $mojoOutput 'mojoshader_effects.c'
if (!(Test-Path -LiteralPath $ppuMojoEffects) -or [IO.File]::ReadAllText($ppuMojoEffects) -cne $mojoEffects) {
    [IO.File]::WriteAllText($ppuMojoEffects, $mojoEffects)
}
$mojoObjects = foreach ($unit in 'mojoshader','mojoshader_common','mojoshader_effects','profiles/mojoshader_profile_hlsl','profiles/mojoshader_profile_common') {
    $inputFile = switch ($unit) {
        'mojoshader' { $ppuMojoParser }
        'mojoshader_effects' { $ppuMojoEffects }
        default { Join-Path $mojoSource "$unit.c" }
    }
    $object = Join-Path $mojoOutput ((Split-Path $unit -Leaf) + '.o')
    $artifact = Get-Item -LiteralPath $object -ErrorAction SilentlyContinue
    if (!$artifact -or (Get-Item -LiteralPath $inputFile).LastWriteTimeUtc -gt $artifact.LastWriteTimeUtc) {
        & "$($sdk.SdkRoot)\host-win32\ppu\bin\ppu-lv2-gcc.exe" @mojoFlags -c $inputFile -o $object | Out-Host
        if ($LASTEXITCODE) { throw "MojoShader build failed for $unit" }
    }
    $object
}
# Active frames retain the actual JIT body, including temporary specialized bodies.
$threadSource = [IO.File]::ReadAllText("$prepared\Thread.c")
$stackAlloc = 'void *pAddr = pStack->memory + pStack->ofs;'
if (!$threadSource.Contains($stackAlloc)) { throw 'Unexpected managed stack allocator' }
$threadSource = $threadSource.Replace($stackAlloc, @'
U32 required = size;
#if _DEBUG
    required += 8;
#endif
    if (required < size || required > THREADSTACK_CHUNK_SIZE)
        Crash("Managed stack allocation exceeds one chunk: %u bytes", size);
    if (required > THREADSTACK_CHUNK_SIZE - pStack->ofs) {
        tThreadStack *next = malloc(sizeof(*next));
        if (!next) {
            tMethodState *frame = pThread->pCurrentMethodState;
            for (U32 depth = 0; frame && depth < 12; ++depth, frame = frame->pCaller)
                log_f(0, "[CIL] Stack frame %u: %s\n", depth, Sys_GetMethodDesc(frame->pMethod));
            Crash("Out of memory growing the managed thread stack");
        }
        next->ofs = 0;
        next->pNext = pStack;
        pThread->pThreadStack = pStack = next;
    }
    void *pAddr = pStack->memory + pStack->ofs;
'@)
$stackFree = 'void Thread_StackFree(tThread *pThread, void *pAddr) {'
if (!$threadSource.Contains($stackFree)) { throw 'Unexpected managed stack release path' }
$threadSource = $threadSource.Replace($stackFree, @'
void Thread_StackFree(tThread *pThread, void *pAddr) {
    while (pThread->pThreadStack &&
        ((size_t)pAddr < (size_t)pThread->pThreadStack->memory ||
         (size_t)pAddr >= (size_t)(pThread->pThreadStack->memory + THREADSTACK_CHUNK_SIZE))) {
        tThreadStack *discard = pThread->pThreadStack;
        pThread->pThreadStack = discard->pNext;
        free(discard);
    }
    if (!pThread->pThreadStack) Crash("Managed stack release outside all chunks");
'@)
$threadSource = $threadSource.Replace('pMethodState->pMethod->pJITted->', 'pMethodState->pJIT->')
$threadSource = $threadSource.Replace('// Put the evaluation stack on the roots', @'
if (pMethodState->pJIT == NULL) {
                Crash("GC found an invalid frame %p, caller %p, method %p, thread top %p",
                    pMethodState, pMethodState->pCaller, pMethodState->pMethod, pThread->pCurrentMethodState);
            }
            // Put the evaluation stack on the roots
'@)
[IO.File]::WriteAllText("$dir\Thread.c", $threadSource)
& "$($sdk.SdkRoot)\host-win32\ppu\bin\ppu-lv2-gcc.exe" -g -std=gnu99 "-I$prepared" -c "$dir\Thread.c" -o "$dir\Thread.o"
if ($LASTEXITCODE) { throw 'Thread root scanning build failed' }
$mojoObjects = @($mojoObjects) + "$dir\Thread.o"
$heapSource = [IO.File]::ReadAllText("$prepared\Heap.c")
$heapSource = $heapSource.Replace('static void GarbageCollect() {', @'
static HEAP_PTR* diagnosticNativeRoot;

HEAP_PTR* Diagnostic_SwapNativeRoot(HEAP_PTR* current) {
    HEAP_PTR* previous = diagnosticNativeRoot;
    diagnosticNativeRoot = current;
    return previous;
}

static void GarbageCollect() {
'@)
$heapSource = $heapSource.Replace('Thread_GetHeapRoots(&heapRoots);', @'
Thread_GetHeapRoots(&heapRoots);
    if (diagnosticNativeRoot) Heap_SetRoots(&heapRoots, diagnosticNativeRoot, sizeof(HEAP_PTR));
'@)
$heapSource = '#include <sys/memory.h>' + [Environment]::NewLine + $heapSource
$heapSource = $heapSource.Replace('U8 padding;', 'U8 systemPages;')
$heapSource = $heapSource.Replace('free(pThis);', @'
if (pThis->systemPages) {
            sys_memory_free((sys_addr_t)pThis);
        } else {
            free(pThis);
        }
'@)
$heapSource = $heapSource.Replace('pHeapEntry = (tHeapEntry*)malloc(totalSize);', @'
    sys_addr_t pages = 0;
    const U32 pageSize = 64u * 1024;
    const U32 pageBytes = (totalSize + pageSize - 1) & ~(pageSize - 1);
    const int usePages = pTypeDef == types[TYPE_SYSTEM_ARRAY_BYTE] && totalSize >= 4 * pageSize;
    if (usePages && sys_memory_allocate(pageBytes, SYS_MEMORY_PAGE_SIZE_64K, &pages) != 0) {
        GarbageCollect();
        if (sys_memory_allocate(pageBytes, SYS_MEMORY_PAGE_SIZE_64K, &pages) != 0)
            pages = 0;
    }
    pHeapEntry = pages ? (tHeapEntry*)pages : (tHeapEntry*)malloc(totalSize);
    if (pHeapEntry == NULL) {
        GarbageCollect();
        pHeapEntry = (tHeapEntry*)malloc(totalSize);
        if (pHeapEntry == NULL)
            Crash("Managed heap allocation of %u bytes failed with %u bytes live", totalSize, trackHeapSize);
    }
    pHeapEntry->systemPages = pages != 0;
'@)
$heapSource += @'

tMD_TypeDef *Diagnostic_HeapObjectType(HEAP_PTR object) {
    tHeapEntry *node = pHeapTreeRoot;
    while (node != nil) {
        if (object == node->memory) return node->pTypeDef;
        node = node->pLink[object > node->memory];
    }
    return NULL;
}
'@
[IO.File]::WriteAllText("$dir\Heap.c", $heapSource)
& "$($sdk.SdkRoot)\host-win32\ppu\bin\ppu-lv2-gcc.exe" -O2 -std=gnu99 "-I$prepared" -c "$dir\Heap.c" -o "$dir\Heap.o"
if ($LASTEXITCODE) { throw 'Heap diagnostics build failed' }
$mojoObjects += "$dir\Heap.o"
$fillSource = [IO.File]::ReadAllText("$prepared\MetaData_Fill.c")
$membersStart = $fillSource.IndexOf("`t`t// Resolve all members")
$membersEnd = $fillSource.IndexOf("`t`t// Fill all method definitions for this type")
$fieldsStart = $fillSource.IndexOf("`t`t// Resolve all fields - instance ONLY at this point,")
if ($fieldsStart -lt 0 -or $membersStart -le $fieldsStart -or $membersEnd -le $membersStart) {
    throw 'Unexpected DotNetAnywhere type layout order'
}
# Resolving a field can instantiate a derived type which already needs the base vtable.
$members = $fillSource.Substring($membersStart, $membersEnd - $membersStart)
$fillSource = $fillSource.Remove($membersStart, $members.Length).Insert($fieldsStart, $members + [Environment]::NewLine)
$fillSource = $fillSource.Replace('Assert(pVirtualOveriddenMethod != NULL);', @'
if (!pVirtualOveriddenMethod)
                        Crash("Missing base method for %s.%s::%s (base %s.%s)",
                            pTypeDef->nameSpace, pTypeDef->name, pMethodDef->name,
                            pTypeDef->pParent->nameSpace, pTypeDef->pParent->name);
'@)
[IO.File]::WriteAllText("$dir\MetaData_Fill.c", $fillSource)
& "$($sdk.SdkRoot)\host-win32\ppu\bin\ppu-lv2-gcc.exe" -g -std=gnu99 "-I$prepared" -c "$dir\MetaData_Fill.c" -o "$dir\MetaData_Fill.o"
if ($LASTEXITCODE) { throw 'Metadata fill diagnostics build failed' }
$mojoObjects += "$dir\MetaData_Fill.o"
$mojoObjects += "$root\src\ps3\png_texture.cpp"
Push-Location -LiteralPath $dir
try {
    $ErrorActionPreference = 'Continue'
    & $sdk.Compiler '-Wl,-oformat=elf' -o "$boot\Diagnostic.elf" "$root\src\ps3\diagnostic\main.cpp" "$root\src\ps3\trace.cpp" "$root\src\ps3\diagnostic\steam_host.cpp" "$root\src\ps3\display.cpp" "$root\src\ps3\fna\ps3_window.cpp" "$root\src\ps3\fna\ps3_effect.cpp" "-I$mojoSource" -DMOJOSHADER_NO_VERSION_INCLUDE -DMOJOSHADER_EFFECT_SUPPORT @mojoObjects "$dir\MetaData.o" "$dir\MetaData_Search.o" "$dir\Generics.o" "$dir\PInvoke.o" "$jitDir\JIT.o" "$jitDir\JIT_Execute.o" "$dir\RuntimeHelpers.o" "$dir\System.Type.o" "$dir\Type.o" "$dir\InternalCall.o" "$dir\CLIFile.o" "$dir\System.String.o" "$runtime\libdna.a" "-L$($sdk.SdkRoot)\target\ppu\lib\PSGL\RSX\opt" -lPSGLcgc -lcgc -lPSGL -lgcm_cmd -lgcm_sys_stub -lresc_stub -lsysutil_stub -lsysmodule_stub -lspurs_stub -lpngdec_stub -lio_stub
    if ($LASTEXITCODE) { throw 'Diagnostic ELF link failed' }
} finally {
    $ErrorActionPreference = 'Stop'
    Pop-Location
}
if ($LASTEXITCODE) { throw 'Diagnostic ELF link failed' }
& "$($sdk.SdkRoot)\host-win32\bin\make_fself.exe" "$boot\Diagnostic.elf" "$boot\Diagnostic.self"
if ($LASTEXITCODE) { throw 'Diagnostic SELF build failed' }

$diagnosticGame = Join-Path $dir 'game'
& "$PSScriptRoot\build-game.ps1" -OutputDirectory $diagnosticGame -DiagnosticNativeAtlas -GameDirectory $GameDirectory
Copy-Item "$diagnosticGame\Game.il.exe" "$boot\Celeste.exe" -Force
& "$PSScriptRoot\build-fna-mono-profile.ps1" -Unity $Unity -DiagnosticPng | Out-Null
Copy-Item "$root\out\Debug\Steamworks.NET.dll","$root\out\fna-diagnostic-profile\FNA.dll","$dir\src\bin\Release\corlib.dll" $boot -Force
foreach ($file in 'System.dll','System.Core.dll','System.Xml.dll') {
    Copy-Item "$profile\$file" $boot -Force
}
$mount = Get-Item -LiteralPath "$boot\Content" -ErrorAction SilentlyContinue
if (!$mount) {
    New-Item -ItemType Junction -Path "$boot\Content" -Target $content | Out-Null
} elseif ($mount.LinkType -ne 'Junction' -or $mount.Target -ne $content) {
    throw "Content already exists at $boot\Content and points to a different location"
}
Get-Item "$boot\Diagnostic.self"
