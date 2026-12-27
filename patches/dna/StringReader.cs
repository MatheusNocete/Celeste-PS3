using System;

namespace System.IO
{
    public class StringReader : TextReader
    {
        private string text;
        private int position;

        public StringReader(string s)
        {
            if (s == null) throw new ArgumentNullException("s");
            text = s;
        }

        protected override void Dispose(bool disposing)
        {
            text = null;
            base.Dispose(disposing);
        }

        public override int Peek()
        {
            if (text == null) throw new ObjectDisposedException("StringReader");
            return position < text.Length ? text[position] : -1;
        }

        public override int Read()
        {
            int value = Peek();
            if (value >= 0) ++position;
            return value;
        }

        public override string ReadToEnd()
        {
            if (text == null) throw new ObjectDisposedException("StringReader");
            string value = text.Substring(position);
            position = text.Length;
            return value;
        }

        public override string ReadLine()
        {
            if (Peek() < 0) return null;
            int start = position;
            while (position < text.Length)
            {
                char value = text[position++];
                if (value != '\r' && value != '\n') continue;
                string line = text.Substring(start, position - start - 1);
                if (value == '\r' && Peek() == '\n') ++position;
                return line;
            }
            return text.Substring(start);
        }
    }
}
