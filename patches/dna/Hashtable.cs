using System;
using System.Collections.Generic;

namespace System.Collections
{
    public class Hashtable : IDictionary
    {
        private readonly Dictionary<object, object> entries;
        private readonly IEqualityComparer comparer;

        private sealed class KeyComparer : IEqualityComparer<object>
        {
            private readonly IEqualityComparer comparer;
            public KeyComparer(IEqualityComparer comparer) { this.comparer = comparer; }
            public new bool Equals(object a, object b) { return comparer.Equals(a, b); }
            public int GetHashCode(object key) { return comparer.GetHashCode(key); }
        }

        public Hashtable() : this(null) { }
        public Hashtable(IEqualityComparer comparer)
        {
            this.comparer = comparer;
            entries = comparer == null ? new Dictionary<object, object>() :
                new Dictionary<object, object>(new KeyComparer(comparer));
        }

        public int Count { get { return entries.Count; } }
        public bool IsFixedSize { get { return false; } }
        public bool IsReadOnly { get { return false; } }
        public bool IsSynchronized { get { return false; } }
        public object SyncRoot { get { return this; } }
        public ICollection Keys { get { return (ICollection)entries.Keys; } }
        public ICollection Values { get { return (ICollection)entries.Values; } }
        public object this[object key]
        {
            get { object value; return entries.TryGetValue(key, out value) ? value : null; }
            set { entries[key] = value; }
        }

        public void Add(object key, object value) { entries.Add(key, value); }
        public void Clear() { entries.Clear(); }
        public void Remove(object key) { entries.Remove(key); }
        public bool Contains(object key) { return entries.ContainsKey(key); }
        public bool ContainsKey(object key) { return entries.ContainsKey(key); }

        public void CopyTo(Array array, int index)
        {
            if (array == null) throw new ArgumentNullException("array");
            if (index < 0 || index > array.Length - Count)
                throw new ArgumentOutOfRangeException("index");
            IDictionaryEnumerator iterator = GetEnumerator();
            while (iterator.MoveNext()) array.SetValue(iterator.Entry, index++);
        }

        public virtual object Clone()
        {
            Hashtable copy = new Hashtable(comparer);
            foreach (KeyValuePair<object, object> item in entries) copy.Add(item.Key, item.Value);
            return copy;
        }

        public IDictionaryEnumerator GetEnumerator() { return new Enumerator(entries); }
        IEnumerator IEnumerable.GetEnumerator() { return GetEnumerator(); }

        private sealed class Enumerator : IDictionaryEnumerator
        {
            private readonly IEnumerator<KeyValuePair<object, object>> iterator;
            public Enumerator(Dictionary<object, object> dictionary)
            {
                iterator = ((IEnumerable<KeyValuePair<object, object>>)dictionary).GetEnumerator();
            }
            public bool MoveNext() { return iterator.MoveNext(); }
            public void Reset() { iterator.Reset(); }
            public object Key { get { return iterator.Current.Key; } }
            public object Value { get { return iterator.Current.Value; } }
            public DictionaryEntry Entry { get { return new DictionaryEntry(Key, Value); } }
            public object Current { get { return Entry; } }
        }
    }
}
