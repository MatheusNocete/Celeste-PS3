using System.Collections;

namespace System.Collections.Generic
{
    public class HashSet<T> : ICollection<T>
    {
        private readonly Dictionary<T, byte> entries = new Dictionary<T, byte>();
        private bool containsNull;

        public HashSet() { }

        public HashSet(IEnumerable<T> values)
        {
            if (values == null) throw new ArgumentNullException("values");
            foreach (T value in values) Add(value);
        }

        public int Count { get { return entries.Count + (containsNull ? 1 : 0); } }
        bool ICollection<T>.IsReadOnly { get { return false; } }

        public bool Add(T value)
        {
            if ((object)value == null)
            {
                if (containsNull) return false;
                containsNull = true;
                return true;
            }
            if (entries.ContainsKey(value)) return false;
            entries.Add(value, 0);
            return true;
        }

        void ICollection<T>.Add(T value) { Add(value); }

        public bool Contains(T value)
        {
            return (object)value == null ? containsNull : entries.ContainsKey(value);
        }

        public bool Remove(T value)
        {
            if ((object)value != null) return entries.Remove(value);
            bool removed = containsNull;
            containsNull = false;
            return removed;
        }

        public void Clear()
        {
            entries.Clear();
            containsNull = false;
        }

        public void CopyTo(T[] array, int index)
        {
            if (array == null) throw new ArgumentNullException("array");
            if (index < 0 || index > array.Length) throw new ArgumentOutOfRangeException("index");
            if (array.Length - index < Count) throw new ArgumentException("Destination is too short.", "array");
            foreach (T value in this) array[index++] = value;
        }

        public Enumerator GetEnumerator() { return new Enumerator(entries.Keys.GetEnumerator(), containsNull); }
        IEnumerator<T> IEnumerable<T>.GetEnumerator() { return GetEnumerator(); }
        IEnumerator IEnumerable.GetEnumerator() { return GetEnumerator(); }

        public struct Enumerator : IEnumerator<T>
        {
            private Dictionary<T, byte>.KeyCollection.Enumerator entries;
            private bool pendingNull;
            private T current;

            internal Enumerator(Dictionary<T, byte>.KeyCollection.Enumerator entries, bool containsNull)
            {
                this.entries = entries;
                pendingNull = containsNull;
                current = default(T);
            }

            public T Current { get { return current; } }
            object IEnumerator.Current { get { return current; } }

            public bool MoveNext()
            {
                if (pendingNull)
                {
                    pendingNull = false;
                    return true;
                }
                if (!entries.MoveNext()) return false;
                current = entries.Current;
                return true;
            }

            void IEnumerator.Reset() { throw new NotSupportedException(); }
            public void Dispose() { entries.Dispose(); }
        }
    }
}
