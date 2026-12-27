using System;

namespace System.Collections
{
    public sealed class BitArray
    {
        private readonly int length;
        private readonly int[] words;

        public BitArray(int length)
        {
            if (length < 0) throw new ArgumentOutOfRangeException("length");
            this.length = length;
            words = new int[(length >> 5) + ((length & 31) == 0 ? 0 : 1)];
        }

        public bool this[int index]
        {
            get
            {
                CheckIndex(index);
                return (words[index >> 5] & (1 << (index & 31))) != 0;
            }
            set
            {
                CheckIndex(index);
                int mask = 1 << (index & 31);
                if (value) words[index >> 5] |= mask;
                else words[index >> 5] &= ~mask;
            }
        }

        private void CheckIndex(int index)
        {
            if (index < 0 || index >= length) throw new ArgumentOutOfRangeException("index");
        }

        public bool Get(int index) { return this[index]; }
    }
}
