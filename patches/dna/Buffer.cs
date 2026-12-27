namespace System {
    public static class Buffer {
        public static void BlockCopy(Array source, int sourceOffset, Array destination,
                int destinationOffset, int count) {
            if (source == null) throw new ArgumentNullException("source");
            if (destination == null) throw new ArgumentNullException("destination");
            if (sourceOffset < 0) throw new ArgumentOutOfRangeException("sourceOffset");
            if (destinationOffset < 0) throw new ArgumentOutOfRangeException("destinationOffset");
            if (count < 0) throw new ArgumentOutOfRangeException("count");
            if (!(source is byte[]) || !(destination is byte[]))
                throw new NotSupportedException("Diagnostic Buffer.BlockCopy requires byte arrays.");
            if (sourceOffset > source.Length - count || destinationOffset > destination.Length - count)
                throw new ArgumentException("BlockCopy exceeds the array bounds.");
            Array.Copy(source, sourceOffset, destination, destinationOffset, count);
        }
    }
}
