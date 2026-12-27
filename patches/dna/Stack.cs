using System;

namespace System.Collections
{
    // Minimal compatibility implementation used by the PS3 diagnostic corlib.
    // It deliberately keeps the regular Stack contract used by Mono.Xml2 and
    // Celeste without depending on unavailable runtime helpers.
    public class Stack : ICollection, IEnumerable, ICloneable
    {
        private object[] items;
        private int size;

        public Stack() : this(16) { }

        public Stack(int initialCapacity)
        {
            if (initialCapacity < 0) throw new ArgumentOutOfRangeException("initialCapacity");
            items = new object[initialCapacity == 0 ? 1 : initialCapacity];
        }

        public int Count { get { return size; } }

        public bool IsSynchronized { get { return false; } }
        public object SyncRoot { get { return this; } }

        public void Clear()
        {
            for (int i = 0; i < size; ++i) items[i] = null;
            size = 0;
        }

        public bool Contains(object value)
        {
            for (int i = 0; i < size; ++i)
                if (Object.Equals(items[i], value)) return true;
            return false;
        }

        public object Clone()
        {
            Stack copy = new Stack(size);
            copy.size = size;
            Array.Copy(items, copy.items, size);
            return copy;
        }

        public object Peek()
        {
            if (size == 0) throw new InvalidOperationException("Stack empty.");
            return items[size - 1];
        }

        public object Pop()
        {
            object value = Peek();
            items[--size] = null;
            return value;
        }

        public void Push(object value)
        {
            if (size == items.Length)
            {
                object[] expanded = new object[items.Length * 2];
                Array.Copy(items, expanded, size);
                items = expanded;
            }
            items[size++] = value;
        }

        public object[] ToArray()
        {
            object[] result = new object[size];
            CopyTo(result, 0);
            return result;
        }

        public void CopyTo(Array array, int index)
        {
            if (array == null) throw new ArgumentNullException("array");
            if (index < 0 || index > array.Length - size)
                throw new ArgumentOutOfRangeException("index");
            for (int i = 0; i < size; ++i)
                array.SetValue(items[size - i - 1], index + i);
        }

        public IEnumerator GetEnumerator()
        {
            for (int i = size - 1; i >= 0; --i) yield return items[i];
        }
    }
}
