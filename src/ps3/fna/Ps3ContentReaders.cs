using System;

namespace Microsoft.Xna.Framework.Content
{
    internal static class Ps3ContentReaders
    {
        internal static ContentTypeReader Create(string name)
        {
            const string prefix = "Microsoft.Xna.Framework.Content.";
            if (name.Length < prefix.Length || name.Substring(0, prefix.Length) != prefix)
                throw new ContentLoadException("Unsupported PS3 XNB reader: " + name);

            int comma = name.IndexOf(',');
            string identifier = name.Substring(prefix.Length,
                (comma < 0 ? name.Length : comma) - prefix.Length);
            switch (identifier)
            {
                case "SpriteFontReader": return new SpriteFontReader();
                case "Texture2DReader": return new Texture2DReader();
                case "RectangleReader": return new RectangleReader();
                case "CharReader": return new CharReader();
                case "EffectReader": return new EffectReader();
                case "Vector3Reader": return new Vector3Reader();
                case "ListReader`1[[Microsoft.Xna.Framework.Rectangle": return new ListReader<Rectangle>();
                case "ListReader`1[[System.Char": return new ListReader<char>();
                case "ListReader`1[[Microsoft.Xna.Framework.Vector3": return new ListReader<Vector3>();
                default: throw new ContentLoadException("Unsupported PS3 XNB reader: " + name);
            }
        }
    }
}
