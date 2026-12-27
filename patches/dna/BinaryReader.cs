using System;
using System.Text;

namespace System.IO
{
    public class BinaryWriter : IDisposable
    {
        private readonly Stream output;

        public BinaryWriter(Stream output)
        {
            if (output == null) throw new ArgumentNullException("output");
            if (!output.CanWrite) throw new ArgumentException("Stream must be writable.", "output");
            this.output = output;
        }

        public virtual void Write(byte value) { output.WriteByte(value); }
        public virtual void Write(ushort value)
        {
            Write((byte)value);
            Write((byte)(value >> 8));
        }
        public virtual void Write(uint value)
        {
            Write((ushort)value);
            Write((ushort)(value >> 16));
        }
        public void Dispose() { output.Close(); }
    }

    public class EndOfStreamException : IOException
    {
        public EndOfStreamException() : base("Attempted to read beyond the end of the stream.") { }
    }

    public class BinaryReader : IDisposable
    {
        private Stream input;
        private readonly Encoding encoding;

        public BinaryReader(Stream input) : this(input, Encoding.UTF8) { }

        public BinaryReader(Stream input, Encoding encoding)
        {
            if (input == null) throw new ArgumentNullException("input");
            if (encoding == null) throw new ArgumentNullException("encoding");
            if (!input.CanRead) throw new ArgumentException("Stream must be readable.", "input");
            this.input = input;
            this.encoding = encoding;
        }

        public virtual Stream BaseStream { get { return input; } }

        public virtual void Close() { Dispose(true); }

        public void Dispose() { Dispose(true); }

        protected virtual void Dispose(bool disposing)
        {
            Stream stream = input;
            input = null;
            if (disposing && stream != null) stream.Close();
        }

        public virtual byte ReadByte()
        {
            if (input == null) throw new ObjectDisposedException("BinaryReader");
            int value = input.ReadByte();
            if (value < 0) throw new EndOfStreamException();
            return (byte)value;
        }

        public virtual sbyte ReadSByte() { return unchecked((sbyte)ReadByte()); }
        public virtual char ReadChar()
        {
            int first = ReadByte();
            if (first < 128) return (char)first;
            int count;
            int value;
            if (first >= 0xc2 && first <= 0xdf) { count = 1; value = first & 31; }
            else if (first >= 0xe0 && first <= 0xef) { count = 2; value = first & 15; }
            else throw new IOException("Expected a single UTF-8 character.");
            int minimum = count == 1 ? 0x80 : 0x800;
            while (count-- > 0)
            {
                int next = ReadByte();
                if ((next & 0xc0) != 0x80) throw new IOException("Invalid UTF-8 continuation.");
                value = (value << 6) | (next & 63);
            }
            if (value < minimum || (value >= 0xd800 && value <= 0xdfff))
                throw new IOException("Invalid UTF-8 character.");
            return (char)value;
        }
        public virtual bool ReadBoolean() { return ReadByte() != 0; }
        public virtual ushort ReadUInt16() { return (ushort)(ReadByte() | (ReadByte() << 8)); }
        public virtual short ReadInt16() { return unchecked((short)ReadUInt16()); }
        public virtual uint ReadUInt32() { return (uint)ReadUInt16() | ((uint)ReadUInt16() << 16); }
        public virtual int ReadInt32() { return unchecked((int)ReadUInt32()); }
        public virtual ulong ReadUInt64() { return (ulong)ReadUInt32() | ((ulong)ReadUInt32() << 32); }
        public virtual long ReadInt64() { return unchecked((long)ReadUInt64()); }
        public virtual unsafe float ReadSingle() { uint bits = ReadUInt32(); return *(float*)&bits; }
        public virtual unsafe double ReadDouble() { ulong bits = ReadUInt64(); return *(double*)&bits; }

        public virtual int Read(byte[] buffer, int index, int count)
        {
            if (input == null) throw new ObjectDisposedException("BinaryReader");
            return input.Read(buffer, index, count);
        }

        public virtual byte[] ReadBytes(int count)
        {
            if (count < 0) throw new ArgumentOutOfRangeException("count");
            byte[] bytes = new byte[count];
            int read = 0;
            while (read < count)
            {
                int received = Read(bytes, read, count - read);
                if (received == 0) break;
                read += received;
            }
            if (read == count) return bytes;
            byte[] result = new byte[read];
            Array.Copy(bytes, 0, result, 0, read);
            return result;
        }

        protected int Read7BitEncodedInt()
        {
            uint value = 0;
            for (int shift = 0; shift <= 28; shift += 7)
            {
                byte next = ReadByte();
                if (shift == 28 && next > 15) throw new FormatException("Invalid 7-bit integer.");
                value |= (uint)(next & 127) << shift;
                if (next < 128) return unchecked((int)value);
            }
            throw new FormatException("Invalid 7-bit integer.");
        }

        public virtual string ReadString()
        {
            int length = Read7BitEncodedInt();
            if (length < 0) throw new IOException("Invalid string length.");
            byte[] bytes = ReadBytes(length);
            if (bytes.Length != length) throw new EndOfStreamException();
            return encoding.GetString(bytes);
        }
    }
}
