using System;
using System.IO;
using System.Runtime.InteropServices;

namespace Microsoft.Xna.Framework.Graphics
{
    internal static class Ps3ImageLoader
    {
        [DllImport("FNA3D", CallingConvention = CallingConvention.Cdecl)]
        private static extern IntPtr FNA3D_DecodePng(IntPtr input, int length,
            out int width, out int height, out int byteCount);

        internal static IntPtr Decode(Stream stream, out int width, out int height, out int byteCount)
        {
            width = height = byteCount = 0;
            long remaining = stream.Length - stream.Position;
            if (remaining <= 0 || remaining > Int32.MaxValue) return IntPtr.Zero;

            byte[] input = new byte[(int)remaining];
            for (int offset = 0; offset < input.Length;)
            {
                int count = stream.Read(input, offset, input.Length - offset);
                if (count == 0) return IntPtr.Zero;
                offset += count;
            }

            GCHandle pinned = GCHandle.Alloc(input, GCHandleType.Pinned);
            try
            {
                return FNA3D_DecodePng(pinned.AddrOfPinnedObject(), input.Length,
                    out width, out height, out byteCount);
            }
            finally
            {
                pinned.Free();
            }
        }
    }
}
