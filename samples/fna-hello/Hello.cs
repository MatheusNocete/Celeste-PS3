using System.Runtime.InteropServices;
using Microsoft.Xna.Framework;

public static class Hello
{
    [DllImport("FnaHello", CharSet = CharSet.Ansi)]
    private static extern int Show(string text, int xPercent, int yPercent, int backgroundBlue);

    public static int Main()
    {
        int center = MathHelper.Clamp(50, 0, 100);
        int blue = MathHelper.Clamp(195, 0, 255);
        return Show("Hello World", center, center, blue);
    }
}
