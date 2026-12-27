using System;

namespace System.Reflection
{
    public class TargetInvocationException : Exception
    {
        public TargetInvocationException(Exception innerException)
            : base("Exception thrown by an invoked method.", innerException) { }
    }

    [Flags]
    public enum BindingFlags
    {
        DeclaredOnly = 2,
        Instance = 4,
        Static = 8,
        Public = 16,
        NonPublic = 32,
        FlattenHierarchy = 64
    }

    public abstract class MethodBase : MemberInfo
    {
        internal readonly IntPtr Handle;

        internal MethodBase(IntPtr handle) { Handle = handle; }

        public override string Name { get { return DiagnosticReflection.MethodName(Handle); } }
        public override Type DeclaringType { get { return DiagnosticReflection.DeclaringType(Handle); } }
        public bool IsStatic { get { return (DiagnosticReflection.MethodFlags(Handle) & 16) != 0; } }

        public ParameterInfo[] GetParameters()
        {
            ParameterInfo[] result = new ParameterInfo[DiagnosticReflection.ParameterCount(Handle)];
            for (int index = 0; index < result.Length; index++)
                result[index] = new ParameterInfo(Handle, index);
            return result;
        }
    }

    public class MethodInfo : MethodBase
    {
        internal MethodInfo(IntPtr handle) : base(handle) { }
    }

    public class ConstructorInfo : MethodBase
    {
        internal ConstructorInfo(IntPtr handle) : base(handle) { }

        public override bool Equals(object other)
        {
            ConstructorInfo constructor = other as ConstructorInfo;
            return !Object.ReferenceEquals(constructor, null) && Handle == constructor.Handle;
        }

        public override int GetHashCode() { return Handle.GetHashCode(); }

        public static bool operator ==(ConstructorInfo left, ConstructorInfo right)
        {
            return Object.ReferenceEquals(left, right) ||
                (!Object.ReferenceEquals(left, null) && left.Equals(right));
        }

        public static bool operator !=(ConstructorInfo left, ConstructorInfo right)
        {
            return !(left == right);
        }
    }

    public class FieldInfo : MemberInfo
    {
        private readonly IntPtr handle;

        internal FieldInfo(IntPtr handle) { this.handle = handle; }

        public override string Name { get { return DiagnosticReflection.FieldName(handle); } }
        public override Type DeclaringType { get { return DiagnosticReflection.FieldDeclaringType(handle); } }
        public virtual Type FieldType { get { return DiagnosticReflection.FieldType(handle); } }

        public virtual object GetValue(object target)
        {
            int kind;
            byte[] data = DiagnosticReflection.FieldLiteral(handle, out kind);
            if (kind == 0) throw new NotSupportedException("Only literal field values are available.");
            return DiagnosticReflection.ReadConstant(kind, data);
        }
    }

    public class ParameterInfo
    {
        private readonly IntPtr method;
        private readonly int position;

        internal ParameterInfo(IntPtr method, int position)
        {
            this.method = method;
            this.position = position;
        }

        public virtual string Name { get { return DiagnosticReflection.ParameterName(method, position); } }
        public virtual Type ParameterType { get { return DiagnosticReflection.ParameterType(method, position); } }

        public virtual object DefaultValue
        {
            get
            {
                int kind;
                byte[] data = DiagnosticReflection.ParameterConstant(method, position, out kind);
                return DiagnosticReflection.ReadConstant(kind, data);
            }
        }
    }

    internal static class DiagnosticReflection
    {
        internal static unsafe object ReadConstant(int kind, byte[] data)
        {
            switch (kind)
            {
                case 0: return DBNull.Value;
                case 0x12: return null;
                case 0x0e: return Text.Encoding.Unicode.GetString(data);
                case 0x02: return data[0] != 0;
                case 0x08:
                case 0x0c:
                    int bits = data[0] | (data[1] << 8) | (data[2] << 16) | (data[3] << 24);
                    if (kind == 0x08) return bits;
                    return *(float*)&bits;
                default: throw new NotSupportedException("Unsupported constant type.");
            }
        }

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern int[] FieldHandles(Type type, int flags);

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern string FieldName(IntPtr field);

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern Type FieldType(IntPtr field);

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern Type FieldDeclaringType(IntPtr field);

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern byte[] FieldLiteral(IntPtr field, out int kind);
        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern int[] MethodHandles(Type type, int flags);

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern string MethodName(IntPtr method);

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern Type DeclaringType(IntPtr method);

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern int MethodFlags(IntPtr method);

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern bool MatchesParameters(IntPtr method, Type[] parameters);

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern int TypeFlags(Type type);

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern IntPtr FindConstructor(Type type, Type[] parameters);

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern int ParameterCount(IntPtr method);

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern Type ParameterType(IntPtr method, int position);

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern string ParameterName(IntPtr method, int position);

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        internal static extern byte[] ParameterConstant(IntPtr method, int position, out int kind);
    }
}

namespace System
{
    public sealed class DBNull
    {
        private DBNull() { }
        public static readonly DBNull Value = new DBNull();
    }

    public static class Activator
    {
        public static object CreateInstance(Type type)
        {
            if (type == null) throw new ArgumentNullException("type");
            if (!type.IsValueType) throw new NotSupportedException("Only default value type construction is available.");
            return CreateDefaultValue(type);
        }

        [Runtime.CompilerServices.MethodImpl(Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        private static extern object CreateDefaultValue(Type type);
    }
}
