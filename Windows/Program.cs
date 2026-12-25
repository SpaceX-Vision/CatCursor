using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;
using Forms = System.Windows.Forms;
using Point = System.Drawing.Point;

internal sealed class CatWindow : Window
{
    delegate IntPtr MouseProc(int code, IntPtr message, IntPtr data);
    [StructLayout(LayoutKind.Sequential)]
    struct CursorInfo
    {
        public int Size;
        public int Flags;
        public IntPtr Cursor;
        public Point Position;
    }
    [DllImport("user32")] static extern IntPtr SetWindowsHookEx(int type, MouseProc proc, IntPtr module, int thread);
    [DllImport("kernel32")] static extern IntPtr GetModuleHandle(string? name);
    [DllImport("user32")] static extern bool UnhookWindowsHookEx(IntPtr hook);
    [DllImport("user32")] static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr message, IntPtr data);
    [DllImport("user32")] static extern int GetWindowLong(IntPtr window, int index);
    [DllImport("user32")] static extern int SetWindowLong(IntPtr window, int index, int style);
    [DllImport("user32")] static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int w, int h, int flags);
    [DllImport("user32")] static extern short GetAsyncKeyState(int key);
    [DllImport("user32")] static extern bool GetCursorInfo(ref CursorInfo info);
    [DllImport("user32", EntryPoint = "LoadCursorW")] static extern IntPtr LoadCursor(IntPtr instance, IntPtr name);
    [DllImport("user32")] static extern bool DrawIconEx(IntPtr dc, int x, int y, IntPtr cursor, int width, int height, int step, IntPtr brush, int flags);
    delegate bool EnumWindowsProc(IntPtr window, IntPtr parameter);
    [DllImport("user32")] static extern bool EnumWindows(EnumWindowsProc callback, IntPtr parameter);
    [DllImport("user32")] static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
    [DllImport("user32", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr window, StringBuilder className, int maxCount);
    static readonly int[] SystemCursorIds = {
        32512, 32513, 32514, 32515, 32516, 32642, 32643, 32644, 32645, 32646, 32648, 32649, 32650, 32651
    };

    static readonly string folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "CatCursor");
    static readonly string settings = Path.Combine(folder, "preferences.txt");
    static string Signal(int pid) => @"Local\CatCursor.Active." + pid;
    readonly EventWaitHandle active = new(false, EventResetMode.ManualReset, Signal(Environment.ProcessId));
    readonly WebView2CompositionControl view = new() { DefaultBackgroundColor = Color.Transparent, IsHitTestVisible = false };
    readonly Forms.NotifyIcon tray = new();
    readonly Forms.ContextMenuStrip menu = new();
    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(12) };
    readonly MouseProc callback;
    readonly bool test;
    IntPtr handle, hook;
    Rectangle bounds;
    Point? origin, previous;
    string coat = "black";
    int size = 78;
    int sleepAfterTenths = 10;
    bool paused, systemHidden, flyoutHidden, hidden, dragging, ready, drawn, closing, firstReveal = true;
    long nextSystemCheck;
    bool[]? systemTextCursorShape;
    bool[]? appliedCursorShape;
    IntPtr cachedForeignCursor;
    bool cachedForeignIsText;
    long cachedForeignAt;
    long nextPointerCheck;
    long nextTopmostCheck;
    long nextWebViewCheck;
    uint webViewProcessId;
    IntPtr webViewWindow;
    Process? guard;

    [STAThread]
    static int Main(string[] args)
    {
        if (args is ["--restore"]) return Laser.Restore() ? 0 : 1;
        if (args is ["--guard", var id])
        {
            int pid = int.Parse(id);
            try
            {
                using var signal = EventWaitHandle.OpenExisting(Signal(pid));
                using var parent = Process.GetProcessById(pid);
                using var started = EventWaitHandle.OpenExisting(Signal(pid) + ".Ready");
                started.Set();
                parent.WaitForExit();
                if (signal.WaitOne(0)) Laser.Restore();
                return 0;
            }
            catch { return 1; }
        }
        using var mutex = new Mutex(true, @"Local\CatCursor.Windows", out bool first);
        if (!first) return 2;
        Directory.CreateDirectory(folder);
        var app = new Application();
        var window = new CatWindow(args is ["--self-test"]);
        app.DispatcherUnhandledException += (_, e) => { e.Handled = true; window.Fail(e.Exception.ToString()); };
        try { return app.Run(window); }
        finally { window.Restore(); }
    }

    CatWindow(bool test)
    {
        this.test = test;
        callback = Mouse;
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        AllowsTransparency = true;
        Background = System.Windows.Media.Brushes.Transparent;
        Topmost = true;
        ShowInTaskbar = ShowActivated = Focusable = false;
        Content = view;
        Width = Height = 300;
        SourceInitialized += (_, _) => {
            handle = new WindowInteropHelper(this).Handle;
            // WS_EX_TRANSPARENT | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW
            SetWindowLong(handle, -20, GetWindowLong(handle, -20) | 0x080000A0);
            Position(Forms.Cursor.Position);
        };
        Loaded += Start;
        timer.Tick += (_, _) => Refresh();
        Closing += (_, _) => {
            closing = true;
            timer.Stop();
            if (hook != IntPtr.Zero) UnhookWindowsHookEx(hook);
            Restore();
            tray.Dispose();
            menu.Dispose();
            view.Dispose();
        };
    }

    void Restore()
    {
        if (active.WaitOne(0) && Laser.Restore()) active.Reset();
    }

    void Fail(string error)
    {
        if (closing) return;
        Restore();
        if (test) File.WriteAllText(Path.Combine(folder, "test.log"), error);
        else MessageBox.Show(error, "猫猫光标");
        Application.Current.Shutdown(1);
    }

    static string Script(string name)
    {
        using var reader = new StreamReader(Assembly.GetExecutingAssembly().GetManifestResourceStream(name + ".js")!);
        return "<script>" + reader.ReadToEnd() + "</script>";
    }

    async void Start(object sender, RoutedEventArgs args)
    {
        if (File.Exists(settings))
        {
            var saved = File.ReadAllLines(settings);
            if (saved.Length >= 2 && int.TryParse(saved[1], out int s) && s is 55 or 78 or 116)
                (coat, size) = (saved[0] == "orange" ? "orange" : "black", s);
            if (saved.Length >= 3 && int.TryParse(saved[2], out int sleep) && sleep is >= 10 and <= 600)
                sleepAfterTenths = sleep;
        }
        tray.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Environment.ProcessPath!);
        tray.Text = "猫猫光标";
        tray.ContextMenuStrip = menu;
        tray.DoubleClick += (_, _) => Toggle();
        tray.Visible = true;
        BuildMenu();
        var env = await CoreWebView2Environment.CreateAsync(null, Path.Combine(folder, "WebView2"));
        if (closing) return;
        await view.EnsureCoreWebView2Async(env);
        if (closing) return;
        var web = view.CoreWebView2;
        webViewProcessId = (uint)web.BrowserProcessId;
        EnsureWebViewPassThrough();
        web.Settings.AreDevToolsEnabled = web.Settings.AreDefaultContextMenusEnabled = false;
        web.ProcessFailed += (_, e) => Fail("WebView2 运行异常 " + e.ProcessFailedKind);
        web.WebMessageReceived += (_, e) => Status(e.TryGetWebMessageAsString());
        web.NavigateToString("""
            <!doctype html><meta charset="utf-8">
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'">
            <style>body{margin:0;overflow:hidden}canvas{position:absolute;width:300px;height:300px;pointer-events:none}</style>
            <canvas></canvas>
            <script>
            window.webkit = {messageHandlers:{status:{postMessage: m => chrome.webview.postMessage(m)}}};
            window.addEventListener('resize', () => {stopCat(); chrome.webview.postMessage('resize')});
            window.chrome.webview.addEventListener('message', e => {
                if (e.data === 'stop') stopCat();
                else if (Array.isArray(e.data) && e.data[0] === 'sleep') setSleepAfter(e.data[1]);
                else input(...e.data);
            });
            </script>
            """ + Script("cat") + Script("yarn") + Script("lick-paw") + Script("ear-scratch") + Script("speechless") + Script("desktop"));
    }

    void Status(string message)
    {
        if (closing) return;
        if (message == "ready")
        {
            ready = true;
            if (test) { Test(); return; }
            CaptureSystemTextCursor();
            ApplySleepTime();
            using var started = new EventWaitHandle(false, EventResetMode.ManualReset, Signal(Environment.ProcessId) + ".Ready");
            guard = Process.Start(Environment.ProcessPath!, "--guard " + Environment.ProcessId)!;
            guard.Exited += (_, _) => Dispatcher.BeginInvoke(() => Fail("指针恢复进程已退出"));
            guard.EnableRaisingEvents = true;
            if (!started.WaitOne(5000)) { Fail("指针恢复进程启动超时"); return; }
            hook = SetWindowsHookEx(14, callback, GetModuleHandle(null), 0);
            if (hook == IntPtr.Zero) { Fail("无法监听鼠标"); return; }
            timer.Start();
            Refresh();
        }
        else if (message == "resize")
        {
            previous = null;
            if (ready && !test && !hidden) Move(Forms.Cursor.Position);
        }
        else if (message == "drawn")
        {
            drawn = true;
            if (!test && !hidden && !active.WaitOne(0)) Apply();
        }
        else if (message.StartsWith("fps "))
        {
            tray.Text = "猫猫光标 · " + message;
        }
        else Fail(message);
    }

    void Apply()
    {
        if (guard == null || guard.HasExited) throw new Exception("指针恢复进程未就绪");
        active.Set();
        Laser.Apply(dragging);
        if (!dragging) CaptureAppliedCursor();
        nextPointerCheck = 0;
    }

    void BuildMenu()
    {
        menu.Items.Clear();
        void Choice(string text, string c, int s, bool selected)
        {
            var item = new Forms.ToolStripMenuItem(text) { Checked = selected };
            item.Click += (_, _) => {
                coat = c;
                size = s;
                SaveSettings();
                previous = null;
                BuildMenu();
            };
            menu.Items.Add(item);
        }
        Choice("黑猫", "black", size, coat == "black");
        Choice("橘猫", "orange", size, coat == "orange");
        menu.Items.Add(new Forms.ToolStripSeparator());
        foreach (var (text, s) in new[] { ("小",55), ("中",78), ("大",116) })
            Choice(text, coat, s, size == s);
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add("入睡时间", null, (_, _) => ChooseSleepTime());
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add(paused ? "恢复猫猫光标" : "暂停并恢复系统指针", null, (_, _) => Toggle());
        menu.Items.Add("退出", null, (_, _) => Close());
    }

    void SaveSettings()
    {
        File.WriteAllLines(settings, new[] { coat, size.ToString(), sleepAfterTenths.ToString() });
    }

    void ApplySleepTime()
    {
        if (!ready) return;
        view.CoreWebView2.PostWebMessageAsJson(
            JsonSerializer.Serialize(new object[] { "sleep", sleepAfterTenths / 10.0 }));
    }

    void ChooseSleepTime()
    {
        using var dialog = new Forms.Form {
            Text = "入睡时间",
            FormBorderStyle = Forms.FormBorderStyle.FixedDialog,
            StartPosition = Forms.FormStartPosition.CenterScreen,
            MaximizeBox = false,
            MinimizeBox = false,
            TopMost = true,
            ClientSize = new System.Drawing.Size(360, 180)
        };
        var label = new Forms.Label {
            Text = "请输入 1 到 60 秒（超过 60 自动按 60）：",
            AutoSize = true,
            Location = new Point(24, 24)
        };
        var input = new Forms.NumericUpDown {
            Minimum = 1,
            Maximum = 60,
            DecimalPlaces = 0,
            Value = Math.Clamp((sleepAfterTenths + 5) / 10, 1, 60),
            Location = new Point(120, 60),
            Width = 120,
            TextAlign = Forms.HorizontalAlignment.Center
        };
        var ok = new Forms.Button {
            Text = "确定",
            DialogResult = Forms.DialogResult.OK,
            Location = new Point(100, 125),
            Width = 84
        };
        var cancel = new Forms.Button {
            Text = "取消",
            DialogResult = Forms.DialogResult.Cancel,
            Location = new Point(205, 125),
            Width = 84
        };
        bool correcting = false;
        input.KeyPress += (_, e) => {
            if (!char.IsControl(e.KeyChar) && !char.IsDigit(e.KeyChar)) e.Handled = true;
        };
        input.TextChanged += (_, _) => {
            if (correcting || !int.TryParse(input.Text.Trim(), out int typed)) return;
            if (typed > 60)
            {
                correcting = true;
                input.Value = 60;
                input.Select(0, input.Text.Length);
                correcting = false;
            }
        };
        dialog.Controls.AddRange(new Forms.Control[] { label, input, ok, cancel });
        dialog.AcceptButton = ok;
        dialog.CancelButton = cancel;
        if (dialog.ShowDialog() != Forms.DialogResult.OK) return;
        sleepAfterTenths = (int)input.Value * 10;
        SaveSettings();
        ApplySleepTime();
        BuildMenu();
    }

    void Toggle()
    {
        if (test) return;
        paused = !paused;
        nextSystemCheck = 0;
        Refresh();
        BuildMenu();
    }

    void Refresh()
    {
        if (closing) return;
        if (!test && Environment.TickCount64 >= nextSystemCheck)
        {
            nextSystemCheck = Environment.TickCount64 + 150;
            bool? detected = DetectSystemHidden();
            if (detected.HasValue) systemHidden = detected.Value;
            flyoutHidden = IsShellFlyoutOpen();
        }
        bool shouldHide = paused || systemHidden || flyoutHidden;
        if (shouldHide != hidden)
        {
            hidden = shouldHide;
            dragging = false;
            previous = origin = null;
            if (hidden)
            {
                Restore();
                if (ready) view.CoreWebView2.PostWebMessageAsString("stop");
                Hide();
            }
            else
            {
                firstReveal = false;
                Show();
                if (ready)
                {
                    Send(Forms.Cursor.Position, "appear");
                    if (drawn) Apply();
                }
            }
        }
        else if (!hidden && ready && !test)
        {
            if (firstReveal)
            {
                firstReveal = false;
                Send(Forms.Cursor.Position, "appear");
                if (drawn) Apply();
            }
            else Move(Forms.Cursor.Position);
        }
        if (!hidden && ready && !test) EnsurePointerApplied();
        if (!hidden && ready && Environment.TickCount64 >= nextWebViewCheck)
        {
            nextWebViewCheck = Environment.TickCount64 + 500;
            EnsureWebViewPassThrough();
        }
        if (!hidden && ready && !test && Environment.TickCount64 >= nextTopmostCheck)
        {
            nextTopmostCheck = Environment.TickCount64 + 150;
            SetWindowPos(handle, new IntPtr(-1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010 | 0x0200);
        }
    }

    void EnsureWebViewPassThrough()
    {
        if (webViewProcessId == 0) return;
        if (webViewWindow != IntPtr.Zero && IsWindowVisible(webViewWindow))
        {
            ApplyWebViewPassThrough(webViewWindow);
            return;
        }
        webViewWindow = IntPtr.Zero;
        EnumWindows((window, _) => {
            GetWindowThreadProcessId(window, out uint processId);
            if (processId != webViewProcessId || !IsWindowVisible(window)) return true;
            var className = new StringBuilder(64);
            if (GetClassName(window, className, className.Capacity) == 0 ||
                className.ToString() != "Chrome_WidgetWin_1") return true;
            webViewWindow = window;
            ApplyWebViewPassThrough(window);
            return false;
        }, IntPtr.Zero);
    }

    static void ApplyWebViewPassThrough(IntPtr window)
    {
        const int extendedStyle = -20;
        const int transparent = 0x20;
        int style = GetWindowLong(window, extendedStyle);
        if ((style & transparent) == 0)
            SetWindowLong(window, extendedStyle, style | transparent);
    }

    bool? DetectSystemHidden()
    {
        var cursor = new CursorInfo { Size = Marshal.SizeOf<CursorInfo>() };
        if (!GetCursorInfo(ref cursor)) return null;
        if (IsSystemCursor(cursor.Cursor)) return false;
        if (cursor.Cursor == cachedForeignCursor &&
            Environment.TickCount64 - cachedForeignAt < 1000) return !cachedForeignIsText;
        if (!LooksLikeSystemTextCursor(cursor.Cursor, out bool isText)) return null;
        cachedForeignCursor = cursor.Cursor;
        cachedForeignIsText = isText;
        cachedForeignAt = Environment.TickCount64;
        return !cachedForeignIsText;
    }

    static bool IsShellFlyoutOpen()
    {
        var processes = new System.Collections.Generic.HashSet<uint>();
        foreach (string name in new[] { "ShellHost", "ShellExperienceHost" })
        foreach (Process process in Process.GetProcessesByName(name))
        {
            processes.Add((uint)process.Id);
            process.Dispose();
        }
        if (processes.Count == 0) return false;
        bool visible = false;
        EnumWindows((window, _) => {
            if (!IsWindowVisible(window)) return true;
            GetWindowThreadProcessId(window, out uint processId);
            if (!processes.Contains(processId)) return true;
            visible = true;
            return false;
        }, IntPtr.Zero);
        return visible;
    }

    static bool IsSystemCursor(IntPtr current)
    {
        if (current == IntPtr.Zero) return false;
        foreach (int id in SystemCursorIds)
        {
            if (LoadCursor(IntPtr.Zero, new IntPtr(id)) == current) return true;
        }
        return false;
    }

    void CaptureSystemTextCursor()
    {
        if (systemTextCursorShape != null) return;
        IntPtr cursor = LoadCursor(IntPtr.Zero, new IntPtr(32513));
        if (cursor != IntPtr.Zero && TryCursorShape(cursor, out var shape)) systemTextCursorShape = shape;
    }

    bool LooksLikeSystemTextCursor(IntPtr cursor, out bool isText)
    {
        isText = false;
        if (systemTextCursorShape == null || !TryCursorShape(cursor, out var shape)) return false;
        isText = CursorSimilarity(shape, systemTextCursorShape) >= 0.78;
        return true;
    }

    void CaptureAppliedCursor()
    {
        IntPtr cursor = LoadCursor(IntPtr.Zero, new IntPtr(32512));
        if (cursor != IntPtr.Zero && TryCursorShape(cursor, out var shape)) appliedCursorShape = shape;
    }

    void EnsurePointerApplied()
    {
        if (dragging || appliedCursorShape == null || Environment.TickCount64 < nextPointerCheck) return;
        nextPointerCheck = Environment.TickCount64 + 500;
        var cursor = new CursorInfo { Size = Marshal.SizeOf<CursorInfo>() };
        if (!GetCursorInfo(ref cursor) || (cursor.Flags & 1) == 0 || !IsSystemCursor(cursor.Cursor)) return;
        if (!TryCursorShape(cursor.Cursor, out var shape)) return;
        if (CursorSimilarity(shape, appliedCursorShape) >= 0.82) return;
        active.Set();
        Laser.Apply(false);
        CaptureAppliedCursor();
    }

    static double CursorSimilarity(bool[] a, bool[] b)
    {
        int intersection = 0, union = 0;
        for (int i = 0; i < a.Length; i++)
        {
            if (a[i] || b[i]) union++;
            if (a[i] && b[i]) intersection++;
        }
        return union > 0 ? intersection / (double)union : 0;
    }

    static bool TryCursorShape(IntPtr cursor, out bool[] shape)
    {
        shape = Array.Empty<bool>();
        using var onBlack = RenderCursor(cursor, Color.Black);
        using var onWhite = RenderCursor(cursor, Color.White);
        if (onBlack == null || onWhite == null) return false;
        try
        {
            byte[] black = CursorPixels(onBlack);
            byte[] white = CursorPixels(onWhite);
            var result = new bool[64 * 64];
            for (int i = 0, p = 0; i < result.Length; i++, p += 4)
            {
                int blackLight = black[p] + black[p + 1] + black[p + 2];
                int whiteLight = white[p] + white[p + 1] + white[p + 2];
                result[i] = blackLight > 90 || whiteLight < 675;
            }
            shape = result;
            return true;
        }
        catch
        {
            return false;
        }
    }

    static Bitmap? RenderCursor(IntPtr cursor, Color background)
    {
        Bitmap? bitmap = null;
        try
        {
            bitmap = new Bitmap(64, 64, PixelFormat.Format32bppArgb);
            using var graphics = Graphics.FromImage(bitmap);
            graphics.Clear(background);
            IntPtr dc = graphics.GetHdc();
            bool drawn = false;
            try
            {
                drawn = DrawIconEx(dc, 0, 0, cursor, 64, 64, 0, IntPtr.Zero, 3);
            }
            finally
            {
                graphics.ReleaseHdc(dc);
            }
            if (drawn) return bitmap;
            bitmap.Dispose();
            bitmap = null;
            return null;
        }
        catch
        {
            bitmap?.Dispose();
            return null;
        }
    }

    static byte[] CursorPixels(Bitmap bitmap)
    {
        var data = bitmap.LockBits(
            new Rectangle(0, 0, bitmap.Width, bitmap.Height),
            ImageLockMode.ReadOnly,
            PixelFormat.Format32bppArgb);
        try
        {
            var pixels = new byte[data.Stride * data.Height];
            Marshal.Copy(data.Scan0, pixels, 0, pixels.Length);
            return pixels;
        }
        finally
        {
            bitmap.UnlockBits(data);
        }
    }

    IntPtr Mouse(int code, IntPtr msg, IntPtr data)
    {
        if (code >= 0 && !paused && !hidden && !closing && (int)msg != 0x200)
        {
            var point = Marshal.PtrToStructure<Point>(data);
            int delta = Marshal.ReadInt32(data, 8) >> 16;
            int kind = (int)msg;
            Dispatcher.BeginInvoke(() => {
                if (paused || hidden || closing) return;
                switch (kind)
                {
                    case 0x201: origin = point; Send(point, "left"); break;
                    case 0x202: ReleaseBall(point); break;
                    case 0x204: Send(point, "right"); break;
                    case 0x207: Send(point, "both"); break;
                    case 0x20A: Send(point, "scroll", 0, -delta); break;
                    case 0x20E: Send(point, "scroll", delta, 0); break;
                }
            });
        }
        return CallNextHookEx(IntPtr.Zero, code, msg, data);
    }

    void ReleaseBall(Point p)
    {
        origin = null;
        if (!dragging) return;
        dragging = false;
        Apply();
        Send(p, "drop");
    }

    void Move(Point p)
    {
        if (origin is Point start)
        {
            if (GetAsyncKeyState(1) >= 0) ReleaseBall(p);
            else if (!dragging && Math.Pow(p.X-start.X,2) + Math.Pow(p.Y-start.Y,2) >= 9)
            {
                dragging = true;
                if (drawn) Apply();
                Send(p, "drag");
            }
        }
        if (previous != p) Send(p, "");
    }

    void Position(Point p)
    {
        var screen = Forms.Screen.FromPoint(p).Bounds;
        if (screen == bounds) return;
        bounds = screen;
        SetWindowPos(handle, new IntPtr(-1), bounds.X, bounds.Y, bounds.Width, bounds.Height, 0x10);
    }

    void Send(Point p, string action, int dx = 0, int dy = 0)
    {
        Position(p);
        previous = p;
        var dpi = System.Windows.Media.VisualTreeHelper.GetDpi(this);
        view.CoreWebView2.PostWebMessageAsJson(JsonSerializer.Serialize(new object[] {
            (p.X-bounds.X)/dpi.DpiScaleX, (p.Y-bounds.Y)/dpi.DpiScaleY,
            coat, size/100.0, action, dx, dy }));
    }

    async void Test()
    {
        var p = new Point(bounds.X + bounds.Width/2, bounds.Y + bounds.Height/2);
        foreach (string action in new[] { "appear", "left", "right", "both", "scroll", "drag", "", "drop" })
        {
            p.Offset(10, 5);
            Send(p, action, 0, 120);
            await System.Threading.Tasks.Task.Delay(180);
            if (closing) return;
            if (action == "drag" && await view.CoreWebView2.ExecuteScriptAsync("held && !!yarn") != "true")
                throw new Exception("drag failed");
        }
        var result = await view.CoreWebView2.ExecuteScriptAsync(
            "[innerWidth,innerHeight,devicePixelRatio,!held && !!yarn && ctx.getImageData(0,0,canvas.width,canvas.height).data.some(v=>v)]");
        if (!drawn || !result.EndsWith("true]")) throw new Exception(result);
        var sleepTest = await view.CoreWebView2.ExecuteScriptAsync(
            "(()=>{setSleepAfter(61);const unchanged=cat._.TUNE.sitAfter===2&&cat._.TUNE.sleepAfter===3;setSleepAfter(5);return unchanged&&cat._.TUNE.sitAfter===2&&cat._.TUNE.sleepAfter===7})()");
        if (sleepTest != "true") throw new Exception("Sleep timer setting failed");
        await TestSpeechless();
        // Check the composited WPF layer, including its transparent background.
        var layer = new System.Windows.Media.Imaging.RenderTargetBitmap(
            (int)view.ActualWidth, (int)view.ActualHeight, 96, 96, System.Windows.Media.PixelFormats.Pbgra32);
        layer.Render(view);
        var pixels = new byte[layer.PixelWidth * layer.PixelHeight * 4];
        layer.CopyPixels(pixels, layer.PixelWidth * 4, 0);
        int visible = 0;
        for (int i = 3; i < pixels.Length; i += 4) if (pixels[i] > 0) visible++;
        if (visible < 10 || visible > 90000) throw new Exception("Unexpected visible pixels " + visible);
        if ((GetWindowLong(handle, -20) & 0x08000020) != 0x08000020)
            throw new Exception("Overlay accepts input");
        var systemCursor = new CursorInfo { Size = Marshal.SizeOf<CursorInfo>() };
        if (!GetCursorInfo(ref systemCursor) || !IsSystemCursor(systemCursor.Cursor))
            throw new Exception("System cursor detection failed");
        File.WriteAllText(Path.Combine(folder, "test.log"), result + " visible pixels " + visible);
        Close();
    }

    async System.Threading.Tasks.Task TestSpeechless()
    {
        var dpi = System.Windows.Media.VisualTreeHelper.GetDpi(this);
        double logicalWidth = bounds.Width/dpi.DpiScaleX;
        double logicalHeight = bounds.Height/dpi.DpiScaleY;

        Point Track(int index)
        {
            double left = 50, top = 70, right = logicalWidth-50, bottom = logicalHeight-70;
            double horizontal = right-left, vertical = bottom-top;
            double perimeter = 2*(horizontal+vertical);
            double distance = index*125 % perimeter;
            double x, y;
            if (distance < horizontal) { x = left+distance; y = top; }
            else if (distance < horizontal+vertical) { x = right; y = top+distance-horizontal; }
            else if (distance < horizontal*2+vertical) { x = right-(distance-horizontal-vertical); y = bottom; }
            else { x = left; y = bottom-(distance-horizontal*2-vertical); }
            return new Point(
                bounds.X + (int)(x*dpi.DpiScaleX),
                bounds.Y + (int)(y*dpi.DpiScaleY));
        }

        async System.Threading.Tasks.Task<string> DotPattern()
        {
            var value = await view.CoreWebView2.ExecuteScriptAsync(
                "SpeechlessPreview.holdDotsAt((performance.now()-speechless.started)/1000).map(v=>v>.05?'1':'0').join('')");
            return value.Trim('"');
        }

        async System.Threading.Tasks.Task MoveUntilSpeechless()
        {
            Send(Track(0), "appear");
            await System.Threading.Tasks.Task.Delay(250);
            for (int index = 1; index <= 76; index++)
            {
                Send(Track(index), "");
                await System.Threading.Tasks.Task.Delay(30);
                if (closing) return;
            }
            string active = await view.CoreWebView2.ExecuteScriptAsync("!!speechless&&!speechless.exiting");
            if (active != "true")
            {
                string diagnostic = await view.CoreWebView2.ExecuteScriptAsync(
                    "JSON.stringify({speed:pointerSpeedAt(performance.now()),lag:lastMove?Math.hypot(lastMove.x-visualX,lastMove.y-visualY):-1,since:catchupFailedSince,state:cat&&cat.state,visual:[visualX,visualY],last:[lastMove&&lastMove.x,lastMove&&lastMove.y]})");
                throw new Exception("Speechless did not start: " + active + " " + diagnostic);
            }
        }

        await view.CoreWebView2.ExecuteScriptAsync("(()=>{stopCat();return true})()");
        if (closing) return;
        await MoveUntilSpeechless();
        string firstDots = await DotPattern();
        for (int index = 77; index <= 109; index++)
        {
            Send(Track(index), "");
            await System.Threading.Tasks.Task.Delay(30);
        }
        string secondDots = await DotPattern();
        if (firstDots == secondDots) throw new Exception("Speechless dot cycle did not advance: " + firstDots + " " + secondDots);
        await System.Threading.Tasks.Task.Delay(900);
        string stopped = await view.CoreWebView2.ExecuteScriptAsync("speechless===null&&catchupFailedSince===null");
        if (stopped != "true") throw new Exception("Speechless did not exit after stop: " + stopped);
        await MoveUntilSpeechless();
        Send(new Point(bounds.X + bounds.Width/2, bounds.Y + bounds.Height/2), "left");
        string exiting = await view.CoreWebView2.ExecuteScriptAsync("!!speechless&&speechless.exiting");
        if (exiting != "true") throw new Exception("Speechless did not exit for action: " + exiting);
        await System.Threading.Tasks.Task.Delay(500);
        string finished = await view.CoreWebView2.ExecuteScriptAsync("speechless===null");
        if (finished != "true") throw new Exception("Speechless action transition did not finish: " + finished);
    }
}
