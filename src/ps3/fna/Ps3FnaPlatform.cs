using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using Microsoft.Xna.Framework.Graphics;
using Microsoft.Xna.Framework.Input;
using Microsoft.Xna.Framework.Input.Touch;

namespace Microsoft.Xna.Framework
{
    internal static class Ps3FnaPlatform
    {
        private const string ScreenName = "PS3";
        private static int width;
        private static int height;

        [DllImport("__Internal", EntryPoint = "ps3_open_display")]
        private static extern int OpenDisplay();

        [DllImport("__Internal", EntryPoint = "ps3_close_display")]
        private static extern void CloseDisplay();

        [DllImport("__Internal", EntryPoint = "ps3_fna_allocate")]
        public static extern IntPtr Allocate(int size);

        [DllImport("__Internal", EntryPoint = "ps3_fna_free")]
        public static extern void Free(IntPtr memory);

        [DllImport("FNA3D", CallingConvention = CallingConvention.Cdecl)]
        private static extern void FNA3D_Ps3PollSystem();

        [DllImport("FNA3D", CallingConvention = CallingConvention.Cdecl)]
        private static extern int FNA3D_Ps3ReadPad(int index, out int buttons, out uint axes, out int packet);

        public static GameWindow CreateWindow()
        {
            int dimensions = OpenDisplay();
            if (dimensions == 0)
                throw new InvalidOperationException("PSGL could not create the display.");
            width = (dimensions >> 16) & 65535;
            height = dimensions & 65535;
            return new FNAWindow(new IntPtr(1), ScreenName);
        }

        public static void DisposeWindow(GameWindow window) { CloseDisplay(); }
        public static Rectangle GetWindowBounds(IntPtr window) { return new Rectangle(0, 0, width, height); }
        public static bool IsWindowResizable(IntPtr window) { return false; }
        public static bool IsWindowBorderless(IntPtr window) { return true; }
        public static void SetWindowResizable(IntPtr window, bool value) { }
        public static void SetWindowBorderless(IntPtr window, bool value) { }
        public static void SetWindowTitle(IntPtr window, string title) { }
        public static void SetMouseVisible(bool visible) { }
        public static string GetStorageRoot() { return "/app_home/"; }
        public static bool NeedsPlatformMainLoop() { return false; }
        public static bool SupportsOrientationChanges() { return false; }
        public static TouchPanelCapabilities GetTouchCapabilities() { return new TouchPanelCapabilities(); }

        public static void PollEvents(Game game, ref GraphicsAdapter adapter, bool[] textInputControlDown,
            ref bool textInputSuppress)
        {
            FNA3D_Ps3PollSystem();
        }

        public static void GetMouseState(IntPtr window, out int x, out int y, out ButtonState left,
            out ButtonState middle, out ButtonState right, out ButtonState x1, out ButtonState x2)
        {
            x = y = 0;
            left = middle = right = x1 = x2 = ButtonState.Released;
        }

        public static GamePadState GetGamePadState(int index, GamePadDeadZone deadZone)
        {
            int buttons, packet;
            uint axes;
            if (FNA3D_Ps3ReadPad(index, out buttons, out axes, out packet) == 0)
                return new GamePadState();

            var left = new Vector2(PadAxis(axes, 0), -PadAxis(axes, 8));
            var right = new Vector2(PadAxis(axes, 16), -PadAxis(axes, 24));
            var state = new GamePadState(
                new GamePadThumbSticks(left, right, deadZone),
                new GamePadTriggers((buttons & (int)Buttons.LeftTrigger) != 0 ? 1f : 0f,
                    (buttons & (int)Buttons.RightTrigger) != 0 ? 1f : 0f),
                new GamePadButtons((Buttons)buttons),
                new GamePadDPad(PadButton(buttons, Buttons.DPadUp), PadButton(buttons, Buttons.DPadDown),
                    PadButton(buttons, Buttons.DPadLeft), PadButton(buttons, Buttons.DPadRight)));
            state.PacketNumber = packet;
            return state;
        }

        public static GamePadCapabilities GetGamePadCapabilities(int index)
        {
            int buttons, packet;
            uint axes;
            return new GamePadCapabilities
            {
                IsConnected = FNA3D_Ps3ReadPad(index, out buttons, out axes, out packet) != 0
            };
        }

        private static float PadAxis(uint axes, int shift)
        {
            int centered = (int)((axes >> shift) & 255) - 128;
            return centered / (centered < 0 ? 128f : 127f);
        }

        private static ButtonState PadButton(int buttons, Buttons flag)
        {
            return (buttons & (int)flag) != 0 ? ButtonState.Pressed : ButtonState.Released;
        }

        public static void ApplyWindowChanges(IntPtr window, int width, int height,
            bool fullscreen, string screen, ref string appliedScreen)
        {
            // Display output stays fixed. FNA handles the back buffer size separately.
            appliedScreen = ScreenName;
        }

        public static void ScaleForWindow(IntPtr window, bool invert, ref int width, ref int height) { }

        public static GraphicsAdapter RegisterGame(Game game) { return GraphicsAdapter.DefaultAdapter; }
        public static void UnregisterGame(Game game) { }

        public static DisplayMode GetCurrentDisplayMode(int adapter)
        {
            return new DisplayMode(width, height, SurfaceFormat.Color);
        }

        public static GraphicsAdapter[] GetGraphicsAdapters()
        {
            var modes = new List<DisplayMode>();
            modes.Add(GetCurrentDisplayMode(0));
            return new[] { new GraphicsAdapter(new DisplayModeCollection(modes), ScreenName, "PSGL") };
        }
    }
}
