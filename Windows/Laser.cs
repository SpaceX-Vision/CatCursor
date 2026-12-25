using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;

internal static class Laser
{
    [StructLayout(LayoutKind.Sequential)]
    struct IconInfo
    {
        public int icon, x, y;
        public IntPtr mask, color;
    }

    [DllImport("user32")] static extern bool GetIconInfo(IntPtr icon, out IconInfo info);
    [DllImport("user32")] static extern IntPtr CreateIconIndirect(ref IconInfo info);
    [DllImport("user32")] static extern bool DestroyIcon(IntPtr icon);
    [DllImport("user32")] static extern bool SetSystemCursor(IntPtr cursor, int id);
    [DllImport("user32")] static extern int GetSystemMetrics(int index);
    [DllImport("gdi32")] static extern bool DeleteObject(IntPtr obj);
    [DllImport("user32")] static extern bool SystemParametersInfo(int action, int param, IntPtr value, int flags);

    // SPI_SETCURSORS reloads the user's scheme without writing to the registry.
    public static bool Restore() => SystemParametersInfo(0x57, 0, IntPtr.Zero, 0);

    public static void Apply(bool hidden)
    {
        int size = Math.Max(32, GetSystemMetrics(13));
        using var bitmap = new Bitmap(size, size);
        if (!hidden)
        {
            using var g = Graphics.FromImage(bitmap);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TranslateTransform(size / 2 + .5f, size / 2 + .5f);
            g.ScaleTransform(size / 32f, size / 32f);
            for (int r = 12; r > 5; --r)
            {
                using var glow = new SolidBrush(Color.FromArgb(30, 255, 12, 20));
                g.FillEllipse(glow, -r, -r, 2*r, 2*r);
            }
            g.FillEllipse(Brushes.White, -5, -5, 10, 10);
            g.FillEllipse(Brushes.Red, -3.5f, -3.5f, 7, 7);
            g.FillEllipse(Brushes.White, -1, -1, 2, 2);
        }
        var icon = bitmap.GetHicon();
        try
        {
            if (!GetIconInfo(icon, out var info)) throw new Exception("无法读取指针图像");
            try
            {
                info.icon = 0;
                info.x = info.y = size / 2;
                // SetSystemCursor consumes each handle. Applications can still use custom cursors.
                foreach (int id in new[] {32512,32513,32514,32515,32516,32642,32643,32644,32645,32646,32648,32649,32650,32651})
                {
                    var cursor = CreateIconIndirect(ref info);
                    if (cursor == IntPtr.Zero || !SetSystemCursor(cursor, id))
                        throw new Exception("无法设置 Windows 指针");
                }
            }
            finally { DeleteObject(info.mask); DeleteObject(info.color); }
        }
        finally { DestroyIcon(icon); }
    }
}
