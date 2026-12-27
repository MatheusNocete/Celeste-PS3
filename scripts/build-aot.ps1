param([Parameter(Mandatory)][string]$OutputDirectory)
$OutputDirectory=[IO.Path]::GetFullPath($OutputDirectory)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$src=Join-Path $root 'references\IL2C\IL2C.Core'
$tools=Join-Path $OutputDirectory 'aot'
$null=New-Item -ItemType Directory -Force $tools
$compiler=Join-Path $tools 'IL2C.Core.dll'
$cecil=Join-Path $tools 'Mono.Cecil.dll'
Copy-Item "$root\out\tools\il2c\tasks\net46\Mono.Cecil*.dll" $tools -Force
$files=Get-ChildItem $src -Filter '*.cs' -Recurse | Where-Object { $_.Name -ne 'ConvConverters.cs' -and $_.FullName -notmatch '\\(obj|bin)\\' } | ForEach-Object FullName
$method=Get-Content "$src\Metadata\MethodInformation.cs" -Raw -Encoding UTF8
$method=$method -replace ': base\(method, module\)\s*\{', ': base(method, module) { original = method;'
$resolve=@'
        private readonly MethodReference original;
        private ITypeInformation ResolveParameter(TypeReference type)
        {
            var bound = BindParameter(type);
            return MetadataContext.GetOrAddType(bound) ??
                throw new NotSupportedException("Unresolved parameter " + bound.FullName + " in " + original.FullName);
        }
        private TypeReference BindParameter(TypeReference type)
        {
            if (type is GenericParameter p)
            {
                if (p.Type == GenericParameterType.Type && original.DeclaringType is GenericInstanceType owner)
                    return owner.GenericArguments[p.Position];
                if (p.Type == GenericParameterType.Method && original is GenericInstanceMethod call)
                    return call.GenericArguments[p.Position];
            }
            return type;
        }

'@
$method=$method.Replace('        private IParameterInformation ToParameterInformation',$resolve+'        private IParameterInformation ToParameterInformation')
$method=$method.Replace('this.MetadataContext.GetOrAddType(parameter.ParameterType)','this.ResolveParameter(parameter.ParameterType)').Replace('this.MetadataContext.GetOrAddType(this.Member.ReturnType) ?? this.MetadataContext.VoidType','this.ResolveParameter(this.Member.ReturnType)')
[IO.File]::WriteAllText("$tools\MethodInformation.cs",$method)
$files=@($files | Where-Object { !( $_.EndsWith('\MethodInformation.cs')) })+"$tools\MethodInformation.cs"
$conv=Get-Content "$src\ILConveters\ConvConverters.cs" -Raw -Encoding UTF8
$conv=$conv.Replace('siFrom.TargetType.IsSingleType || siFrom.TargetType.IsDoubleType','siFrom.TargetType.IsFloatStackFriendlyType || siFrom.TargetType.IsInt32StackFriendlyType || siFrom.TargetType.IsInt64StackFriendlyType')
[IO.File]::WriteAllText("$tools\ConvConverters.cs",$conv)
$branch=Get-Content "$src\ILConveters\BranchConverters.cs" -Raw -Encoding UTF8
$prefix=$branch.Substring(0,$branch.IndexOf('    internal sealed class BrConverter'))
$prefix+=@'
    internal sealed class NegConverter : InlineNoneConverter {
        public override OpCode OpCode => OpCodes.Neg;
        public override ExpressionEmitter Prepare(DecodeContext context) {
            var a=context.PopStack();
            var result=context.PushStack(a.TargetType);
            var cast=a.TargetType.IsFloatStackFriendlyType ? "-" :
                a.TargetType.IsInt64StackFriendlyType ? "0ULL - " : "0U - ";
            return (ctx,_) => new[] { ctx.GetSymbolName(result)+" = "+cast+ctx.GetSymbolName(a) };
        }
    }
'@
$extra=foreach ($op in 'Bge','Ble','Bgt','Blt') {
    $inverse=@{ Bge='<'; Ble='>'; Bgt='<='; Blt='>=' }[$op]
    foreach ($suffix in '_Un','_Un_S') {
        $opcode=$op+$suffix
        $base=if ($suffix -eq '_Un') { 'InlineBrTargetConverter' } else { 'ShortInlineBrTargetConverter' }
@"
    internal sealed class ${opcode}Converter : $base {
        public override OpCode OpCode => OpCodes.$opcode;
        public override ExpressionEmitter Prepare(ICodeInformation operand, DecodeContext decodeContext) {
            var b=decodeContext.PopStack();
            var a=decodeContext.PopStack();
            var label=decodeContext.EnqueueNewPath(operand.Offset);
            string cast;
            if(a.TargetType.IsFloatStackFriendlyType) cast="";
            else if(a.TargetType.IsInt32StackFriendlyType) cast="(uint32_t)";
            else if(a.TargetType.IsInt64StackFriendlyType) cast="(uint64_t)";
            else if(a.TargetType.IsIntPtrStackFriendlyType) cast="(uintptr_t)";
            else throw new NotSupportedException(decodeContext.CurrentCode.RawLocation);
            return (ctx,_) => new[] { "if (!("+cast+ctx.GetSymbolName(a)+" $inverse "+cast+ctx.GetSymbolName(b)+")) goto "+label };
        }
    }
"@
    }
}
[IO.File]::WriteAllText("$tools\UnsignedBranches.cs",$prefix+($extra -join [Environment]::NewLine)+"}")
$files+="$tools\UnsignedBranches.cs"
& "$root\out\tools\roslyn\tasks\net472\csc.exe" /nologo /target:library "/out:$compiler" "/r:$cecil" "/r:$tools\Mono.Cecil.Rocks.dll" "$tools\ConvConverters.cs" @files
if ($LASTEXITCODE) { throw 'IL2C build failed' }
$null=[Reflection.Assembly]::LoadFrom($compiler)
$log=[IO.File]::CreateText("$tools\translate.log")
try {
    [IL2C.SimpleDriver]::TranslateAll($log,"$tools\native",$false,$false,$false,0,0,[string[]]@("$OutputDirectory\Game.il.exe","$OutputDirectory\FNA.dll"))
} catch {
    $log.WriteLine($_.Exception.GetBaseException().ToString())
    throw $_.Exception.GetBaseException()
} finally { $log.Dispose() }
