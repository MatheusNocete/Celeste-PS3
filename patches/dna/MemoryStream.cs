using System;

namespace System.IO
{
    public class MemoryStream : Stream
    {
        private byte[] data;
        private readonly int start;
        private readonly bool writable;
        private readonly bool visible;
        private readonly bool expandable;
        private int length;
        private int position;
        private bool open = true;

        public MemoryStream() : this(0) { }
        public MemoryStream(int capacity)
        {
            if (capacity < 0) throw new ArgumentOutOfRangeException("capacity");
            data = new byte[capacity];
            writable = visible = expandable = true;
        }
        public MemoryStream(byte[] buffer) : this(buffer, true) { }
        public MemoryStream(byte[] buffer, bool writable)
            : this(buffer, 0, buffer == null ? 0 : buffer.Length, writable, false) { }
        public MemoryStream(byte[] buffer, int index, int count)
            : this(buffer, index, count, true, false) { }
        public MemoryStream(byte[] buffer, int index, int count, bool writable)
            : this(buffer, index, count, writable, false) { }
        public MemoryStream(byte[] buffer, int index, int count, bool writable, bool publiclyVisible)
        {
            CheckRange(buffer, index, count);
            data = buffer;
            start = index;
            length = count;
            this.writable = writable;
            visible = publiclyVisible;
        }

        public override bool CanRead { get { return open; } }
        public override bool CanSeek { get { return open; } }
        public override bool CanWrite { get { return open && writable; } }
        public override long Length { get { CheckOpen(); return length; } }
        public override long Position
        {
            get { CheckOpen(); return position; }
            set
            {
                CheckOpen();
                if (value < 0 || value > Int32.MaxValue - start)
                    throw new ArgumentOutOfRangeException("value");
                position = (int)value;
            }
        }

        public byte[] GetBuffer()
        {
            if (!visible) throw new InvalidOperationException("Stream buffer is private.");
            return data;
        }

        public byte[] ToArray()
        {
            byte[] result = new byte[length];
            Array.Copy(data, start, result, 0, length);
            return result;
        }

        public override void Flush() { }

        public override int Read(byte[] buffer, int offset, int count)
        {
            CheckOpen();
            CheckRange(buffer, offset, count);
            int available = length - position;
            if (available <= 0) return 0;
            if (count > available) count = available;
            Array.Copy(data, start + position, buffer, offset, count);
            position += count;
            return count;
        }

        public override long Seek(long offset, SeekOrigin origin)
        {
            CheckOpen();
            int basis;
            switch (origin)
            {
                case SeekOrigin.Begin: basis = 0; break;
                case SeekOrigin.Current: basis = position; break;
                case SeekOrigin.End: basis = length; break;
                default: throw new ArgumentException("Invalid seek origin.", "origin");
            }
            if (offset < -basis || offset > Int32.MaxValue - start - basis)
                throw new IOException("Seek outside the stream range.");
            position = basis + (int)offset;
            return start + position;
        }

        public override void SetLength(long value)
        {
            CheckWritable();
            if (value < 0 || value > Int32.MaxValue - start)
                throw new ArgumentOutOfRangeException("value");
            Extend((int)value);
            length = (int)value;
            if (position > length) position = length;
        }

        public override void Write(byte[] buffer, int offset, int count)
        {
            CheckWritable();
            CheckRange(buffer, offset, count);
            if (count > Int32.MaxValue - start - position)
                throw new IOException("Stream too long.");
            int end = position + count;
            Extend(end);
            Array.Copy(buffer, offset, data, start + position, count);
            position = end;
            if (end > length) length = end;
        }

        protected override void Dispose(bool disposing) { open = false; }

        private void Extend(int end)
        {
            if (end > data.Length - start)
            {
                if (!expandable) throw new NotSupportedException("Stream has fixed capacity.");
                int growth = data.Length <= Int32.MaxValue / 2 ? data.Length * 2 : end;
                byte[] replacement = new byte[Math.Max(end, Math.Max(256, growth))];
                Array.Copy(data, 0, replacement, 0, length);
                data = replacement;
            }
            if (end > length) Array.Clear(data, start + length, end - length);
        }

        private void CheckOpen()
        {
            if (!open) throw new ObjectDisposedException("MemoryStream");
        }

        private void CheckWritable()
        {
            CheckOpen();
            if (!writable) throw new NotSupportedException("Stream is read-only.");
        }

        private static void CheckRange(byte[] buffer, int offset, int count)
        {
            if (buffer == null) throw new ArgumentNullException("buffer");
            if (offset < 0 || count < 0 || offset > buffer.Length - count)
                throw new ArgumentOutOfRangeException("offset");
        }
    }
}
