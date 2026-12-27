namespace System
{
    public class EventArgs
    {
        public static readonly EventArgs Empty = new EventArgs();
    }
    public delegate void EventHandler(object sender, EventArgs e);
    public delegate void EventHandler<TEventArgs>(object sender, TEventArgs e);
}
namespace System
{
    public sealed class UnhandledExceptionEventArgs : EventArgs
    {
        private readonly object exception;
        private readonly bool terminating;

        public UnhandledExceptionEventArgs(object exception, bool terminating)
        {
            this.exception = exception;
            this.terminating = terminating;
        }

        public object ExceptionObject { get { return exception; } }
        public bool IsTerminating { get { return terminating; } }
    }

    public delegate void UnhandledExceptionEventHandler(object sender, UnhandledExceptionEventArgs e);
}

namespace System
{
    public delegate void Action();
    public delegate void Action<T1, T2>(T1 first, T2 second);
    public delegate void Action<in T1, in T2, in T3>(T1 first, T2 second, T3 third);
    public delegate TResult Func<out TResult>();
    public delegate TResult Func<in T, out TResult>(T value);
    public delegate int Comparison<in T>(T left, T right);

    public class Tuple<T1, T2>
    {
        private readonly T1 first;
        private readonly T2 second;

        public Tuple(T1 item1, T2 item2)
        {
            first = item1;
            second = item2;
        }

        public T1 Item1 { get { return first; } }
        public T2 Item2 { get { return second; } }
    }
}

namespace System
{
    // Field order used by the FMOD GUID signatures.
    public struct Guid
    {
        private int data1;
        private short data2;
        private short data3;
        private byte data4_0;
        private byte data4_1;
        private byte data4_2;
        private byte data4_3;
        private byte data4_4;
        private byte data4_5;
        private byte data4_6;
        private byte data4_7;

        public static Guid NewGuid()
        {
            byte[] bytes = new byte[16];
            int status = FillRandomBytes(bytes);
            if (status != 0)
                throw new InvalidOperationException("Unable to generate a GUID. CellOS error " + status);

            // Decode UUID fields explicitly so native byte order does not affect them.
            Guid value = new Guid();
            value.data1 = (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
            value.data2 = unchecked((short)((bytes[4] << 8) | bytes[5]));
            value.data3 = (short)(((bytes[6] & 0x0f) << 8) | 0x4000 | bytes[7]);
            value.data4_0 = (byte)((bytes[8] & 0x3f) | 0x80);
            value.data4_1 = bytes[9];
            value.data4_2 = bytes[10];
            value.data4_3 = bytes[11];
            value.data4_4 = bytes[12];
            value.data4_5 = bytes[13];
            value.data4_6 = bytes[14];
            value.data4_7 = bytes[15];
            return value;
        }

        [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        private static extern int FillRandomBytes(byte[] bytes);
    }
}

namespace System.Runtime.InteropServices
{
    public static unsafe class Marshal
    {
        public static int SizeOf(Type type)
        {
            if (type == null) throw new ArgumentNullException("type");
            if (!type.IsValueType) throw new ArgumentException("A value type is required.", "type");
            return type == typeof(bool) ? 4 : SizeOfValueType(type);
        }

        [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        private static extern int SizeOfValueType(Type type);

        [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        public static extern string PtrToStringAnsi(IntPtr address);

        public static byte ReadByte(IntPtr address, int offset)
        {
            if (address == IntPtr.Zero) throw new ArgumentNullException("address");
            return *(byte*)unchecked(address.ToInt32() + offset);
        }

        public static void Copy(IntPtr source, byte[] destination, int startIndex, int length)
        {
            if (source == IntPtr.Zero) throw new ArgumentNullException("source");
            if (destination == null) throw new ArgumentNullException("destination");
            if (startIndex < 0 || startIndex > destination.Length)
                throw new ArgumentOutOfRangeException("startIndex");
            if (length < 0 || length > destination.Length - startIndex)
                throw new ArgumentOutOfRangeException("length");
            int address = source.ToInt32();
            for (int index = 0; index < length; index++)
                destination[startIndex + index] = *(byte*)unchecked(address + index);
        }
    }
}

namespace System.Globalization
{
    public partial class CultureInfo : IFormatProvider
    {
        public virtual object GetFormat(Type formatType)
        {
            if (formatType == typeof(NumberFormatInfo)) return NumberFormat;
            if (formatType == typeof(DateTimeFormatInfo)) return DateTimeFormat;
            return null;
        }
    }

    [Flags]
    public enum DateTimeStyles
    {
        None = 0,
        AllowLeadingWhite = 1,
        AllowTrailingWhite = 2,
        AllowInnerWhite = 4,
        AllowWhiteSpaces = AllowLeadingWhite | AllowTrailingWhite | AllowInnerWhite,
        NoCurrentDateDefault = 8,
        AdjustToUniversal = 16,
        AssumeLocal = 32,
        AssumeUniversal = 64,
        RoundtripKind = 128
    }
}

namespace System.IO
{
    public enum SearchOption
    {
        TopDirectoryOnly = 0,
        AllDirectories = 1
    }

    public static partial class Directory
    {
        public static bool Exists(string path)
        {
            if (String.IsNullOrEmpty(path)) return false;
            int error;
            return FileInternal.ExistsDirectory(path, out error);
        }

        public static string[] GetFiles(string path, string searchPattern, SearchOption searchOption)
        {
            if (searchOption == SearchOption.TopDirectoryOnly) return GetFiles(path, searchPattern);
            if (searchOption != SearchOption.AllDirectories)
                throw new ArgumentOutOfRangeException("searchOption");
            if (path == null) throw new ArgumentNullException("path");
            if (searchPattern == null) throw new ArgumentNullException("searchPattern");
            if (searchPattern.Length == 0) return new string[0];

            var directories = new Collections.Generic.List<string>();
            var files = new Collections.Generic.List<string>();
            directories.Add(path);
            for (int i = 0; i < directories.Count; i++)
            {
                string current = directories[i];
                foreach (string file in GetFiles(current, searchPattern)) files.Add(file);
                foreach (string child in GetFileSystemEntries(current, "*",
                    FileAttributes.Directory, FileAttributes.Directory))
                    directories.Add(child);
            }
            return files.ToArray();
        }
    }
}

namespace System
{
    // The XML assembly resolves this value type while loading its metadata.
    public struct DateTimeOffset
    {
        private DateTime utcDateTime;
        private short offsetMinutes;
    }

    public partial class Random
    {
        public virtual double NextDouble()
        {
            return Next() * (1.0 / Int32.MaxValue);
        }
    }

    public static class Convert
    {
        public static object ChangeType(object value, Type conversionType)
        {
            if (conversionType == null) throw new ArgumentNullException("conversionType");
            if (value == null && !conversionType.IsValueType) return null;
            if (value != null && value.GetType() == conversionType) return value;
            throw new InvalidCastException();
        }

        public static int ToInt32(string value)
        {
            return value == null ? 0 : Int32.Parse(value);
        }

        public static float ToSingle(string value, IFormatProvider provider)
        {
            if (value == null) return 0;
            value = value.Trim();
            Globalization.NumberFormatInfo format = Globalization.NumberFormatInfo.GetInstance(provider);
            if (value == format.NaNSymbol) return Single.NaN;
            if (value == format.PositiveInfinitySymbol) return Single.PositiveInfinity;
            if (value == format.NegativeInfinitySymbol) return Single.NegativeInfinity;

            int index = 0;
            bool negative = ReadToken(value, ref index, format.NegativeSign);
            if (!negative) ReadToken(value, ref index, format.PositiveSign);

            double significand = 0;
            int digits = 0;
            int retained = 0;
            int scale = 0;
            bool fraction = false;
            while (index < value.Length)
            {
                int digit = value[index] - '0';
                if (digit >= 0 && digit <= 9)
                {
                    digits++;
                    index++;
                    if (fraction) scale--;
                    if (retained == 16)
                    {
                        scale++;
                    }
                    else if (significand != 0 || digit != 0)
                    {
                        significand = significand * 10 + digit;
                        retained++;
                    }
                    continue;
                }
                if (!fraction && ReadToken(value, ref index, format.NumberDecimalSeparator))
                {
                    fraction = true;
                    continue;
                }
                if (!fraction && digits != 0 && ReadToken(value, ref index, format.NumberGroupSeparator))
                    continue;
                break;
            }
            if (digits == 0) throw new FormatException();

            if (index < value.Length && (value[index] == 'e' || value[index] == 'E'))
            {
                index++;
                bool negativeExponent = ReadToken(value, ref index, format.NegativeSign);
                if (!negativeExponent) ReadToken(value, ref index, format.PositiveSign);
                int start = index;
                long exponent = 0;
                while (index < value.Length && value[index] >= '0' && value[index] <= '9')
                {
                    if (exponent <= Int32.MaxValue)
                        exponent = exponent * 10 + value[index] - '0';
                    index++;
                }
                if (index == start || index != value.Length) throw new FormatException();
                long adjustedScale = scale + (negativeExponent ? -exponent : exponent);
                scale = adjustedScale > 100 ? 100 : adjustedScale < -100 ? -100 : (int)adjustedScale;
            }
            if (index != value.Length) throw new FormatException();
            double magnitude = significand == 0 ? 0 : significand * Math.Pow(10, scale);
            float result = (float)magnitude;
            if (Single.IsInfinity(result)) throw new OverflowException();
            return negative ? -result : result;
        }

        private static bool ReadToken(string value, ref int index, string token)
        {
            if (token.Length == 0 || token.Length > value.Length - index) return false;
            for (int i = 0; i < token.Length; i++)
                if (value[index + i] != token[i]) return false;
            index += token.Length;
            return true;
        }
    }

    public partial class ArgumentOutOfRangeException
    {
        private readonly object actualValue;

        public ArgumentOutOfRangeException(string paramName, object actualValue, string message)
            : this(paramName, message)
        {
            this.actualValue = actualValue;
        }

        public virtual object ActualValue { get { return actualValue; } }

        public override string Message
        {
            get
            {
                string message = base.Message;
                return actualValue == null ? message :
                    message + Environment.NewLine + "Actual value was " + actualValue + ".";
            }
        }
    }

    public partial class String
    {
        public void CopyTo(int sourceIndex, char[] destination, int destinationIndex, int count)
        {
            if (destination == null) throw new ArgumentNullException("destination");
            if (count < 0) throw new ArgumentOutOfRangeException("count");
            if (sourceIndex < 0 || sourceIndex > Length - count)
                throw new ArgumentOutOfRangeException("sourceIndex");
            if (destinationIndex < 0 || destinationIndex > destination.Length - count)
                throw new ArgumentOutOfRangeException("destinationIndex");

            for (int i = 0; i < count; i++)
                destination[destinationIndex + i] = this[sourceIndex + i];
        }
    }
}

namespace System.Collections.ObjectModel
{
    using System.Collections.Generic;
    public class ReadOnlyCollection<T> : IList<T>, IList
    {
        private readonly IList<T> items;

        public ReadOnlyCollection(IList<T> list)
        {
            if (list == null) throw new ArgumentNullException("list");
            items = list;
        }

        protected IList<T> Items { get { return items; } }
        public int Count { get { return items.Count; } }
        public T this[int index] { get { return items[index]; } }
        public bool Contains(T value) { return items.Contains(value); }
        public int IndexOf(T value) { return items.IndexOf(value); }
        public void CopyTo(T[] array, int index) { items.CopyTo(array, index); }
        public IEnumerator<T> GetEnumerator() { return items.GetEnumerator(); }
        IEnumerator IEnumerable.GetEnumerator() { return GetEnumerator(); }

        bool ICollection<T>.IsReadOnly { get { return true; } }
        T IList<T>.this[int index] { get { return this[index]; } set { throw new NotSupportedException(); } }
        void ICollection<T>.Add(T value) { throw new NotSupportedException(); }
        void ICollection<T>.Clear() { throw new NotSupportedException(); }
        bool ICollection<T>.Remove(T value) { throw new NotSupportedException(); }
        void IList<T>.Insert(int index, T value) { throw new NotSupportedException(); }
        void IList<T>.RemoveAt(int index) { throw new NotSupportedException(); }

        bool IList.IsReadOnly { get { return true; } }
        bool IList.IsFixedSize { get { return true; } }
        object IList.this[int index] { get { return this[index]; } set { throw new NotSupportedException(); } }
        bool IList.Contains(object value) { return IsCompatible(value) && Contains((T)value); }
        int IList.IndexOf(object value) { return IsCompatible(value) ? IndexOf((T)value) : -1; }
        int IList.Add(object value) { throw new NotSupportedException(); }
        void IList.Clear() { throw new NotSupportedException(); }
        void IList.Insert(int index, object value) { throw new NotSupportedException(); }
        void IList.Remove(object value) { throw new NotSupportedException(); }
        void IList.RemoveAt(int index) { throw new NotSupportedException(); }
        bool ICollection.IsSynchronized { get { return false; } }
        object ICollection.SyncRoot
        {
            get
            {
                ICollection collection = items as ICollection;
                return collection == null ? (object)items : collection.SyncRoot;
            }
        }

        void ICollection.CopyTo(Array array, int index)
        {
            T[] typed = array as T[];
            if (typed != null) { items.CopyTo(typed, index); return; }
            object[] boxed = array as object[];
            if (array == null) throw new ArgumentNullException("array");
            if (boxed == null) throw new ArgumentException("Incompatible array.", "array");
            if (index < 0 || index > boxed.Length) throw new ArgumentOutOfRangeException("index");
            if (Count > boxed.Length - index) throw new ArgumentException("Insufficient space.", "array");
            for (int i = 0; i < Count; i++) boxed[index + i] = items[i];
        }

        private static bool IsCompatible(object value)
        {
            return value is T || (value == null && (object)default(T) == null);
        }
    }
}

namespace System.Collections.Generic
{
    public partial class List<T>
    {
        public void Sort()
        {
            Sort(Comparer<T>.Default.Compare);
        }

        public void Sort(Comparison<T> comparison)
        {
            if (comparison == null) throw new ArgumentNullException("comparison");
            for (int root = size / 2 - 1; root >= 0; root--)
                SiftDown(root, size, comparison);
            for (int end = size - 1; end > 0; end--)
            {
                T largest = items[0];
                items[0] = items[end];
                items[end] = largest;
                SiftDown(0, end, comparison);
            }
        }

        private void SiftDown(int root, int count, Comparison<T> comparison)
        {
            T value = items[root];
            while (root < count / 2)
            {
                int child = root * 2 + 1;
                if (child + 1 < count && comparison(items[child], items[child + 1]) < 0)
                    child++;
                if (comparison(value, items[child]) >= 0) break;
                items[root] = items[child];
                root = child;
                items[root] = value;
            }
        }
    }
}

namespace System
{
    public interface IServiceProvider
    {
        object GetService(Type serviceType);
    }
}

namespace System.Runtime
{
    public enum GCLatencyMode
    {
        Batch,
        Interactive,
        LowLatency,
        SustainedLowLatency,
        NoGCRegion
    }

    public static class GCSettings
    {
        // The runtime always uses its existing collector. This platform has no latency switch.
        public static GCLatencyMode LatencyMode
        {
            get { return GCLatencyMode.Batch; }
            set { }
        }
    }
}

namespace System
{
    public sealed class AppDomain
    {
        private static readonly AppDomain current = new AppDomain();

        private AppDomain() { }

        public static AppDomain CurrentDomain { get { return current; } }
        public string BaseDirectory { get { return "/app_home/"; } }
        public string FriendlyName { get { return "Celeste.exe"; } }
        public event EventHandler ProcessExit;
        public event UnhandledExceptionEventHandler UnhandledException;
    }
}

namespace System.Collections.ObjectModel
{
    using System.Collections.Generic;

    public class Collection<T> : IList<T>
    {
        private readonly IList<T> items;

        public Collection() : this(new List<T>()) { }

        public Collection(IList<T> list)
        {
            if (list == null) throw new ArgumentNullException("list");
            items = list;
        }

        protected IList<T> Items { get { return items; } }
        public int Count { get { return items.Count; } }
        public T this[int index] { get { return items[index]; } set { SetItem(index, value); } }
        bool ICollection<T>.IsReadOnly { get { return items.IsReadOnly; } }

        public void Add(T item) { InsertItem(items.Count, item); }
        public void Clear() { ClearItems(); }
        public bool Contains(T item) { return items.Contains(item); }
        public void CopyTo(T[] array, int index) { items.CopyTo(array, index); }
        public int IndexOf(T item) { return items.IndexOf(item); }
        public void Insert(int index, T item) { InsertItem(index, item); }
        public bool Remove(T item)
        {
            int index = items.IndexOf(item);
            if (index < 0) return false;
            RemoveItem(index);
            return true;
        }
        public void RemoveAt(int index) { RemoveItem(index); }
        public IEnumerator<T> GetEnumerator() { return items.GetEnumerator(); }
        IEnumerator IEnumerable.GetEnumerator() { return GetEnumerator(); }

        protected virtual void ClearItems() { items.Clear(); }
        protected virtual void InsertItem(int index, T item) { items.Insert(index, item); }
        protected virtual void RemoveItem(int index) { items.RemoveAt(index); }
        protected virtual void SetItem(int index, T item) { items[index] = item; }
    }
}

namespace System
{
    using System.Collections.Generic;

    public abstract class StringComparer : IComparer<string>, IEqualityComparer<string>
    {
        private static readonly StringComparer ordinalIgnoreCase = new OrdinalCaseInsensitiveComparer();

        public static StringComparer OrdinalIgnoreCase { get { return ordinalIgnoreCase; } }
        public abstract int Compare(string left, string right);
        public abstract bool Equals(string left, string right);
        public abstract int GetHashCode(string value);

        private sealed class OrdinalCaseInsensitiveComparer : StringComparer
        {
            public override int Compare(string left, string right)
            {
                return string.CompareOrdinal(left == null ? null : left.ToUpperInvariant(),
                    right == null ? null : right.ToUpperInvariant());
            }

            public override bool Equals(string left, string right) { return Compare(left, right) == 0; }

            public override int GetHashCode(string value)
            {
                if (value == null) throw new ArgumentNullException("value");
                return value.ToUpperInvariant().GetHashCode();
            }
        }
    }
}

namespace System.Reflection
{
    public sealed class Assembly
    {
        private static readonly Assembly entry = new Assembly();

        private Assembly() { }

        public static Assembly GetEntryAssembly() { return entry; }
        public static Assembly GetCallingAssembly() { return entry; }
        public string Location { get { return GetEntryLocation(); } }
        public Type[] GetTypes() { return GetEntryTypes(); }

        [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        private static extern string GetEntryLocation();

        [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.InternalCall)]
        private static extern Type[] GetEntryTypes();
    }
}

namespace System.Runtime.InteropServices
{
    using System.Collections.Generic;
    using System.Runtime.CompilerServices;

    public enum GCHandleType { Weak, WeakTrackResurrection, Normal, Pinned }

    public struct GCHandle
    {
        private sealed class Entry
        {
            public object Value;
            public GCHandleType Kind;
        }

        private static readonly Dictionary<int, Entry> entries = new Dictionary<int, Entry>();
        private static int nextId;
        private int id;

        public bool IsAllocated { get { return id != 0; } }

        public static GCHandle Alloc(object value) { return Alloc(value, GCHandleType.Normal); }

        public static GCHandle Alloc(object value, GCHandleType kind)
        {
            if (kind < GCHandleType.Weak || kind > GCHandleType.Pinned)
                throw new ArgumentOutOfRangeException("kind");
            lock (entries)
            {
                int key = checked(++nextId);
                var entry = new Entry();
                entry.Kind = kind;
                entry.Value = Wrap(value, kind);
                entries.Add(key, entry);
                GCHandle result;
                result.id = key;
                return result;
            }
        }

        public object Target
        {
            get
            {
                lock (entries)
                {
                    Entry entry = GetEntry();
                    WeakReference weak = entry.Value as WeakReference;
                    return IsWeak(entry.Kind) ? weak.Target : entry.Value;
                }
            }
            set
            {
                lock (entries)
                {
                    Entry entry = GetEntry();
                    entry.Value = Wrap(value, entry.Kind);
                }
            }
        }

        public void Free()
        {
            lock (entries)
            {
                if (id == 0 || !entries.Remove(id))
                    throw new InvalidOperationException("The handle is not allocated.");
                id = 0;
            }
        }

        public IntPtr AddrOfPinnedObject()
        {
            lock (entries)
            {
                Entry entry = GetEntry();
                if (entry.Kind != GCHandleType.Pinned)
                    throw new InvalidOperationException("The handle is not pinned.");
                if (entry.Value == null) return IntPtr.Zero;
                IntPtr address = GetPinnedArrayAddress(entry.Value);
                if (address == IntPtr.Zero) throw new NotSupportedException("Only array pinning is supported.");
                return address;
            }
        }

        [MethodImpl(MethodImplOptions.InternalCall)]
        private static extern IntPtr GetPinnedArrayAddress(object value);

        public static IntPtr ToIntPtr(GCHandle handle) { return new IntPtr(handle.id); }
        public static explicit operator IntPtr(GCHandle handle) { return ToIntPtr(handle); }
        public static GCHandle FromIntPtr(IntPtr value)
        {
            if (value == IntPtr.Zero) throw new InvalidOperationException("The handle is not allocated.");
            GCHandle result;
            result.id = value.ToInt32();
            return result;
        }
        public static explicit operator GCHandle(IntPtr value) { return FromIntPtr(value); }

        public static bool operator ==(GCHandle left, GCHandle right) { return left.id == right.id; }
        public static bool operator !=(GCHandle left, GCHandle right) { return left.id != right.id; }
        public override bool Equals(object other) { return other is GCHandle && this == (GCHandle)other; }
        public override int GetHashCode() { return id; }

        private Entry GetEntry()
        {
            Entry entry;
            if (id == 0 || !entries.TryGetValue(id, out entry))
                throw new InvalidOperationException("The handle is not allocated.");
            return entry;
        }

        private static bool IsWeak(GCHandleType kind)
        {
            return kind == GCHandleType.Weak || kind == GCHandleType.WeakTrackResurrection;
        }

        private static object Wrap(object value, GCHandleType kind)
        {
            return IsWeak(kind) ? new WeakReference(value, kind == GCHandleType.WeakTrackResurrection) : value;
        }
    }
}
