using System;
using System.Text;

namespace System.IO
{
    public abstract class TextWriter : MarshalByRefObject, IDisposable
    {
        public static readonly TextWriter Null = new NullWriter();
        protected char[] CoreNewLine = Characters(Environment.NewLine);
        public abstract Encoding Encoding { get; }
        public virtual string NewLine
        {
            get { return new string(CoreNewLine); }
            set { CoreNewLine = Characters(value ?? Environment.NewLine); }
        }
        public virtual void Close() { Dispose(true); }
        public void Dispose() { Dispose(true); }
        protected virtual void Dispose(bool disposing) { }
        public virtual void Flush() { }
        public virtual void Write(char value) { }
        public virtual void Write(string value)
        {
            if (value != null) Write(Characters(value), 0, value.Length);
        }
        public virtual void Write(char[] buffer, int index, int count)
        {
            if (buffer == null) throw new ArgumentNullException("buffer");
            if (index < 0 || count < 0 || index > buffer.Length - count)
                throw new ArgumentOutOfRangeException("index");
            for (int i = 0; i < count; ++i) Write(buffer[index + i]);
        }
        public virtual void WriteLine() { Write(CoreNewLine, 0, CoreNewLine.Length); }
        public virtual void WriteLine(string value) { Write(value); WriteLine(); }
        public virtual void WriteLine(object value) { WriteLine(value == null ? null : value.ToString()); }

        private static char[] Characters(string value)
        {
            char[] chars = new char[value.Length];
            for (int i = 0; i < chars.Length; ++i) chars[i] = value[i];
            return chars;
        }

        private sealed class NullWriter : TextWriter
        {
            public override Encoding Encoding { get { return Encoding.UTF8; } }
        }
    }
}
