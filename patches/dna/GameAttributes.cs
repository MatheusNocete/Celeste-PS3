using System;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Text;

namespace Platform
{
    internal static class GameAttributes
    {
        private static readonly object[] Empty = new object[0];

        [MethodImpl(MethodImplOptions.InternalCall)]
        private static extern byte[] ReadType(Type owner, Type attribute);

        [MethodImpl(MethodImplOptions.InternalCall)]
        private static extern byte[] ReadMethod(object owner, Type attribute);

        internal static object[] Pooled(Type owner)
        {
            byte[] blob = ReadType(owner, typeof(Monocle.Pooled));
            if (blob == null) return Empty;
            Validate(blob, 2);
            return new object[] { new Monocle.Pooled() };
        }

        internal static object[] Tracked(Type owner)
        {
            byte[] blob = ReadType(owner, typeof(Monocle.Tracked));
            if (blob == null) return Empty;
            Validate(blob, 3);
            return new object[] { new Monocle.Tracked(blob[2] != 0) };
        }

        internal static object[] Command(MethodInfo owner)
        {
            byte[] blob = ReadMethod(owner, typeof(Monocle.Command));
            if (blob == null) return Empty;
            if (blob.Length < 4 || blob[0] != 1 || blob[1] != 0)
                throw new FormatException("Invalid command attribute.");
            int offset = 2;
            string name = ReadString(blob, ref offset);
            string help = ReadString(blob, ref offset);
            Validate(blob, offset);
            return new object[] { new Monocle.Command(name, help) };
        }

        private static void Validate(byte[] blob, int offset)
        {
            if (offset != blob.Length - 2 || blob[0] != 1 || blob[1] != 0 ||
                blob[offset] != 0 || blob[offset + 1] != 0)
                throw new FormatException("Invalid custom attribute.");
        }

        private static string ReadString(byte[] blob, ref int offset)
        {
            int end = blob.Length - 2;
            if (offset >= end) throw new FormatException("Missing attribute string.");
            int size = blob[offset++];
            if (size == 255) return null;
            if ((size & 0xc0) == 0x80 && offset < end)
                size = ((size & 0x3f) << 8) | blob[offset++];
            else if ((size & 0xe0) == 0xc0 && offset <= end - 3)
            {
                size = ((size & 0x1f) << 24) | (blob[offset] << 16) |
                    (blob[offset + 1] << 8) | blob[offset + 2];
                offset += 3;
            }
            else if (size >= 128)
                throw new FormatException("Invalid attribute string length.");
            if (size > end - offset) throw new FormatException("Truncated attribute string.");
            string value = Encoding.UTF8.GetString(blob, offset, size);
            offset += size;
            return value;
        }
    }
}
